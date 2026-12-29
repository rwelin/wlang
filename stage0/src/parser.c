/* parser.c - see parser.h.
 *
 * Conventions:
 *   - `tctx` is the type-context flag of spec 3.4.  It is passed down
 *     explicitly; positions that reset it (parentheses, call arguments, index
 *     expressions and array lengths, literal elements) pass 0, positions
 *     that set it (TypeExpr) pass 1, everything else passes its own value on.
 *   - Lists are collected on a scratch stack and copied into ast->extra when
 *     complete (begin with `mark = p->nscratch`, end with finish_list).
 *   - Errors longjmp to parse_file.
 *   - Never hold a Node pointer across a call that may create nodes (the
 *     node array can move); use indices.
 */
#include <string.h>
#include <setjmp.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include "parser.h"
#include "diag.h"

typedef struct Parser {
    Ctx *ctx;
    File *f;
    Ast *ast;
    const Token *toks;
    U32 pos;            /* index of the current token */
    U32 *scratch;
    U32 nscratch, capscratch;
    U32 depth;          /* nesting of blocks, operands and type prefixes */
    jmp_buf jb;
} Parser;

/* limit.nest.syntax (spec 0.5): at least 256 */
#define MAX_NEST 1000

#define CUR(p) ((p)->toks[(p)->pos].kind)
#define CURTOK(p) (&(p)->toks[(p)->pos])
#define NODE(p, i) ((p)->ast->nodes[(i)])

/* FIRST(Expr), binary precedence (0 = not a binary operator). */
static U8 first_expr[T_COUNT];
static U8 binprec[T_COUNT];
static int tables_ready;

static void init_tables(void)
{
    static const U8 firsts[] = {
        T_MINUS, T_BANG, T_TILDE, T_AMP, T_STAR, T_QUESTION, T_LBRACK,
        T_IDENT, T_INT, T_FLOAT, T_CHAR, T_STRING, T_TRUE, T_FALSE, T_NONE,
        T_LPAREN, T_DOT, T_DOTBRACE, T_DOLLAR, T_FN, T_UNSAFE, T_STRUCT,
        T_ENUM, T_UNION, T_DISTINCT, T_IMPORT, T_ERROR, T_HASH_RUN,
        T_HASH_SYSTEM, T_HASH_FOREIGN, T_HASH_EXPORT
    };
    unsigned i;
    for (i = 0; i < sizeof firsts; i++)
        first_expr[firsts[i]] = 1;
    binprec[T_OROR] = 1;
    binprec[T_ANDAND] = 2;
    binprec[T_EQ] = binprec[T_NE] = binprec[T_LT] = binprec[T_LE] = 3;
    binprec[T_GT] = binprec[T_GE] = 3;
    binprec[T_PLUS] = binprec[T_MINUS] = binprec[T_PLUSPCT] = 4;
    binprec[T_MINUSPCT] = binprec[T_PIPE] = binprec[T_CARET] = 4;
    binprec[T_STAR] = binprec[T_SLASH] = binprec[T_PERCENT] = 5;
    binprec[T_STARPCT] = binprec[T_SHL] = binprec[T_SHR] = binprec[T_AMP] = 5;
    tables_ready = 1;
}

/* ---- errors ---- */

/* Describes token t for "found ..." messages. */
static const char *describe(Parser *p, U32 t, char *buf)
{
    const Token *tk = &p->toks[t];
    switch (tk->kind) {
    case T_EOF:
        return "end of file";
    case T_SEMI:
        return (tk->flags & TF_AUTO) ? "newline" : "';'";
    case T_IDENT: {
        Str s = intern_str(&p->ctx->names, tk->aux);
        sprintf(buf, "identifier '%.40s'", s.p);
        return buf;
    }
    case T_INT: case T_FLOAT: case T_CHAR: case T_STRING:
        return tok_names[tk->kind];
    default:
        if (tk->kind >= T_KW_FIRST && tk->kind <= T_KW_LAST)
            sprintf(buf, "keyword '%s'", tok_names[tk->kind]);
        else
            sprintf(buf, "'%s'", tok_names[tk->kind]);
        return buf;
    }
}

static void perr(Parser *p, U32 tok, int code, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    diag_verror(p->f, p->toks[tok].off, code, fmt, ap);
    va_end(ap);
    longjmp(p->jb, 1);
}

/* "expected WHAT, found X" at the current token. */
static void expected(Parser *p, const char *what)
{
    char buf[80];
    perr(p, p->pos, 201, "expected %s, found %s", what, describe(p, p->pos, buf));
}

/* Like expected(), for the closing token of a multi-line list: an automatic
 * ';' there almost always means a missing trailing comma. */
static void expected_in_list(Parser *p, const char *what)
{
    char buf[80];
    if (CUR(p) == T_SEMI && (CURTOK(p)->flags & TF_AUTO))
        perr(p, p->pos, 201, "expected %s, found newline (if the list continues on the next line, end this line with a comma)", what);
    perr(p, p->pos, 201, "expected %s, found %s", what, describe(p, p->pos, buf));
}

/* ---- tokens ---- */

static U32 advance(Parser *p)
{
    U32 t = p->pos;
    if (p->toks[t].kind != T_EOF)
        p->pos++;
    return t;
}

static U32 expect(Parser *p, int kind, const char *what)
{
    if (CUR(p) != kind)
        expected(p, what);
    return advance(p);
}

static U32 expect_ident(Parser *p, const char *what)
{
    return expect(p, T_IDENT, what);
}

/* ---- nodes and lists ---- */

