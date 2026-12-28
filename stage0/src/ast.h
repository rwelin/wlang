/* ast.h - the abstract syntax tree.
 *
 * Representation (design.md 12.2):
 *   - All nodes of a file live in one flat array Ast.nodes; a node is
 *     referenced by its 32-bit index.  Index 0 is a reserved null node, so 0
 *     means "absent" in every child slot.
 *   - Every node has a kind, 8 flag bits, a 16-bit op (a token kind, for
 *     operator nodes), its main token `tok` (for positions), and three
 *     32-bit payload slots a, b, c whose meaning depends on the kind.
 *   - Lists (of nodes) live in Ast.extra: a list is an index L into extra
 *     with extra[L] = count, followed by the count items.  L = 0 is the
 *     empty list (extra[0] = 0).  Use AST_LIST_LEN / AST_LIST_AT.
 *   - Nodes with more than three children keep the extra children in a
 *     fixed-size record in extra (documented per kind as "X = extra[c+k]").
 *   - Names are stored as TOKEN indices (of a T_IDENT token), not as node
 *     indices: the token gives both the position and, via Token.aux, the
 *     interned name id.  Token index 0 is T_BOF, so 0 means "no name".
 *     Slots that hold token indices are marked "tok" below.
 *
 * Layouts (a, b, c; "list" = extra list index, "node" = node index):
 *
 * Expressions
 *   N_IDENT        tok = the identifier                (name = toks[tok].aux)
 *   N_INT          a = index into File.ints
 *   N_FLOAT        value is the token's source text
 *   N_CHAR         a = code point
 *   N_STRING       a = index into File.strs
 *   N_TRUE, N_FALSE, N_NONE
 *   N_IMPLICIT_SEL tok = '.', a = name tok            ( .name )
 *   N_POLY         tok = '$', a = name tok            ( $T )
 *   N_HASH_SYSTEM  #system
 *   N_PAREN        a = inner node                     ( (e) ; kept so that
 *                  later stages can tell (fn() -> T) etc.; skip it freely )
 *   N_UNARY        op = T_MINUS | T_BANG | T_TILDE | T_AMP, a = operand
 *   N_PTR_TYPE     a = element type                   ( *T )
 *   N_OPT_TYPE     a = element type                   ( ?T )
 *   N_SLICE_TYPE   a = element type                   ( []T )
 *   N_ARRAY_TYPE   a = length expr, b = element type  ( [N]T, [_]T )
 *   N_DISTINCT     a = operand
 *   N_RUN          a = operand                        ( #run e )
 *   N_IMPORT       a = index into File.strs           ( import "path" )
 *   N_ERROR_DECL   a = index into File.strs           ( error "message" )
 *   N_FOREIGN      a = index into File.strs (C symbol), b = the declared
 *                  type, parsed in type context ( #foreign "puts" unsafe fn(...) )
 *   N_EXPORT       a = index into File.strs (C symbol), b = N_FN parsed in
 *                  expression context          ( #export "w_main" fn() {...} )
 *   N_SPREAD       tok = '..', a = expr; only as a call argument ( f(..xs) )
 *   N_BINARY       op = operator token kind, tok = operator, a = lhs, b = rhs
 *   N_CALL         a = callee, b = argument list (expressions or N_SPREAD)
 *   N_INDEX        a = operand, b = index
 *   N_SLICE        a = operand, b = low or 0, c = high or 0  ( a[b..c] )
 *   N_SELECT       a = operand, b = name tok          ( a.name )
 *   N_DEREF        a = operand                        ( a.* )
 *   N_LITERAL      tok = '.{', a = type or 0, b = element list; an element
 *                  is an expression or an N_FIELD_INIT
 *   N_FIELD_INIT   tok = name, a = name tok, b = value      ( name = value )
 *   N_FN           tok = 'fn', a = param list (N_PARAM), b = result list
 *                  (N_RESULT), c = record: extra[c] = contract list
 *                  (N_CONTRACT), extra[c+1] = body block or 0,
 *                  extra[c+2] = the first node of the literal: its subtree
 *                  is exactly the nodes extra[c+2] .. n.
 *                  flags: FN_TYPE (a function type: no body, no contracts),
 *                  FN_UNSAFE, FN_NAMED_RESULTS, FN_ARROW ('->' present)
 *   N_PARAM        tok = name, a = name tok, b = type; flags PARAM_POLY ($),
 *                  PARAM_VARIADIC (name: ..T; b is then the element type T)
 *   N_RESULT       tok = name or first type token, a = name tok or 0, b = type
 *   N_CONTRACT     tok = requires/ensures, a = expr;
 *                  flags CONTRACT_ENSURES, CONTRACT_AUDIT
 *   N_STRUCT       a = field list (N_FIELD)
 *   N_FIELD        tok = name, a = name tok, b = type; flags DECL_PUB
 *   N_ENUM         a = backing type or 0, b = member list (N_MEMBER)
 *   N_MEMBER       tok = name, a = name tok, b = value or 0
 *   N_UNION        a = variant list (N_VARIANT)
 *   N_VARIANT      tok = name, a = name tok, b = payload type or 0
 *
 * Statements
 *   N_BLOCK        tok = '{', a = statement list
 *   N_IF           a = cond (expr or N_COND_BIND), b = then block,
 *                  c = else: N_BLOCK, N_IF or 0
 *   N_COND_BIND    tok = name, a = name tok, b = expr   ( if x := e )
 *   N_WHILE        a = cond (expr or N_COND_BIND), b = body, c = label tok or 0
 *   N_FOR          a = record: extra[a] = first name tok, extra[a+1] = second
 *                  name tok or 0, extra[a+2] = iterated expr or range low,
 *                  extra[a+3] = range high or 0;  b = body, c = label tok or 0;
 *                  flags FOR_REF ( for &x in ... )
 *   N_PARALLEL     tok = 'parallel', a = record: extra[a] = pool expr, then
 *                  extra[a+1..a+4] as for N_FOR, extra[a+5] = reduction list
 *                  (N_REDUCE), extra[a+6] = N_WORKER or 0; b = body,
 *                  c = label tok or 0; flags FOR_REF  ( parallel(p) for ... )
 *   N_TASKS        tok = 'parallel', a = pool expr, b = body block,
 *                  c = N_WORKER or 0                ( parallel(p) { ... } )
 *   N_WORKER       tok = 'worker', a = name tok, b = scratch expr
 *                  ( worker(w, scratch) )
 *   N_REDUCE       tok = 'reduce', op = T_PLUS|T_STAR|T_AMP|T_PIPE|T_CARET|
 *                  T_IDENT, a = op name tok (for T_IDENT: min/max) or 0,
 *                  b = variable name tok
 *   N_SWITCH       a = subject, b = clause list (N_CASE)
 *   N_CASE         tok = case/else, a = expr list (0 for else), b = stmt list;
 *                  flags CASE_ELSE
 *   N_RETURN       a = expr list
 *   N_BREAK, N_CONTINUE   a = label tok or 0
 *   N_DEFER        a = statement (N_BLOCK or a simple statement)
 *   N_UNSAFE       a = block
 *   N_UNCHECKED    a = block                           ( #unchecked { } )
 *   N_INSERT       a = expr                            ( #insert e )
 *   N_ZONE         tok = #zone, a = name expr, b = block  ( #zone N { } )
 *   N_COUNTER      tok = #count, a = name expr, b = amount expr or 0
 *   N_ASSERT       tok = assert/audit, a = condition, b = message (N_STRING)
 *                  or 0, c = argument list; flags ASSERT_AUDIT
 *   N_EXPR_STMT    a = expr (always an N_CALL)
 *   N_DEFINE       tok = ':=', a = lhs list (N_IDENT only), b = rhs list
 *   N_ASSIGN       tok = '=', a = lhs list, b = rhs list
 *   N_OP_ASSIGN    tok = op, op = compound assignment token kind, a = lhs,
 *                  b = rhs
 *   N_CONST        tok = name, a = name tok, b = type or 0, c = value;
 *                  x :: e and x : T : e (top level or local); flags DECL_PUB
 *   N_VAR          tok = name, a = name tok, b = type, c = initialiser or 0;
 *                  x : T and x : T = e (local only)
 *
 * Top level
 *   N_TEST         tok = 'test', a = name (N_STRING), b = N_PARAM or 0,
 *                  c = body
 *   N_FILE         a = declaration list (N_CONST, N_TEST, N_INSERT)
 */
