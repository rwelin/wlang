/* ast.c - AST storage and the s-expression dump used by tests.
 *
 * Dump format: every node prints as "(head item...)" where items are atoms
 * (names, operators, flags) or child nodes; leaves print bare:
 *   identifiers as their name, integers in decimal, floats as written,
 *   strings quoted with C-like escapes, characters as (char N),
 *   true/false/none/#system as themselves, .name and $name likewise.
 * An absent optional child prints as "-".  A node is printed on one line if
 * it contains no block and fits in 80 columns; otherwise its items are
 * packed onto lines and any child that does not fit starts a new line
 * indented by two spaces (after which every further child gets its own
 * line).  Statements of a block and declarations of a file always get one
 * line each.
 */
#include <stdlib.h>
#include <string.h>
#include "file.h"

const char *const node_kind_names[] = {
    "null",
    "ident", "int", "float", "char", "string", "true", "false", "none",
    "implicit-sel", "poly", "#system", "paren", "unary",
    "ptr", "opt", "slice-of", "array",
    "distinct", "run", "import", "error", "foreign", "export", "spread",
    "binary", "call", "index", "slice", "sel", "deref",
    "lit", "=",
    "fn", "param", "result", "contract",
    "struct", "field", "enum", "member", "union", "variant",
    "block", "if", "bind", "while", "for", "parallel", "reduce",
    "tasks", "worker",
    "switch", "case", "return", "break", "continue", "defer",
    "unsafe", "unchecked", "insert", "zone", "count", "assert", "expr",
    "define", "assign", "op-assign", "const", "var",
    "test", "file"
};

typedef char node_kind_names_check[(sizeof node_kind_names / sizeof node_kind_names[0] == N_COUNT) ? 1 : -1];

void ast_init(Ast *ast, U32 expected_nodes)
{
    memset(ast, 0, sizeof *ast);
    ast->nodes = (Node *)grow_array(0, &ast->capnodes, expected_nodes < 16 ? 16 : expected_nodes, sizeof(Node));
    memset(&ast->nodes[0], 0, sizeof(Node));
    ast->nnodes = 1;
    ast->extra = (U32 *)grow_array(0, &ast->capextra, expected_nodes / 2 + 16, sizeof(U32));
    ast->extra[0] = 0;
    ast->nextra = 1;
}

void ast_free(Ast *ast)
{
    free(ast->nodes);
    free(ast->extra);
    memset(ast, 0, sizeof *ast);
}

/* ---- dump ---- */

enum {
    IT_ATOM,    /* s: literal text */
    IT_NAME,    /* v: token index of an identifier (0 prints "-") */
    IT_NODE,    /* v: node index (0 prints "-") */
    IT_LIST,    /* v: list index, s: label -> "(label elems...)" */
    IT_NUM,     /* v: printed in decimal */
    IT_STR      /* v: index into File.strs, printed quoted */
};

typedef struct Item {
    int type;
    U32 v;
    const char *s;
} Item;

typedef struct Dumper {
    Ctx *ctx;
    File *f;
    Ast *ast;
    Item *items;
    U32 nitems, capitems;
} Dumper;

#define WIDTH 80

static void add(Dumper *d, int type, U32 v, const char *s)
{
    if (d->nitems == d->capitems)
        d->items = (Item *)grow_array(d->items, &d->capitems, d->nitems + 1, sizeof(Item));
    d->items[d->nitems].type = type;
    d->items[d->nitems].v = v;
    d->items[d->nitems].s = s;
    d->nitems++;
}

static void add_list_elems(Dumper *d, U32 l)
{
    U32 i, n = AST_LIST_LEN(d->ast, l);
    for (i = 0; i < n; i++)
        add(d, IT_NODE, AST_LIST_AT(d->ast, l, i), 0);
}

static const char *op_name(int k)
{
    return tok_names[k];
}

static const char *unary_name(int k)
{
    switch (k) {
    case T_MINUS: return "neg";
    case T_BANG: return "not";
    case T_TILDE: return "bitnot";
    default: return "addr";
    }
}

/* Pushes the items of the thing `it` (an IT_NODE with v != 0 or an IT_LIST)
 * and returns its head, or 0 if it is a leaf printed bare by put_leaf. */