static U32 mk(Parser *p, int kind, U32 tok, U32 a, U32 b, U32 c)
{
    Ast *ast = p->ast;
    Node *n;
    if (ast->nnodes == ast->capnodes)
        ast->nodes = (Node *)grow_array(ast->nodes, &ast->capnodes, ast->nnodes + 1, sizeof(Node));
    n = &ast->nodes[ast->nnodes];
    n->kind = (U8)kind;
    n->flags = 0;
    n->op = 0;
    n->tok = tok;
    n->a = a;
    n->b = b;
    n->c = c;
    return ast->nnodes++;
}

static void push(Parser *p, U32 v)
{
    if (p->nscratch == p->capscratch)
        p->scratch = (U32 *)grow_array(p->scratch, &p->capscratch, p->nscratch + 1, sizeof(U32));
    p->scratch[p->nscratch++] = v;
}

static void reserve_extra(Parser *p, U32 n)
{
    Ast *ast = p->ast;
    if (ast->nextra + n > ast->capextra)
        ast->extra = (U32 *)grow_array(ast->extra, &ast->capextra, ast->nextra + n, sizeof(U32));
}

/* Moves scratch[mark..] into a new list; returns its index (0 if empty). */
static U32 finish_list(Parser *p, U32 mark)
{
    Ast *ast = p->ast;
    U32 n = p->nscratch - mark, l;
    if (n == 0)
        return 0;
    reserve_extra(p, n + 1);
    l = ast->nextra;
    ast->extra[l] = n;
    memcpy(ast->extra + l + 1, p->scratch + mark, n * sizeof(U32));
    ast->nextra += n + 1;
    p->nscratch = mark;
    return l;
}

/* Stores a fixed-size record of n values in extra; returns its index. */
static U32 record(Parser *p, const U32 *vals, U32 n)
{
    Ast *ast = p->ast;
    U32 r;
    reserve_extra(p, n);
    r = ast->nextra;
    memcpy(ast->extra + r, vals, n * sizeof(U32));
    ast->nextra += n;
    return r;
}

U32 ast_first_tok(const Ast *ast, U32 n)
{
    for (;;) {
        const Node *nd = &ast->nodes[n];
        switch (nd->kind) {
        case N_BINARY: case N_CALL: case N_INDEX: case N_SLICE:
        case N_SELECT: case N_DEREF:
            n = nd->a;
            break;
        case N_LITERAL:
            if (!nd->a)
                return nd->tok;
            n = nd->a;
            break;
        case N_EXPR_STMT: case N_DEFINE: case N_ASSIGN:
            n = nd->kind == N_EXPR_STMT ? nd->a : ast->extra[nd->a + 1];
            break;
        case N_OP_ASSIGN:
            n = nd->a;
            break;
        default:
            return nd->tok;
        }
    }
}

/* ---- expressions ---- */

static U32 parse_expr(Parser *p, int tctx);
static U32 parse_unary(Parser *p, int tctx);
static void nest_in(Parser *p);
static U32 parse_block(Parser *p);
static U32 parse_simple(Parser *p);

/* ExprList = Expr { "," Expr } [ "," ] -- returns a list. */
static U32 parse_expr_list(Parser *p)
{
    U32 mark = p->nscratch;
    push(p, parse_expr(p, 0));
    while (CUR(p) == T_COMMA) {
        advance(p);
        if (!first_expr[CUR(p)])
            break;
        push(p, parse_expr(p, 0));
    }
    return finish_list(p, mark);
}

/* Literal = ".{" [ ElemList ] "}" ; type is the literal's type or 0. */
static U32 parse_literal(Parser *p, U32 type)
{
    U32 t = advance(p), mark = p->nscratch, e, list;
    while (CUR(p) != T_RBRACE) {
        e = parse_expr(p, 0);
        if (CUR(p) == T_ASSIGN) {
            U32 name;
            if (NODE(p, e).kind != N_IDENT)
                perr(p, ast_first_tok(p->ast, e), 217, "field name in a composite literal must be an identifier");
            name = NODE(p, e).tok;
            advance(p);
            e = mk(p, N_FIELD_INIT, name, name, parse_expr(p, 0), 0);
        }
        push(p, e);
        if (CUR(p) != T_COMMA)
            break;
        advance(p);
    }
    if (CUR(p) != T_RBRACE)
        expected_in_list(p, "',' or '}' in composite literal");
    advance(p);
    list = finish_list(p, mark);
    return mk(p, N_LITERAL, t, type, list, 0);
}

/* Param = [ "$" ] IDENT ":" [ ".." ] TypeExpr */
static U32 parse_param(Parser *p)
{
    int poly = 0, variadic = 0;
    U32 name, type, n;
    if (CUR(p) == T_DOLLAR) {
        advance(p);
        poly = 1;
    }
    name = expect_ident(p, "parameter name");
    expect(p, T_COLON, "':' after parameter name");
    if (CUR(p) == T_DOTDOT) {
        advance(p);
        variadic = 1;
    }
    type = parse_expr(p, 1);
    n = mk(p, N_PARAM, name, name, type, 0);
    NODE(p, n).flags = (U8)((poly ? PARAM_POLY : 0) | (variadic ? PARAM_VARIADIC : 0));
    return n;
}

/* Result = TypeExpr [ ":" TypeExpr ]; *named = whether it has a name. */
static U32 parse_result(Parser *p, int *named)
{
    U32 first = p->pos, type = parse_expr(p, 1), name;
    if (CUR(p) == T_COLON) {
        if (NODE(p, type).kind != N_IDENT)
            perr(p, first, 219, "result name must be an identifier");
        name = NODE(p, type).tok;
        advance(p);
        *named = 1;
        return mk(p, N_RESULT, name, name, parse_expr(p, 1), 0);
    }
    *named = 0;
    return mk(p, N_RESULT, first, 0, type, 0);
}

static int is_auto_semi(const Token *t)
{
    return t->kind == T_SEMI && (t->flags & TF_AUTO);
}