#ifndef W_AST_H
#define W_AST_H

#include "base.h"

enum NodeKind {
    N_NULL,
    /* expressions */
    N_IDENT, N_INT, N_FLOAT, N_CHAR, N_STRING, N_TRUE, N_FALSE, N_NONE,
    N_IMPLICIT_SEL, N_POLY, N_HASH_SYSTEM, N_PAREN, N_UNARY,
    N_PTR_TYPE, N_OPT_TYPE, N_SLICE_TYPE, N_ARRAY_TYPE,
    N_DISTINCT, N_RUN, N_IMPORT, N_ERROR_DECL, N_FOREIGN, N_EXPORT, N_SPREAD,
    N_BINARY, N_CALL, N_INDEX, N_SLICE, N_SELECT, N_DEREF,
    N_LITERAL, N_FIELD_INIT,
    N_FN, N_PARAM, N_RESULT, N_CONTRACT,
    N_STRUCT, N_FIELD, N_ENUM, N_MEMBER, N_UNION, N_VARIANT,
    /* statements */
    N_BLOCK, N_IF, N_COND_BIND, N_WHILE, N_FOR, N_PARALLEL, N_REDUCE,
    N_TASKS, N_WORKER,
    N_SWITCH, N_CASE, N_RETURN, N_BREAK, N_CONTINUE, N_DEFER,
    N_UNSAFE, N_UNCHECKED, N_INSERT, N_ZONE, N_COUNTER, N_ASSERT, N_EXPR_STMT,
    N_DEFINE, N_ASSIGN, N_OP_ASSIGN, N_CONST, N_VAR,
    /* top level */
    N_TEST, N_FILE,
    N_COUNT
};