static const char *collect(Dumper *d, const Item *it)
{
    const Node *n;
    U32 *x;
    if (it->type == IT_LIST) {
        add_list_elems(d, it->v);
        return it->s;
    }
    n = &d->ast->nodes[it->v];
    x = d->ast->extra;
    switch (n->kind) {
    case N_IDENT: case N_INT: case N_FLOAT: case N_STRING: case N_TRUE:
    case N_FALSE: case N_NONE: case N_IMPLICIT_SEL: case N_POLY: case N_HASH_SYSTEM:
        return 0;
    case N_CHAR:
        add(d, IT_NUM, n->a, 0);
        return "char";
    case N_FOREIGN: case N_EXPORT:
        add(d, IT_STR, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return node_kind_names[n->kind];
    case N_PAREN: case N_DISTINCT: case N_RUN: case N_DEREF: case N_SPREAD:
    case N_PTR_TYPE: case N_OPT_TYPE: case N_SLICE_TYPE:
    case N_DEFER: case N_UNSAFE: case N_UNCHECKED: case N_INSERT: case N_EXPR_STMT:
        add(d, IT_NODE, n->a, 0);
        return node_kind_names[n->kind];
    case N_UNARY:
        add(d, IT_NODE, n->a, 0);
        return unary_name(n->op);
    case N_IMPORT: case N_ERROR_DECL:
        add(d, IT_STR, n->a, 0);
        return node_kind_names[n->kind];
    case N_ZONE: case N_COUNTER:
        add(d, IT_NODE, n->a, 0);
        if (n->b)
            add(d, IT_NODE, n->b, 0);
        return node_kind_names[n->kind];
    case N_ARRAY_TYPE: case N_INDEX:
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return node_kind_names[n->kind];
    case N_BINARY:
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return op_name(n->op);
    case N_OP_ASSIGN:
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return op_name(n->op);
    case N_CALL:
        add(d, IT_NODE, n->a, 0);
        add_list_elems(d, n->b);
        return "call";
    case N_SLICE:
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        add(d, IT_NODE, n->c, 0);
        return "slice";
    case N_SELECT:
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NAME, n->b, 0);
        return "sel";
    case N_LITERAL:
        add(d, IT_NODE, n->a, 0);
        add_list_elems(d, n->b);
        return "lit";
    case N_FIELD_INIT:
        add(d, IT_NAME, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return "=";
    case N_FN:
        if (n->flags & FN_UNSAFE)
            add(d, IT_ATOM, 0, "unsafe");
        add(d, IT_LIST, n->a, "params");
        if (n->flags & FN_ARROW)
            add(d, IT_LIST, n->b, "results");
        add_list_elems(d, x[n->c]);
        if (x[n->c + 1])
            add(d, IT_NODE, x[n->c + 1], 0);
        return (n->flags & FN_TYPE) ? "fn-type" : "fn";
    case N_PARAM:
        if (n->flags & PARAM_POLY)
            add(d, IT_ATOM, 0, "$");
        add(d, IT_NAME, n->a, 0);
        if (n->flags & PARAM_VARIADIC)
            add(d, IT_ATOM, 0, "..");
        add(d, IT_NODE, n->b, 0);
        return "param";
    case N_RESULT:
        if (n->a)
            add(d, IT_NAME, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return "result";
    case N_CONTRACT:
        if (n->flags & CONTRACT_AUDIT)
            add(d, IT_ATOM, 0, "audit");
        add(d, IT_NODE, n->a, 0);
        return (n->flags & CONTRACT_ENSURES) ? "ensures" : "requires";
    case N_STRUCT:
        add_list_elems(d, n->a);
        return "struct";
    case N_FIELD:
        if (n->flags & DECL_PUB)
            add(d, IT_ATOM, 0, "pub");
        add(d, IT_NAME, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return "field";
    case N_ENUM:
        add(d, IT_NODE, n->a, 0);
        add_list_elems(d, n->b);
        return "enum";
    case N_MEMBER: case N_VARIANT:
        add(d, IT_NAME, n->a, 0);
        if (n->b)
            add(d, IT_NODE, n->b, 0);
        return node_kind_names[n->kind];
    case N_UNION:
        add_list_elems(d, n->a);
        return "union";
    case N_BLOCK:
        add_list_elems(d, n->a);
        return "block";
    case N_IF:
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        if (n->c)
            add(d, IT_NODE, n->c, 0);
        return "if";
    case N_COND_BIND:
        add(d, IT_NAME, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return "bind";
    case N_WHILE:
        if (n->c) {
            add(d, IT_NAME, n->c, 0);
            add(d, IT_ATOM, 0, ":");
        }
        add(d, IT_NODE, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return "while";
    case N_FOR: case N_PARALLEL: {
        U32 r = n->a;
        if (n->c) {
            add(d, IT_NAME, n->c, 0);
            add(d, IT_ATOM, 0, ":");
        }
        if (n->kind == N_PARALLEL) {
            add(d, IT_NODE, x[r], 0);
            r++;
        }
        if (n->flags & FOR_REF)
            add(d, IT_ATOM, 0, "&");
        add(d, IT_NAME, x[r], 0);
        if (x[r + 1])
            add(d, IT_NAME, x[r + 1], 0);
        add(d, IT_ATOM, 0, "in");
        add(d, IT_NODE, x[r + 2], 0);
        if (x[r + 3]) {
            add(d, IT_ATOM, 0, "..");
            add(d, IT_NODE, x[r + 3], 0);
        }
        if (n->kind == N_PARALLEL) {
            add_list_elems(d, x[r + 4]);
            if (x[r + 5])
                add(d, IT_NODE, x[r + 5], 0);
        }
        add(d, IT_NODE, n->b, 0);
        return node_kind_names[n->kind];
    }
    case N_TASKS:
        add(d, IT_NODE, n->a, 0);
        if (n->c)
            add(d, IT_NODE, n->c, 0);
        add(d, IT_NODE, n->b, 0);
        return "tasks";
    case N_WORKER:
        add(d, IT_NAME, n->a, 0);
        add(d, IT_NODE, n->b, 0);
        return "worker";
    case N_REDUCE:
        if (n->op == T_IDENT)
            add(d, IT_NAME, n->a, 0);
        else
            add(d, IT_ATOM, 0, tok_names[n->op]);
        add(d, IT_NAME, n->b, 0);
        return "reduce";
    case N_SWITCH:
        add(d, IT_NODE, n->a, 0);
        add_list_elems(d, n->b);
        return "switch";
    case N_CASE:
        add_list_elems(d, n->a);
        add(d, IT_ATOM, 0, ":");
        add_list_elems(d, n->b);
        return (n->flags & CASE_ELSE) ? "else" : "case";
    case N_RETURN:
        add_list_elems(d, n->a);
        return "return";
    case N_BREAK: case N_CONTINUE:
        if (n->a)
            add(d, IT_NAME, n->a, 0);
        return node_kind_names[n->kind];
    case N_ASSERT:
        add(d, IT_NODE, n->a, 0);
        if (n->b)
            add(d, IT_NODE, n->b, 0);
        add_list_elems(d, n->c);
        return (n->flags & ASSERT_AUDIT) ? "audit" : "assert";
    case N_DEFINE: case N_ASSIGN:
        add(d, IT_LIST, n->a, "lhs");
        add(d, IT_LIST, n->b, "rhs");
        return node_kind_names[n->kind];
    case N_CONST: case N_VAR:
        if (n->flags & DECL_PUB)
            add(d, IT_ATOM, 0, "pub");
        add(d, IT_NAME, n->a, 0);
        if (n->b || n->kind == N_VAR) {
            add(d, IT_ATOM, 0, ":");
            add(d, IT_NODE, n->b, 0);
        }
        if (n->c) {
            add(d, IT_ATOM, 0, n->kind == N_VAR ? "=" : "::");
            add(d, IT_NODE, n->c, 0);
        }
        return node_kind_names[n->kind];
    case N_TEST:
        add(d, IT_NODE, n->a, 0);
        if (n->b)
            add(d, IT_NODE, n->b, 0);
        add(d, IT_NODE, n->c, 0);
        return "test";
    case N_FILE:
        add_list_elems(d, n->a);
        return "file";
    default:
        add(d, IT_ATOM, 0, "?");
        return "unknown";
    }
}

static void put_quoted(Buf *out, Str s)
{
    U32 i;
    static const char hex[] = "0123456789abcdef";
    buf_putc(out, '"');
    for (i = 0; i < s.len; i++) {
        U8 c = (U8)s.p[i];
        switch (c) {
        case '"': buf_puts(out, "\\\""); break;
        case '\\': buf_puts(out, "\\\\"); break;
        case '\n': buf_puts(out, "\\n"); break;
        case '\r': buf_puts(out, "\\r"); break;
        case '\t': buf_puts(out, "\\t"); break;
        default:
            if (c < 0x20 || c >= 0x7F) {
                buf_puts(out, "\\x");
                buf_putc(out, hex[c >> 4]);
                buf_putc(out, hex[c & 15]);
            } else {
                buf_putc(out, c);
            }
        }
    }
    buf_putc(out, '"');
}

static void put_name(Dumper *d, Buf *out, U32 tok)
{
    Str s;
    if (!tok) {
        buf_putc(out, '-');
        return;
    }
    s = intern_str(&d->ctx->names, d->f->toks[tok].aux);
    buf_putn(out, s.p, s.len);
}

/* Prints a bare leaf node. */
static void put_leaf(Dumper *d, Buf *out, U32 nidx)
{
    const Node *n = &d->ast->nodes[nidx];
    const Token *t = &d->f->toks[n->tok];
    char num[32];
    switch (n->kind) {
    case N_IDENT:
        put_name(d, out, n->tok);
        break;
    case N_INT:
        u64_to_dec(d->f->ints[n->a], num);
        buf_puts(out, num);
        break;
    case N_FLOAT:
        buf_putn(out, (const char *)d->f->src + t->off, t->len);
        break;
    case N_STRING:
        put_quoted(out, d->f->strs[n->a]);
        break;
    case N_TRUE: buf_puts(out, "true"); break;
    case N_FALSE: buf_puts(out, "false"); break;
    case N_NONE: buf_puts(out, "none"); break;
    case N_HASH_SYSTEM: buf_puts(out, "#system"); break;
    case N_IMPLICIT_SEL:
        buf_putc(out, '.');
        put_name(d, out, n->a);
        break;
    case N_POLY:
        buf_putc(out, '$');
        put_name(d, out, n->a);
        break;
    default:
        buf_puts(out, "?");
    }
}

static void put_atom(Dumper *d, Buf *out, const Item *it)
{
    if (it->type == IT_NAME)
        put_name(d, out, it->v);
    else if (it->type == IT_NUM)
        buf_putul(out, (unsigned long)it->v);
    else if (it->type == IT_STR)
        put_quoted(out, d->f->strs[it->v]);
    else
        buf_puts(out, it->s);
}

static int is_thing(const Item *it)
{
    return (it->type == IT_NODE && it->v) || it->type == IT_LIST;
}

/* Renders `it` on one line.  Sets *block if the subtree contains a block. */
static void flat(Dumper *d, const Item *it0, Buf *out, int *block)
{
    Item it = *it0;
    U32 base, i, end;
    const char *head;
    if (it.type == IT_NODE && !it.v) {
        buf_putc(out, '-');
        return;
    }
    if (it.type != IT_NODE && it.type != IT_LIST) {
        put_atom(d, out, &it);
        return;
    }
    if (it.type == IT_NODE && (d->ast->nodes[it.v].kind == N_BLOCK || d->ast->nodes[it.v].kind == N_SWITCH ||
                               d->ast->nodes[it.v].kind == N_FILE))
        *block = 1;
    base = d->nitems;
    head = collect(d, &it);
    if (!head) {
        put_leaf(d, out, it.v);
        d->nitems = base;
        return;
    }
    end = d->nitems;
    buf_putc(out, '(');
    buf_puts(out, head);
    for (i = base; i < end; i++) {
        Item child = d->items[i];
        buf_putc(out, ' ');
        flat(d, &child, out, block);
    }
    buf_putc(out, ')');
    d->nitems = base;
}

static void newline(Buf *out, int indent)
{
    int i;
    buf_putc(out, '\n');
    for (i = 0; i < indent; i++)
        buf_putc(out, ' ');
}

/* Renders `it` starting at column col (indentation level `indent`);
 * returns the column after it. */
static int render(Dumper *d, const Item *it0, Buf *out, int indent, int col)
{
    Item it = *it0;
    Buf tmp;
    int block = 0, broke = 0;
    U32 base, i, end;
    const char *head;

    tmp.p = 0;
    tmp.n = tmp.cap = 0;
    flat(d, &it, &tmp, &block);
    if (!block && col + (int)tmp.n <= WIDTH) {
        buf_putn(out, tmp.p, tmp.n);
        col += (int)tmp.n;
        buf_free(&tmp);
        return col;
    }
    buf_free(&tmp);
    if (!is_thing(&it)) {
        /* an atom that does not fit: print it anyway */
        flat(d, &it, out, &block);
        return col + 1;
    }

    /* statements and declarations always go one per line */
    if (it.type == IT_NODE && (d->ast->nodes[it.v].kind == N_BLOCK || d->ast->nodes[it.v].kind == N_FILE))
        broke = 1;
    base = d->nitems;
    head = collect(d, &it);
    end = d->nitems;
    buf_putc(out, '(');
    buf_puts(out, head);
    col += 1 + (int)strlen(head);
    for (i = base; i < end; i++) {
        Item child = d->items[i];
        int cblock = 0;
        Buf ct;
        ct.p = 0;
        ct.n = ct.cap = 0;
        flat(d, &child, &ct, &cblock);
        if (!broke && !cblock && col + 1 + (int)ct.n <= WIDTH) {
            buf_putc(out, ' ');
            buf_putn(out, ct.p, ct.n);
            col += 1 + (int)ct.n;
        } else {
            newline(out, indent + 2);
            col = render(d, &child, out, indent + 2, indent + 2);
            if (cblock || is_thing(&child))
                broke = 1;
        }
        buf_free(&ct);
    }
    buf_putc(out, ')');
    d->nitems = base;
    return col + 1;
}

void ast_dump(Ctx *ctx, File *f, Buf *out)
{
    Dumper d;
    Item root;
    d.ctx = ctx;
    d.f = f;
    d.ast = &f->ast;
    d.items = 0;
    d.nitems = d.capitems = 0;
    root.type = IT_NODE;
    root.v = f->ast.root;
    root.s = 0;
    render(&d, &root, out, 0, 0);
    buf_putc(out, '\n');
    free(d.items);
}