/* FnExpr = "fn" "(" [ParamList] ")" [ "->" Results ] FnTail  (spec 3.4) */
static U32 parse_fn(Parser *p, int tctx, int is_unsafe)
{
    U32 first = p->ast->nnodes, t = expect(p, T_FN, "'fn'"), mark, params, results = 0, contracts, body = 0, rec[3], n;
    int flags = is_unsafe ? FN_UNSAFE : 0;

    expect(p, T_LPAREN, "'(' after 'fn'");
    mark = p->nscratch;
    while (CUR(p) != T_RPAREN) {
        push(p, parse_param(p));
        if (CUR(p) != T_COMMA)
            break;
        advance(p);
    }
    if (CUR(p) != T_RPAREN)
        expected_in_list(p, "',' or ')' in parameter list");
    advance(p);
    params = finish_list(p, mark);

    if (CUR(p) == T_ARROW) {
        advance(p);
        flags |= FN_ARROW;
        mark = p->nscratch;
        if (CUR(p) == T_LPAREN) {
            /* "(" always starts a ResultList (Appendix B.3) */
            int named, first_named = -1;
            advance(p);
            for (;;) {
                U32 r = parse_result(p, &named);
                if (first_named < 0)
                    first_named = named;
                else if (named != first_named)
                    perr(p, NODE(p, r).tok, 218, "either all results must be named or none");
                push(p, r);
                if (CUR(p) != T_COMMA)
                    break;
                advance(p);
                if (CUR(p) == T_RPAREN)
                    break;
            }
            if (CUR(p) != T_RPAREN)
                expected_in_list(p, "',' or ')' in result list");
            advance(p);
            if (first_named == 1)
                flags |= FN_NAMED_RESULTS;
        } else {
            U32 first = p->pos;
            push(p, mk(p, N_RESULT, first, 0, parse_expr(p, 1), 0));
        }
        results = finish_list(p, mark);
    }

    mark = p->nscratch;
    if (tctx) {
        flags |= FN_TYPE;
    } else {
        /* FnTail: skip one automatic ';' before requires/ensures/'{' */
        for (;;) {
            int k;
            if (is_auto_semi(CURTOK(p))) {
                int nk = p->toks[p->pos + 1].kind;
                if (nk == T_REQUIRES || nk == T_ENSURES || nk == T_LBRACE)
                    advance(p);
            }
            k = CUR(p);
            if (k == T_REQUIRES || k == T_ENSURES) {
                U32 ct = advance(p), c;
                int cflags = k == T_ENSURES ? CONTRACT_ENSURES : 0;
                if (CUR(p) == T_AUDIT) {
                    advance(p);
                    cflags |= CONTRACT_AUDIT;
                }
                c = mk(p, N_CONTRACT, ct, parse_expr(p, 0), 0, 0);
                NODE(p, c).flags = (U8)cflags;
                push(p, c);
                continue;
            }
            break;
        }
        if (CUR(p) == T_LBRACE)
            body = parse_block(p);
        else if (p->nscratch != mark)
            perr(p, is_unsafe ? t - 1 : t, 220, "function with contracts must have a body");
        else
            flags |= FN_TYPE;
    }
    contracts = finish_list(p, mark);
    rec[0] = contracts;
    rec[1] = body;
    rec[2] = first;
    n = mk(p, N_FN, t, params, results, record(p, rec, 3));
    NODE(p, n).flags = (U8)flags;
    return n;
}

/* StructType, EnumType, UnionType share the shape
 *   kw [backing] "{" [ item ] { ";" [ item ] } "}" */
static U32 parse_struct(Parser *p, int tctx)
{
    U32 t = advance(p), mark, list;
    (void)tctx;
    expect(p, T_LBRACE, "'{' after 'struct'");
    mark = p->nscratch;
    for (;;) {
        U32 name, n;
        int pub = 0;
        if (CUR(p) == T_SEMI) {
            advance(p);
            continue;
        }
        if (CUR(p) == T_RBRACE)
            break;
        if (CUR(p) == T_PUB) {
            advance(p);
            pub = 1;
        }
        name = expect_ident(p, "field name");
        expect(p, T_COLON, "':' after field name");
        n = mk(p, N_FIELD, name, name, parse_expr(p, 1), 0);
        if (pub)
            NODE(p, n).flags = DECL_PUB;
        push(p, n);
        if (CUR(p) == T_SEMI)
            advance(p);
        else if (CUR(p) != T_RBRACE)
            expected(p, "';', newline or '}' after field");
    }
    advance(p);
    list = finish_list(p, mark);
    return mk(p, N_STRUCT, t, list, 0, 0);
}

static U32 parse_enum(Parser *p, int tctx)
{
    U32 t = advance(p), backing = 0, mark, list;
    (void)tctx;    /* member values reset the type-context flag (syn.type_ctx.reset) */
    if (CUR(p) != T_LBRACE)
        backing = parse_expr(p, 1);
    expect(p, T_LBRACE, "'{' after enum backing type");
    mark = p->nscratch;
    for (;;) {
        U32 name, value = 0;
        if (CUR(p) == T_SEMI) {
            advance(p);
            continue;
        }
        if (CUR(p) == T_RBRACE)
            break;
        name = expect_ident(p, "enum member name");
        if (CUR(p) == T_ASSIGN) {
            advance(p);
            value = parse_expr(p, 0);
        }
        push(p, mk(p, N_MEMBER, name, name, value, 0));
        if (CUR(p) == T_SEMI)
            advance(p);
        else if (CUR(p) != T_RBRACE)
            expected(p, "';', newline or '}' after enum member");
    }
    advance(p);
    list = finish_list(p, mark);
    return mk(p, N_ENUM, t, backing, list, 0);
}