/* Node.flags */
#define FN_TYPE 1
#define FN_UNSAFE 2
#define FN_NAMED_RESULTS 4
#define FN_ARROW 8
#define PARAM_POLY 1
#define PARAM_VARIADIC 2
#define CONTRACT_ENSURES 1
#define CONTRACT_AUDIT 2
#define DECL_PUB 1
#define FOR_REF 1
#define CASE_ELSE 1
#define ASSERT_AUDIT 1

typedef struct Node {
    U8 kind;
    U8 flags;
    U16 op;
    U32 tok;
    U32 a, b, c;
} Node;

typedef struct Ast {
    Node *nodes;    /* nodes[0] is the null node */
    U32 nnodes, capnodes;
    U32 *extra;     /* lists and records; extra[0] = 0 (empty list) */
    U32 nextra, capextra;
    U32 root;       /* the N_FILE node */
} Ast;

#define AST_LIST_LEN(ast, l) ((ast)->extra[(l)])
#define AST_LIST_AT(ast, l, i) ((ast)->extra[(l) + 1 + (i)])

void ast_init(Ast *ast, U32 expected_nodes);
void ast_free(Ast *ast);

/* Name of a node kind ("ident", "binary", ...). */
extern const char *const node_kind_names[];

struct File;
struct Ctx;
struct Buf;

/* Appends a readable, stable s-expression dump of the file's AST to out. */
void ast_dump(struct Ctx *ctx, struct File *f, struct Buf *out);

#endif