static U32 parse_union(Parser *p, int tctx)
{
    U32 t = advance(p), mark, list;
    (void)tctx;
    expect(p, T_LBRACE, "'{' after 'union'");
    mark = p->nscratch;
    for (;;) {
        U32 name, type = 0;
        if (CUR(p) == T_SEMI) {
            advance(p);
            continue;
        }
        if (CUR(p) == T_RBRACE)
            break;
        name = expect_ident(p, "union variant name");
        if (CUR(p) == T_COLON) {
            advance(p);
            type = parse_expr(p, 1);
        }
        push(p, mk(p, N_VARIANT, name, name, type, 0));
        if (CUR(p) == T_SEMI)
            advance(p);
        else if (CUR(p) != T_RBRACE)
            expected(p, "';', newline or '}' after union variant");
    }
    advance(p);
    list = finish_list(p, mark);
    return mk(p, N_UNION, t, list, 0, 0);
}

static U32 parse_operand(Parser *p, int tctx)
{
    const Token *tk = CURTOK(p);
    U32 t, e;
    switch (tk->kind) {
    case T_IDENT:
        return mk(p, N_IDENT, advance(p), 0, 0, 0);
    case T_INT:
        return mk(p, N_INT, advance(p), tk->aux, 0, 0);
    case T_FLOAT:
        return mk(p, N_FLOAT, advance(p), 0, 0, 0);
    case T_CHAR:
        return mk(p, N_CHAR, advance(p), tk->aux, 0, 0);
    case T_STRING:
        return mk(p, N_STRING, advance(p), tk->aux, 0, 0);
    case T_TRUE:
        return mk(p, N_TRUE, advance(p), 0, 0, 0);
    case T_FALSE:
        return mk(p, N_FALSE, advance(p), 0, 0, 0);
    case T_NONE:
        return mk(p, N_NONE, advance(p), 0, 0, 0);
    case T_HASH_SYSTEM:
        return mk(p, N_HASH_SYSTEM, advance(p), 0, 0, 0);
    case T_LPAREN:
        t = advance(p);
        e = parse_expr(p, 0);
        expect(p, T_RPAREN, "')'");
        return mk(p, N_PAREN, t, e, 0, 0);
    case T_DOT:
        t = advance(p);
        return mk(p, N_IMPLICIT_SEL, t, expect_ident(p, "identifier after '.'"), 0, 0);
    case T_DOTBRACE:
        return parse_literal(p, 0);
    case T_DOLLAR:
        t = advance(p);
        return mk(p, N_POLY, t, expect_ident(p, "identifier after '$'"), 0, 0);
    case T_FN:
        return parse_fn(p, tctx, 0);
    case T_UNSAFE:
        advance(p);
        if (CUR(p) != T_FN)
            expected(p, "'fn' after 'unsafe' in an expression");
        return parse_fn(p, tctx, 1);
    case T_STRUCT:
        return parse_struct(p, tctx);
    case T_ENUM:
        return parse_enum(p, tctx);
    case T_UNION:
        return parse_union(p, tctx);
    case T_DISTINCT:
        t = advance(p);
        return mk(p, N_DISTINCT, t, parse_unary(p, tctx), 0, 0);
    case T_HASH_RUN:
        t = advance(p);
        return mk(p, N_RUN, t, parse_unary(p, tctx), 0, 0);
    case T_IMPORT:
        t = advance(p);
        e = expect(p, T_STRING, "module path string after 'import'");
        return mk(p, N_IMPORT, t, p->toks[e].aux, 0, 0);
    case T_ERROR:
        t = advance(p);
        e = expect(p, T_STRING, "message string after 'error'");
        return mk(p, N_ERROR_DECL, t, p->toks[e].aux, 0, 0);
    case T_HASH_FOREIGN:
        /* "#foreign" STRING Unary -- the Unary in type context (spec 3.3) */
        t = advance(p);
        e = expect(p, T_STRING, "foreign symbol name string after '#foreign'");
        return mk(p, N_FOREIGN, t, p->toks[e].aux, parse_unary(p, 1), 0);
    case T_HASH_EXPORT:
        /* "#export" STRING FnExpr -- in expression context */
        t = advance(p);
        e = expect(p, T_STRING, "exported symbol name string after '#export'");
        if (CUR(p) != T_FN)
            expected(p, "'fn' after '#export \"name\"'");
        return mk(p, N_EXPORT, t, p->toks[e].aux, parse_fn(p, 0, 0), 0);
    default:
        expected(p, tctx ? "type" : "expression");
    }
    return 0; /* not reached */
}

/* Suffixes after an operand.  full = 0 accepts only PlainSuffix (the operand
 * of a type prefix, spec 3.3); full = 1 also accepts Literal. */
static U32 parse_suffixes(Parser *p, U32 e, int full)
{
    for (;;) {
        U32 t, mark, list, lo, hi;
        switch (CUR(p)) {
        case T_LPAREN:
            t = advance(p);
            mark = p->nscratch;
            /* ArgList = Arg { "," Arg } [ "," ];  Arg = [ ".." ] Expr */
            while (CUR(p) != T_RPAREN) {
                if (CUR(p) == T_DOTDOT) {
                    U32 st = advance(p);
                    push(p, mk(p, N_SPREAD, st, parse_expr(p, 0), 0, 0));
                } else {
                    push(p, parse_expr(p, 0));
                }
                if (CUR(p) != T_COMMA)
                    break;
                advance(p);
            }
            if (CUR(p) != T_RPAREN)
                expected_in_list(p, "',' or ')' in argument list");
            advance(p);
            list = finish_list(p, mark);
            e = mk(p, N_CALL, t, e, list, 0);
            break;
        case T_LBRACK:
            t = advance(p);
            if (CUR(p) == T_DOTDOT) {
                advance(p);
                hi = CUR(p) == T_RBRACK ? 0 : parse_expr(p, 0);
                e = mk(p, N_SLICE, t, e, 0, hi);
            } else {
                lo = parse_expr(p, 0);
                if (CUR(p) == T_DOTDOT) {
                    advance(p);
                    hi = CUR(p) == T_RBRACK ? 0 : parse_expr(p, 0);
                    e = mk(p, N_SLICE, t, e, lo, hi);
                } else {
                    e = mk(p, N_INDEX, t, e, lo, 0);
                }
            }
            expect(p, T_RBRACK, "']'");
            break;
        case T_DOT:
            t = advance(p);
            e = mk(p, N_SELECT, t, e, expect_ident(p, "field name after '.'"), 0);
            break;
        case T_DOTSTAR:
            e = mk(p, N_DEREF, advance(p), e, 0, 0);
            break;
        case T_DOTBRACE:
            if (!full)
                return e;
            e = parse_literal(p, e);
            break;
        default:
            return e;
        }
    }
}

/* TypePrefix = TypeOp ( TypePrefix | Operand { PlainSuffix } ) */
static U32 parse_type_prefix(Parser *p, int tctx)
{
    U32 t, len = 0, inner;
    int k, kind;
    nest_in(p);
    t = advance(p);
    k = p->toks[t].kind;
    if (k == T_STAR) {
        kind = N_PTR_TYPE;
    } else if (k == T_QUESTION) {
        kind = N_OPT_TYPE;
    } else if (CUR(p) == T_RBRACK) {
        advance(p);
        kind = N_SLICE_TYPE;
    } else {
        len = parse_expr(p, 0);
        expect(p, T_RBRACK, "']' after array length");
        kind = N_ARRAY_TYPE;
    }
    k = CUR(p);
    if (k == T_STAR || k == T_QUESTION || k == T_LBRACK)
        inner = parse_type_prefix(p, tctx);
    else
        inner = parse_suffixes(p, parse_operand(p, tctx), 0);
    p->depth--;
    if (kind == N_ARRAY_TYPE)
        return mk(p, N_ARRAY_TYPE, t, len, inner, 0);
    return mk(p, kind, t, inner, 0, 0);
}

static void nest_in(Parser *p)
{
    if (++p->depth > MAX_NEST)
        perr(p, p->pos, 290, "nested too deeply (more than %d levels)", MAX_NEST);
}

static U32 parse_unary(Parser *p, int tctx)
{
    U32 t, n;
    int k = CUR(p);
    nest_in(p);
    switch (k) {
    case T_MINUS: case T_BANG: case T_TILDE: case T_AMP:
        t = advance(p);
        n = mk(p, N_UNARY, t, parse_unary(p, tctx), 0, 0);
        NODE(p, n).op = (U16)k;
        break;
    case T_STAR: case T_QUESTION: case T_LBRACK:
        n = parse_suffixes(p, parse_type_prefix(p, tctx), 1);
        break;
    default:
        n = parse_suffixes(p, parse_operand(p, tctx), 1);
    }
    p->depth--;
    return n;
}

/* Precedence climbing over levels 1..5 of spec 4. */
static U32 parse_binary(Parser *p, int minprec, int tctx)
{
    U32 lhs = parse_unary(p, tctx);
    for (;;) {
        int k = CUR(p), prec = binprec[k];
        U32 t, rhs;
        if (prec == 0 || prec < minprec)
            return lhs;
        t = advance(p);
        rhs = parse_binary(p, prec + 1, tctx);
        lhs = mk(p, N_BINARY, t, lhs, rhs, 0);
        NODE(p, lhs).op = (U16)k;
        if (prec == 3 && binprec[CUR(p)] == 3)
            perr(p, p->pos, 201, "comparison operators cannot be chained; use parentheses or '&&'");
    }
}

static U32 parse_expr(Parser *p, int tctx)
{
    return parse_binary(p, 1, tctx);
}

/* ---- statements ---- */

static U32 parse_stmt(Parser *p);

static int ends_stmt_list(int k, int in_case)
{
    return k == T_RBRACE || (in_case && (k == T_CASE || k == T_ELSE));
}

/* StmtList = [ Stmt ] { ";" [ Stmt ] }.  In a case clause it also ends at
 * 'case' and 'else'. */
static U32 parse_stmt_list(Parser *p, int in_case)
{
    U32 mark = p->nscratch;
    for (;;) {
        int k = CUR(p);
        if (ends_stmt_list(k, in_case))
            break;
        if (k == T_SEMI) {
            advance(p);
            continue;
        }
        if (k == T_EOF)
            expected(p, "'}'");
        push(p, parse_stmt(p));
        k = CUR(p);
        if (k == T_SEMI) {
            advance(p);
            continue;
        }
        if (ends_stmt_list(k, in_case))
            break;
        expected(p, "';' or newline after statement");
    }
    return finish_list(p, mark);
}

static U32 parse_block(Parser *p)
{
    U32 t, list;
    nest_in(p);
    t = expect(p, T_LBRACE, "'{'");
    list = parse_stmt_list(p, 0);
    expect(p, T_RBRACE, "'}'");
    p->depth--;
    return mk(p, N_BLOCK, t, list, 0, 0);
}

/* Cond = Expr [ ":=" Expr ] */
static U32 parse_cond(Parser *p)
{
    U32 e = parse_expr(p, 0), name;
    if (CUR(p) != T_DEFINE)
        return e;
    if (NODE(p, e).kind != N_IDENT)
        perr(p, ast_first_tok(p->ast, e), 214, "left side of ':=' in a condition must be an identifier");
    name = NODE(p, e).tok;
    advance(p);
    return mk(p, N_COND_BIND, name, name, parse_expr(p, 0), 0);
}

static U32 parse_if(Parser *p)
{
    U32 t = advance(p), cond, then, els = 0;
    cond = parse_cond(p);
    then = parse_block(p);
    if (CUR(p) == T_ELSE) {
        advance(p);
        if (CUR(p) == T_IF)
            els = parse_if(p);
        else if (CUR(p) == T_LBRACE)
            els = parse_block(p);
        else
            expected(p, "'if' or '{' after 'else'");
    }
    return mk(p, N_IF, t, cond, then, els);
}

static U32 parse_while(Parser *p, U32 label)
{
    U32 t = advance(p), cond, body;
    cond = parse_cond(p);
    body = parse_block(p);
    return mk(p, N_WHILE, t, cond, body, label);
}

/* ForHead = [ "&" ] IDENT [ "," IDENT ] "in" Expr [ ".." Expr ]
 * Fills rec[0..3]; returns FOR_REF or 0. */
static int parse_for_head(Parser *p, U32 *rec)
{
    int flags = 0;
    if (CUR(p) == T_AMP) {
        advance(p);
        flags = FOR_REF;
    }
    rec[0] = expect_ident(p, "loop variable name");
    rec[1] = 0;
    if (CUR(p) == T_COMMA) {
        advance(p);
        rec[1] = expect_ident(p, "index variable name");
    }
    expect(p, T_IN, "'in'");
    rec[2] = parse_expr(p, 0);
    rec[3] = 0;
    if (CUR(p) == T_DOTDOT) {
        advance(p);
        rec[3] = parse_expr(p, 0);
    }
    return flags;
}

static U32 parse_for(Parser *p, U32 label)
{
    U32 t = advance(p), rec[4], body, n;
    int flags = parse_for_head(p, rec);
    body = parse_block(p);
    n = mk(p, N_FOR, t, record(p, rec, 4), body, label);
    NODE(p, n).flags = (U8)flags;
    return n;
}

static int is_name(Parser *p, U32 tok, const char *s)
{
    Str n = intern_str(&p->ctx->names, p->toks[tok].aux);
    return n.len == strlen(s) && memcmp(n.p, s, n.len) == 0;
}

/* WorkerClause = "worker" "(" IDENT "," Expr ")" */
static U32 parse_worker(Parser *p)
{
    U32 t = advance(p), name, scratch;
    expect(p, T_LPAREN, "'(' after 'worker'");
    name = expect_ident(p, "worker context name");
    expect(p, T_COMMA, "',' after the worker context name");
    scratch = parse_expr(p, 0);
    expect(p, T_RPAREN, "')'");
    return mk(p, N_WORKER, t, name, scratch, 0);
}

/* ParallelStmt = "parallel" "(" Expr ")"
 *                ( "for" ForHead { Reduction } [ WorkerClause ] Block
 *                | [ WorkerClause ] Block ) .
 * After ')': 'for' selects a parallel loop, 'worker' or '{' a task block
 * (Appendix B note 12).  Only the loop form takes a label. */
static U32 parse_parallel(Parser *p, U32 label)
{
    U32 t = advance(p), rec[7], mark, body, n, pool;
    int flags;
    expect(p, T_LPAREN, "'(' after 'parallel'");
    pool = parse_expr(p, 0);
    expect(p, T_RPAREN, "')'");
    if (CUR(p) == T_WORKER || CUR(p) == T_LBRACE) {
        U32 w = 0;
        if (label)
            perr(p, label, 215, "a label is only allowed on a parallel loop ('parallel(...) for ...'), not on a task block");
        if (CUR(p) == T_WORKER)
            w = parse_worker(p);
        body = parse_block(p);
        return mk(p, N_TASKS, t, pool, body, w);
    }
    rec[0] = pool;
    if (CUR(p) != T_FOR)
        expected(p, "'for', 'worker' or '{' after 'parallel(...)'");
    advance(p);
    flags = parse_for_head(p, rec + 1);
    mark = p->nscratch;
    while (CUR(p) == T_REDUCE) {
        U32 rt = advance(p), optok = 0, var, r;
        int k;
        expect(p, T_LPAREN, "'(' after 'reduce'");
        k = CUR(p);
        if (k == T_PLUS || k == T_STAR || k == T_AMP || k == T_PIPE || k == T_CARET) {
            advance(p);
        } else if (k == T_IDENT) {
            optok = advance(p);
            if (!is_name(p, optok, "min") && !is_name(p, optok, "max"))
                perr(p, optok, 216, "reduction operator must be one of + * & | ^ min max");
        } else {
            expected(p, "reduction operator (+ * & | ^ min max)");
        }
        expect(p, T_RPAREN, "')'");
        var = expect_ident(p, "reduction variable name");
        r = mk(p, N_REDUCE, rt, optok, var, 0);
        NODE(p, r).op = (U16)k;
        push(p, r);
    }
    rec[5] = finish_list(p, mark);
    rec[6] = CUR(p) == T_WORKER ? parse_worker(p) : 0;
    body = parse_block(p);
    n = mk(p, N_PARALLEL, t, record(p, rec, 7), body, label);
    NODE(p, n).flags = (U8)flags;
    return n;
}

static U32 parse_switch(Parser *p)
{
    U32 t = advance(p), subject, mark, list;
    subject = parse_expr(p, 0);
    expect(p, T_LBRACE, "'{' after switch operand");
    mark = p->nscratch;
    for (;;) {
        int k = CUR(p);
        U32 ct, exprs = 0, body, c;
        if (k == T_RBRACE)
            break;
        if (k == T_CASE) {
            ct = advance(p);
            exprs = parse_expr_list(p);
        } else if (k == T_ELSE) {
            ct = advance(p);
        } else {
            expected(p, "'case', 'else' or '}' in switch");
            return 0;
        }
        expect(p, T_COLON, "':' after case");
        body = parse_stmt_list(p, 1);
        c = mk(p, N_CASE, ct, exprs, body, 0);
        if (k == T_ELSE)
            NODE(p, c).flags = CASE_ELSE;
        push(p, c);
    }
    advance(p);
    list = finish_list(p, mark);
    return mk(p, N_SWITCH, t, subject, list, 0);
}

/* AssertStmt = ("assert"|"audit") "(" Expr [ "," STRING { "," Expr } ] [ "," ] ")" */
static U32 parse_assert(Parser *p)
{
    U32 t = advance(p), cond, msg = 0, args = 0, n;
    int audit = p->toks[t].kind == T_AUDIT;
    expect(p, T_LPAREN, audit ? "'(' after 'audit'" : "'(' after 'assert'");
    cond = parse_expr(p, 0);
    if (CUR(p) == T_COMMA) {
        advance(p);
        if (CUR(p) == T_STRING) {
            U32 mark;
            const Token *st = CURTOK(p);
            msg = mk(p, N_STRING, advance(p), st->aux, 0, 0);
            mark = p->nscratch;
            while (CUR(p) == T_COMMA) {
                advance(p);
                if (CUR(p) == T_RPAREN)
                    break;
                push(p, parse_expr(p, 0));
            }
            args = finish_list(p, mark);
        } else if (CUR(p) != T_RPAREN) {
            expected(p, "message string literal");
        }
    }
    if (CUR(p) != T_RPAREN)
        expected_in_list(p, "',' or ')'");
    advance(p);
    n = mk(p, N_ASSERT, t, cond, msg, args);
    if (audit)
        NODE(p, n).flags = ASSERT_AUDIT;
    return n;
}

/* The single left-hand identifier of x :: e, x : T ..., label: loop. */
static U32 single_ident(Parser *p, U32 mark, const char *what)
{
    U32 e = p->scratch[mark];
    if (p->nscratch - mark != 1)
        perr(p, ast_first_tok(p->ast, p->scratch[mark + 1]), 212, "%s takes exactly one identifier on the left", what);
    if (NODE(p, e).kind != N_IDENT)
        perr(p, ast_first_tok(p->ast, e), 213, "%s needs an identifier on the left", what);
    p->nscratch = mark;
    return NODE(p, e).tok;
}

/* SimpleStmt = ExprList [ SimpleTail ]  (cover grammar; shapes per 3.2) */
static U32 parse_simple(Parser *p)
{
    U32 mark = p->nscratch, first, t, lhs, n, i, name;
    int k;
    first = parse_expr(p, 0);
    push(p, first);
    while (CUR(p) == T_COMMA) {
        advance(p);
        if (!first_expr[CUR(p)])
            break;
        push(p, parse_expr(p, 0));
    }
    k = CUR(p);
    switch (k) {
    case T_DEFINE:
        for (i = mark; i < p->nscratch; i++)
            if (NODE(p, p->scratch[i]).kind != N_IDENT)
                perr(p, ast_first_tok(p->ast, p->scratch[i]), 211, "left side of ':=' must be identifiers");
        t = advance(p);
        lhs = finish_list(p, mark);
        return mk(p, N_DEFINE, t, lhs, parse_expr_list(p), 0);
    case T_ASSIGN:
        t = advance(p);
        lhs = finish_list(p, mark);
        return mk(p, N_ASSIGN, t, lhs, parse_expr_list(p), 0);
    case T_PLUS_ASSIGN: case T_MINUS_ASSIGN: case T_STAR_ASSIGN:
    case T_SLASH_ASSIGN: case T_PERCENT_ASSIGN: case T_PLUSPCT_ASSIGN:
    case T_MINUSPCT_ASSIGN: case T_STARPCT_ASSIGN: case T_AMP_ASSIGN:
    case T_PIPE_ASSIGN: case T_CARET_ASSIGN: case T_SHL_ASSIGN: case T_SHR_ASSIGN:
        if (p->nscratch - mark != 1)
            perr(p, ast_first_tok(p->ast, p->scratch[mark + 1]), 212, "compound assignment takes exactly one operand on the left");
        p->nscratch = mark;
        t = advance(p);
        n = mk(p, N_OP_ASSIGN, t, first, parse_expr(p, 0), 0);
        NODE(p, n).op = (U16)k;
        return n;
    case T_COLON2:
        name = single_ident(p, mark, "constant declaration");
        advance(p);
        return mk(p, N_CONST, name, name, 0, parse_expr(p, 0));
    case T_COLON:
        advance(p);
        k = CUR(p);
        if (k == T_WHILE || k == T_FOR || k == T_PARALLEL) {
            name = single_ident(p, mark, "loop label");
            if (k == T_WHILE)
                return parse_while(p, name);
            if (k == T_FOR)
                return parse_for(p, name);
            return parse_parallel(p, name);
        }
        name = single_ident(p, mark, "declaration");
        {
            U32 type = parse_expr(p, 1);
            if (CUR(p) == T_ASSIGN) {
                advance(p);
                return mk(p, N_VAR, name, name, type, parse_expr(p, 0));
            }
            if (CUR(p) == T_COLON) {
                advance(p);
                return mk(p, N_CONST, name, name, type, parse_expr(p, 0));
            }
            return mk(p, N_VAR, name, name, type, 0);
        }
    default:
        if (p->nscratch - mark != 1)
            perr(p, ast_first_tok(p->ast, first), 210, "an expression list is not a statement");
        p->nscratch = mark;
        if (NODE(p, first).kind != N_CALL) {
            /* the shape error (at the expression) precedes any syntax
             * error after it in source order */
            perr(p, ast_first_tok(p->ast, first), 210, "expression is not a statement (only a call can be used as a statement)");
        }
        return mk(p, N_EXPR_STMT, NODE(p, first).tok, first, 0, 0);
    }
}

static U32 parse_stmt(Parser *p)
{
    U32 t, n;
    switch (CUR(p)) {
    case T_LBRACE:
        return parse_block(p);
    case T_IF:
        return parse_if(p);
    case T_WHILE:
        return parse_while(p, 0);
    case T_FOR:
        return parse_for(p, 0);
    case T_PARALLEL:
        return parse_parallel(p, 0);
    case T_SWITCH:
        return parse_switch(p);
    case T_RETURN:
        t = advance(p);
        return mk(p, N_RETURN, t, first_expr[CUR(p)] ? parse_expr_list(p) : 0, 0, 0);
    case T_BREAK:
    case T_CONTINUE:
        n = CUR(p) == T_BREAK ? N_BREAK : N_CONTINUE;
        t = advance(p);
        return mk(p, (int)n, t, CUR(p) == T_IDENT ? advance(p) : 0, 0, 0);
    case T_DEFER:
        t = advance(p);
        return mk(p, N_DEFER, t, CUR(p) == T_LBRACE ? parse_block(p) : parse_simple(p), 0, 0);
    case T_UNSAFE:
        t = advance(p);
        if (CUR(p) != T_LBRACE)
            expected(p, "'{' after 'unsafe' (an 'unsafe fn' expression cannot start a statement)");
        return mk(p, N_UNSAFE, t, parse_block(p), 0, 0);
    case T_HASH_UNCHECKED:
        t = advance(p);
        if (CUR(p) != T_LBRACE)
            expected(p, "'{' after '#unchecked'");
        return mk(p, N_UNCHECKED, t, parse_block(p), 0, 0);
    case T_HASH_INSERT:
        t = advance(p);
        return mk(p, N_INSERT, t, parse_expr(p, 0), 0, 0);
    case T_HASH_ZONE: {
        /* ZoneStmt = "#zone" Expr Block; the name ends before '{' */
        U32 name;
        t = advance(p);
        name = parse_expr(p, 0);
        return mk(p, N_ZONE, t, name, parse_block(p), 0);
    }
    case T_HASH_COUNT: {
        /* CountStmt = "#count" Expr [ "," Expr ] */
        U32 name, amount = 0;
        t = advance(p);
        name = parse_expr(p, 0);
        if (CUR(p) == T_COMMA) {
            advance(p);
            amount = parse_expr(p, 0);
        }
        return mk(p, N_COUNTER, t, name, amount, 0);
    }
    case T_ASSERT:
    case T_AUDIT:
        return parse_assert(p);
    default:
        if (!first_expr[CUR(p)])
            expected(p, "statement");
        return parse_simple(p);
    }
}

/* ---- top level ---- */

static U32 parse_test(Parser *p)
{
    U32 t = advance(p), name, param = 0, st;
    st = expect(p, T_STRING, "test name string after 'test'");
    name = mk(p, N_STRING, st, p->toks[st].aux, 0, 0);
    if (CUR(p) == T_LPAREN) {
        advance(p);
        if (CUR(p) != T_RPAREN)
            param = parse_param(p);
        expect(p, T_RPAREN, "')' after test parameter");
    }
    return mk(p, N_TEST, t, name, param, parse_block(p));
}

static U32 parse_top(Parser *p)
{
    U32 name, type, n, t;
    int pub = 0;
    if (CUR(p) == T_PUB) {
        advance(p);
        pub = 1;
        if (CUR(p) != T_IDENT)
            expected(p, "declaration name after 'pub'");
    }
    if (CUR(p) == T_TEST)
        return parse_test(p);
    if (CUR(p) == T_HASH_INSERT) {
        t = advance(p);
        return mk(p, N_INSERT, t, parse_expr(p, 0), 0, 0);
    }
    name = expect_ident(p, "declaration");
    if (CUR(p) == T_COLON2) {
        advance(p);
        n = mk(p, N_CONST, name, name, 0, parse_expr(p, 0));
    } else if (CUR(p) == T_COLON) {
        advance(p);
        type = parse_expr(p, 1);
        if (CUR(p) != T_COLON) {
            if (CUR(p) == T_ASSIGN || CUR(p) == T_SEMI)
                perr(p, name, 221, "module-level variables are not allowed (declare a constant with '::' or 'x : T : value')");
            expected(p, "':' after the declared type");
        }
        advance(p);
        n = mk(p, N_CONST, name, name, type, parse_expr(p, 0));
    } else {
        expected(p, "'::' or ':' after declaration name");
        return 0;
    }
    if (pub)
        NODE(p, n).flags = DECL_PUB;
    return n;
}

int parse_file(Ctx *ctx, File *f)
{
    /* heap-allocated: its fields change between setjmp and longjmp, which
     * would make an automatic object indeterminate (C89 7.6.2.1) */
    Parser *p = (Parser *)xmalloc(sizeof(Parser));
    U32 mark;
    if (!tables_ready)
        init_tables();
    memset(p, 0, sizeof *p);
    p->ctx = ctx;
    p->f = f;
    p->ast = &f->ast;
    p->toks = f->toks;
    p->pos = 1;     /* skip T_BOF */
    ast_free(&f->ast);
    ast_init(&f->ast, f->ntoks / 2 + 16);
    if (setjmp(p->jb)) {
        free(p->scratch);
        free(p);
        return 0;
    }
    mark = p->nscratch;
    for (;;) {
        int k = CUR(p);
        if (k == T_EOF)
            break;
        if (k == T_SEMI) {
            advance(p);
            continue;
        }
        push(p, parse_top(p));
        if (CUR(p) == T_SEMI)
            advance(p);
        else
            expected(p, "';' or newline after declaration");
    }
    f->ast.root = mk(p, N_FILE, 0, finish_list(p, mark), 0, 0);
    free(p->scratch);
    free(p);
    return 1;
}
