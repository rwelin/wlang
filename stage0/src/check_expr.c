/* check_expr.c - expressions (spec 7): literal typing, names, operators,
 * selection, indexing, slicing, composite literals, places. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "checkint.h"
#include "ir.h"
#include "fltparse.h"

/* ---- small helpers ---- */

U32 strip_paren(U32 n)
{
    while (ND(n).kind == N_PAREN)
        n = ND(n).a;
    return n;
}

int is_blank(U32 n)
{
    n = strip_paren(n);
    return ND(n).kind == N_IDENT && TOKNAME(ND(n).tok) == ck.names_blank;
}

static int is_arith_op(int op)
{
    switch (op) {
    case T_PLUS: case T_MINUS: case T_STAR: case T_SLASH: case T_PERCENT:
    case T_PLUSPCT: case T_MINUSPCT: case T_STARPCT:
    case T_AMP: case T_PIPE: case T_CARET: case T_SHL: case T_SHR:
        return 1;
    default:
        return 0;
    }
}

static int is_cmp_op(int op)
{
    return op == T_EQ || op == T_NE || op == T_LT || op == T_LE || op == T_GT || op == T_GE;
}

int is_untyped_lit(U32 n)
{
    for (;;) {
        Node *nd = &ND(n);
        switch (nd->kind) {
        case N_INT: case N_FLOAT: case N_CHAR:
            return 1;
        case N_PAREN:
            n = nd->a;
            break;
        case N_UNARY:
            if (nd->op != T_MINUS && nd->op != T_TILDE)   /* expr.untyped.def */
                return 0;
            n = nd->a;
            break;
        case N_BINARY:
            if (!is_arith_op(nd->op) || !is_untyped_lit(nd->a))
                return 0;
            n = nd->b;
            break;
        default:
            return 0;
        }
    }
}

/* Does n need an expected type to be typed? */
static int needs_context(U32 n)
{
    Node *nd;
    n = strip_paren(n);
    nd = &ND(n);
    if (is_untyped_lit(n))
        return 1;
    switch (nd->kind) {
    case N_NONE: case N_IMPLICIT_SEL:
        return 1;
    case N_LITERAL:
        return nd->a == 0;
    case N_CALL:
        return ND(strip_paren(nd->a)).kind == N_IMPLICIT_SEL;
    default:
        return 0;
    }
}

static const char *op_name(int op)
{
    return tok_names[op];
}

int types_comparable(U32 t)
{
    switch (TKIND(type_base(t))) {
    case TY_INT: case TY_FLOAT: case TY_BOOL: case TY_RUNE: case TY_ENUM:
    case TY_ERROR: case TY_STRING: case TY_PTR: case TY_ANY: case TY_FN:
    case TY_RAWPTR: case TY_TYPE:
        return 1;
    default:
        return 0;
    }
}

static U32 wrap_val(U32 v, U32 opt_type)
{
    return v ? val_simple(VK_SOME, opt_type, v, 0) : 0;
}

void mark_impure(int reason, U32 node, U32 rname)
{
    Func *fu;
    if (!ck.fn)
        return;
    fu = &prog.funcs[ck.fn->func];
    if (fu->flags & FN_F_LOCAL_IMPURE)
        return;
    fu->flags |= FN_F_LOCAL_IMPURE;
    fu->reason = (U32)reason;
    fu->rfile = ck.file;
    fu->roff = node_off(node);
    fu->rname = rname;
}

void record_call_edge(U32 callee)
{
    if (!ck.fn)
        return;
    if (ck.nedges == ck.capedges)
        ck.edges = (Edge *)grow_array(ck.edges, &ck.capedges, ck.nedges + 1, sizeof(Edge));
    ck.edges[ck.nedges].caller = ck.fn->func;
    ck.edges[ck.nedges].callee = callee;
    ck.nedges++;
}

void check_pure_call(U32 callee_func, U32 call_node)
{
    PureSite *ps;
    U32 callee = strip_paren(ND(call_node).a);
    if (!ck.pure)
        return;
    if (ck.npsites == ck.cappsites)
        ck.psites = (PureSite *)grow_array(ck.psites, &ck.cappsites, ck.npsites + 1, sizeof(PureSite));
    ps = &ck.psites[ck.npsites++];
    ps->func = callee_func;
    ps->file = ck.file;
    ps->tok = ast_first_tok(&ck.f->ast, call_node);
    ps->caller_name = ND(callee).kind == N_IDENT ? TOKNAME(ND(callee).tok) :
                      ND(callee).kind == N_SELECT ? TOKNAME(ND(callee).b) : 0;
}

/* ---- untyped literals (spec 7.1) ---- */

enum { LC_CHAR = 1, LC_INT = 2, LC_FLOAT = 3 };

static int lit_class(U32 n)
{
    Node *nd = &ND(n);
    int a, b;
    switch (nd->kind) {
    case N_INT: return LC_INT;
    case N_FLOAT: return LC_FLOAT;
    case N_CHAR: return LC_CHAR;
    case N_PAREN: case N_UNARY: return lit_class(nd->a);
    default:
        a = lit_class(nd->a);
        b = lit_class(nd->b);
        return a > b ? a : b;
    }
}

static int lit_ok(U32 n, U32 t)
{
    Node *nd = &ND(n);
    int k = TKIND(type_base(t));
    switch (nd->kind) {
    case N_INT: return k == TY_INT || k == TY_FLOAT || k == TY_RUNE;
    case N_FLOAT: return k == TY_FLOAT;
    case N_CHAR: return k == TY_RUNE || k == TY_INT;
    case N_PAREN: case N_UNARY: return lit_ok(nd->a, t);
    default: return lit_ok(nd->a, t) && lit_ok(nd->b, t);
    }
}

/* Is n a literal under parentheses and '-' signs only? */
static int lit_chain(U32 n)
{
    for (;;) {
        Node *nd = &ND(n);
        if (nd->kind == N_INT || nd->kind == N_FLOAT || nd->kind == N_CHAR)
            return 1;
        if (nd->kind == N_PAREN || (nd->kind == N_UNARY && nd->op == T_MINUS))
            n = nd->a;
        else
            return 0;
    }
}

/* Does untyped literal expression n contain a CHAR literal? */
static int lit_has_char(U32 n)
{
    Node *nd = &ND(n);
    switch (nd->kind) {
    case N_INT: case N_FLOAT: return 0;
    case N_CHAR: return 1;
    case N_PAREN: case N_UNARY: return lit_has_char(nd->a);
    default: return lit_has_char(nd->a) || lit_has_char(nd->b);
    }
}

/* The FLOAT literal tok correctly rounded to float type t (spec
 * expr.untyped.float_value); 0 if it rounds to an infinity. */
static int parse_float_tok(U32 tok, U32 t, double *out)
{
    const Token *k = &ck.toks[tok];
    return flt_parse((const char *)ck.f->src + k->off, k->len, type_int_bits(t) == 32 ? 32 : 64, out);
}

static double round_float(U32 t, double d)
{
    if (type_int_bits(t) == 32)
        return (double)(float)d;
    return d;
}

static int is_scalar_value(U64 v)
{
    unsigned long x;
    if (!u64_fits_bits(v, 21))
        return 0;
    x = u64_to_ul(v);
    return x <= 0x10FFFFUL && !(x >= 0xD800UL && x <= 0xDFFFUL);
}

/* Folds a binary arithmetic operator on constants of type t. */
static U32 fold_arith(int op, U32 t, U32 x, U32 y, U32 ytype, U32 node)
{
    U32 b = type_base(t);
    if (!x || !y || VAL_IS_TYPE(x) || VAL_IS_TYPE(y))
        return 0;
    if (TKIND(b) == TY_FLOAT) {
        double a = VAL(x)->u.f, c = VAL(y)->u.f, r;
        switch (op) {
        case T_PLUS: r = a + c; break;
        case T_MINUS: r = a - c; break;
        case T_STAR: r = a * c; break;
        default:
            r = a / c;      /* IEEE: may give inf or NaN, never traps */
        }
        return val_float(t, round_float(t, r));
    }
    if (TKIND(b) == TY_INT) {
        U64 r;
        int rc = vint_binop(op, VAL(x)->u.i, VAL(y)->u.i, TYPE(b)->bits,
                            (TYPE(b)->flags & TFL_SIGNED) != 0, ytype ? type_is_signed(ytype) : 0, &r);
        if (rc == VOP_OVERFLOW)
            cerr_node(node, 441, "constant expression overflows '%s'", type_str(t));
        if (rc == VOP_DIVZERO)
            cerr_node(node, 441, "division by zero in a constant expression");
        if (rc == VOP_SHIFT)
            cerr_node(node, 441, "shift count out of range for '%s' in a constant expression", type_str(t));
        return val_int(t, r);
    }
    return 0;
}

static const char *lit_desc(U32 n, char *buf)
{
    Node *nd = &ND(n);
    char num[32];
    if (nd->kind == N_INT) {
        u64_to_dec(ck.f->ints[nd->a], num);
        sprintf(buf, "integer literal %s", num);
    } else if (nd->kind == N_CHAR) {
        sprintf(buf, "character literal (U+%04lX)", (unsigned long)nd->a);
    } else {
        strcpy(buf, "literal");
    }
    return buf;
}

/* Evaluates an untyped literal expression in type t; annotates.  top is
 * the outermost node of the chain of parentheses and '-' signs directly
 * around a literal that n belongs to, or 0 if n starts one: a literal's
 * fit errors are reported there (expr.untyped.fit). */
static U32 lit_eval2(U32 n, U32 t, U32 top);

static U32 lit_eval(U32 n, U32 t)
{
    return lit_eval2(n, t, 0);
}

static U32 lit_eval2(U32 n, U32 t, U32 top)
{
    Node *nd = &ND(n);
    U32 b = type_base(t), v = 0, at = top ? top : n;
    int k = TKIND(b), bits = TYPE(b)->bits, sgn = (TYPE(b)->flags & TFL_SIGNED) != 0;
    char buf[64];
    switch (nd->kind) {
    case N_INT: {
        U64 x = ck.f->ints[nd->a];
        if (k == TY_INT) {
            if (!vint_fits(x, 0, bits, sgn))
                cerr_node(at, 440, "%s does not fit in '%s'", lit_desc(n, buf), type_str(t));
            v = val_int(t, x);
        } else if (k == TY_FLOAT) {
            /* expr.untyped.int: the value must be exactly representable */
            double d = round_float(t, u64_to_double(x, 0));
            U64 back;
            if (!double_to_int(d, 64, 0, &back) || !u64_eq(back, x))
                cerr_node(at, 440, "%s is not exactly representable in '%s'", lit_desc(n, buf), type_str(t));
            v = val_float(t, d);
        } else {
            if (!is_scalar_value(x))
                cerr_node(at, 440, "%s is not a Unicode scalar value", lit_desc(n, buf));
            v = val_int(t, x);
        }
        break;
    }
    case N_CHAR: {
        U64 x = u64_from_ul((unsigned long)nd->a);
        if (k == TY_INT && !vint_fits(x, 0, bits, sgn))
            cerr_node(at, 440, "%s does not fit in '%s'", lit_desc(n, buf), type_str(t));
        v = val_int(t, x);
        break;
    }
    case N_FLOAT: {
        double d;
        if (!parse_float_tok(nd->tok, t, &d))
            cerr_node(at, 440, "the float literal rounds to infinity in '%s'", type_str(t));
        v = val_float(t, d);
        break;
    }
    case N_PAREN:
        v = lit_eval2(nd->a, t, at);
        break;
    case N_UNARY: {
        U32 inner = strip_paren(nd->a), leaf;
        int nneg;
        if (nd->op == T_TILDE) {
            /* an operation on its operand, in the type taken */
            U32 x;
            if (k != TY_INT)
                cerr_node(n, 446, "operator '~' is not defined on '%s'", type_str(t));
            x = lit_eval2(nd->a, t, 0);
            v = val_int(t, vint_not(VAL(x)->u.i, bits, sgn));
            break;
        }
        if (k == TY_RUNE)
            cerr_node(n, 446, "operator '-' is not defined on 'rune'");
        leaf = inner;
        nneg = 1;
        while (ND(leaf).kind == N_PAREN || (ND(leaf).kind == N_UNARY && ND(leaf).op == T_MINUS)) {
            if (ND(leaf).kind == N_UNARY)
                nneg++;
            leaf = ND(leaf).a;
        }
        if (k == TY_INT && ND(leaf).kind == N_INT) {
            /* a literal with '-' signs: its exact value must fit (the
             * magnitude of a negative value may be one more than the max) */
            U64 x = ck.f->ints[ND(leaf).a], r;
            if (!(nneg & 1) || u64_is_zero(x)) {
                if (!vint_fits(x, 0, bits, sgn))
                    cerr_node(at, 440, "value does not fit in '%s'", type_str(t));
                r = x;
            } else if (!sgn) {
                cerr_node(at, 440, "negative value does not fit in '%s'", type_str(t));
                r = U64_ZERO;
            } else {
                if (!u64_fits_bits(x, 63) && !u64_eq(x, I64_MIN))
                    cerr_node(at, 440, "value does not fit in '%s'", type_str(t));
                r = i64_neg(x);
                if (!i64_fits_bits(r, (unsigned)bits))
                    cerr_node(at, 440, "value does not fit in '%s'", type_str(t));
            }
            {
                U32 m = nd->a;
                for (;;) {
                    ann_set(m, t, 0);
                    if (m == leaf)
                        break;
                    m = ND(m).a;
                }
            }
            v = val_int(t, r);
        } else {
            /* '-' is part of the literal only directly around one (a sign,
             * expr.untyped.fit); otherwise it is an operation in type t */
            int chain = lit_chain(inner);
            U32 x = lit_eval2(nd->a, t, chain ? at : 0);
            if (k == TY_FLOAT) {
                v = val_float(t, -VAL(x)->u.f);
            } else {
                U64 r;
                if (!chain && !sgn)
                    cerr_node(n, 446, "unary '-' is not defined on '%s'", type_str(t));
                if (vint_neg(VAL(x)->u.i, bits, sgn, &r) != VOP_OK) {
                    if (!chain)
                        cerr_node(n, 441, "constant expression overflows '%s'", type_str(t));
                    cerr_node(at, 440, "negative value does not fit in '%s'", type_str(t));
                }
                v = val_int(t, r);
            }
        }
        break;
    }
    default: {
        U32 x, y;
        int op = nd->op;
        if (k == TY_RUNE)
            cerr_node(n, 446, "operator '%s' is not defined on 'rune'", op_name(op));
        if (k == TY_FLOAT && op != T_PLUS && op != T_MINUS && op != T_STAR && op != T_SLASH)
            cerr_node(n, 446, "operator '%s' is not defined on '%s'", op_name(op), type_str(t));
        x = lit_eval(nd->a, t);
        y = lit_eval(nd->b, t);
        v = fold_arith(op, t, x, y, t, n);
        if (!v)
            cerr_node(n, 441, "division by zero in a constant expression");
    }
    }
    ann_set(n, t, v);
    return v;
}

static U32 lit_expr(U32 n, U32 want)
{
    U32 target = want, t;
    int cls = lit_class(n);
    if (target && TKIND(target) == TY_OPT)
        target = TYPE(target)->a;
    if (cls == LC_FLOAT && lit_has_char(n))   /* expr.untyped.mixed */
        cerr_node(n, 445, "an untyped expression mixes float and character literals");
    if (target && lit_ok(n, target))
        t = target;
    else
        t = cls == LC_FLOAT ? TID_F64 : cls == LC_INT ? TID_I64 : TID_RUNE;
    lit_eval(n, t);
    return t;
}

/* ---- conversions ---- */

void coerce(U32 n, U32 from, U32 want, const char *ctx)
{
    if (from == want || !want)
        return;
    if (TKIND(want) == TY_OPT && TYPE(want)->a == from) {
        ANN_CONV(n) = CONV_WRAP;
        return;
    }
    cerr_node(n, 450, "cannot use a value of type '%s' as '%s'%s%s", type_str(from), type_str(want),
              ctx && ctx[0] ? " in " : "", ctx ? ctx : "");
}

U32 expr_value(U32 n, U32 want)
{
    U32 t = expr(n, want);
    if (t == TID_VOID)
        cerr_node(n, 463, "this call does not produce a value");
    if (TKIND(t) == TY_TUPLE)
        cerr_node(n, 462, "a call with %lu results cannot be used as a single value",
                  (unsigned long)LIST_LEN(TYPE(t)->a));
    return t;
}

U32 expr_to(U32 n, U32 want, const char *ctx)
{
    U32 t = expr_value(n, want);
    coerce(n, t, want, ctx);
    return want ? want : t;
}

/* Value of n after its implicit conversion to `type`. */
static U32 val_after(U32 n, U32 type)
{
    U32 v = ANN_VAL(n);
    if (v && ANN_CONV(n) == CONV_WRAP)
        return wrap_val(v, type);
    return v;
}

/* ---- names ---- */

U32 try_module(U32 n)
{
    n = strip_paren(n);
    if (ND(n).kind == N_IDENT) {
        U32 s = lookup_ident(n, TOKNAME(ND(n).tok));
        if (s && prog.syms[s].kind == SK_IMPORT) {
            if (prog.syms[s].state == SS_ERROR)
                silent_abort();
            ANN_REF(n) = s;
            return prog.syms[s].val + 1;
        }
        return 0;
    }
    if (ND(n).kind == N_SELECT) {
        U32 m = try_module(ND(n).a), s;
        if (!m)
            return 0;
        s = mod_lookup(m - 1, TOKNAME(ND(n).b));
        if (s && prog.syms[s].kind == SK_IMPORT &&
            ((prog.syms[s].flags & SF_PUB) || m - 1 == ck.module)) {
            if (prog.syms[s].state == SS_ERROR)
                silent_abort();
            ANN_REF(n) = s;
            ANN_KIND(n) = RK_MODULE;
            return prog.syms[s].val + 1;
        }
    }
    return 0;
}

/* The symbol a module-member selection m.x names, or 0. */
U32 resolve_select_sym(U32 n)
{
    U32 m, s;
    n = strip_paren(n);
    if (ND(n).kind != N_SELECT)
        return 0;
    m = try_module(ND(n).a);
    if (!m)
        return 0;
    s = mod_lookup(m - 1, TOKNAME(ND(n).b));
    if (!s)
        cerr_tok(ND(n).b, 312, "module '%s' has no declaration named '%s'", module_display(m - 1), nm(TOKNAME(ND(n).b)));
    if (!(prog.syms[s].flags & SF_PUB) && m - 1 != ck.module)
        cerr_tok(ND(n).b, 313, "'%s' is internal to module '%s' (it is not declared 'pub')",
                 nm(TOKNAME(ND(n).b)), module_display(m - 1));
    ANN_KIND(n) = RK_MODULE;
    ANN_REF(n) = s;
    return s;
}

static const char *sym_what(Sym *sy)
{
    switch (sy->kind) {
    case SK_PARAM: return "parameter";
    case SK_BIND: return "binding";
    case SK_RESULT: return "result";
    case SK_CONST: return "constant";
    default: return "variable";
    }
}

/* Type and value of a reference to symbol s at node n. */
static U32 sym_ref(U32 n, U32 s)
{
    Sym *sy = &prog.syms[s];
    ANN_REF(n) = s;
    switch (sy->kind) {
    case SK_VAR: case SK_PARAM: case SK_BIND: case SK_RESULT:
        if (!ck.fn || sy->func != ck.fn->func)
            cerr_node(n, 323, "'%s' is a %s of an enclosing function; function literals cannot capture runtime values",
                      nm(sy->name), sym_what(sy));
        if (ck.const_ctx)
            cerr_node(ck.const_ctx > 1 ? (U32)ck.const_ctx : n, 486, "'%s' is a %s, not a compile-time constant", nm(sy->name), sym_what(sy));
        if (sy->kind == SK_RESULT && ck.in_old)
            cerr_node(n, 606, "'old' cannot refer to the result '%s'", nm(sy->name));
        if (ck.req_track && sy->kind == SK_PARAM)
            req_note_param(s);
        sy->flags |= SF_READ;
        ann_set(n, sy->type, 0);
        return sy->type;
    case SK_CONST:
        need_sym(s, n);
        sy = &prog.syms[s];
        if (sy->flags & (SF_GENERIC | SF_TYPEFN))
            cerr_node(n, 807, "%s '%s' cannot be used as a value (generic functions are not values)",
                      (sy->flags & SF_TYPEFN) ? "type function" : "generic function", nm(sy->name));
        ann_set(n, sy->type, sy->val);
        return sy->type;
    case SK_IMPORT:
        cerr_node(n, 311, "module '%s' can only be used to select a declaration ('%s.name')", nm(sy->name), nm(sy->name));
        return 0;
    case SK_BUILTIN:
        cerr_node(n, 465, "builtin '%s' can only be called", nm(sy->name));
        return 0;
    default:
        cerr_node(n, 301, "'%s' cannot be used here", nm(sy->name));
        return 0;
    }
}

static U32 check_ident(U32 n)
{
    U32 name = TOKNAME(ND(n).tok), s;
    if (name == ck.names_blank)
        cerr_node(n, 324, "'_' cannot be used as a value");
    s = lookup_ident(n, name);
    if (!s)
        cerr_node(n, 301, "undefined name '%s'", nm(name));
    if (prog.syms[s].state == SS_ERROR)
        silent_abort();
    return sym_ref(n, s);
}

/* ---- implicit selectors ---- */

static U32 implicit_sel(U32 n, U32 want)
{
    U32 tw = want, name = TOKNAME(ND(n).a), f, b;
    if (tw && TKIND(tw) == TY_OPT)
        tw = TYPE(tw)->a;
    b = tw ? type_base(tw) : 0;
    if (!b || (TKIND(b) != TY_ENUM && TKIND(b) != TY_UNION))
        cerr_node(n, 451, "'.%s' needs an enum or union type from the context", nm(name));
    require_complete(b, n);
    f = find_field(b, name);
    if (f == U32_MAX)
        cerr_tok(ND(n).a, 453, "'%s' has no %s named '%s'", type_str(tw), TKIND(b) == TY_ENUM ? "member" : "variant", nm(name));
    if (TKIND(b) == TY_ENUM) {
        ANN_KIND(n) = RK_MEMBER;
        ANN_REF(n) = f - TYPE(b)->a;
        ann_set(n, tw, val_int(tw, tt.fields[f].val));
    } else {
        if (tt.fields[f].type)
            cerr_tok(ND(n).a, 455, "variant '%s' of '%s' has a payload: write '.%s(value)'", nm(name), type_str(tw), nm(name));
        ANN_KIND(n) = RK_VARIANT;
        ANN_REF(n) = f - TYPE(b)->a;
        ann_set(n, tw, val_simple(VK_UNION, tw, f - TYPE(b)->a, 0));
    }
    return tw;
}

/* ---- places (spec 7.11) ---- */

/* Leftmost identifier of a selection/index/deref chain. */
static U32 root_ident(U32 n)
{
    for (;;) {
        n = strip_paren(n);
        switch (ND(n).kind) {
        case N_SELECT: case N_INDEX: case N_DEREF: case N_SLICE:
            n = ND(n).a;
            break;
        case N_IDENT:
            return n;
        default:
            return 0;
        }
    }
}

/* Place analysis of an already-checked expression. */
static int place_of(U32 n, Place *pl)
{
    n = strip_paren(n);
    switch (ND(n).kind) {
    case N_IDENT: {
        U32 s = ANN_REF(n);
        if (!s || prog.syms[s].kind != SK_VAR)
            return 0;
        pl->root = s;
        pl->local_rooted = 1;
        return 1;
    }
    case N_DEREF:
        pl->root = 0;
        pl->local_rooted = 0;
        return 1;
    case N_SELECT:
        if (ANN_KIND(n) == RK_FIELD)
            return place_of(ND(n).a, pl);
        if (ANN_KIND(n) == RK_FIELD_DEREF) {
            pl->root = 0;
            pl->local_rooted = 0;
            return 1;
        }
        return 0;
    case N_INDEX:
        if (ANN_KIND(n) == RK_INDEX_ARRAY)
            return place_of(ND(n).a, pl);
        if (ANN_KIND(n) == RK_INDEX_SLICE || ANN_KIND(n) == RK_INDEX_PTR_ARRAY) {
            pl->root = 0;
            pl->local_rooted = 0;
            return 1;
        }
        return 0;
    default:
        return 0;
    }
}

static void not_place(U32 n, const char *what)
{
    U32 s = strip_paren(n), r;
    int code = what[0] == 't' ? 478 : 477;  /* & (expr.addr.forbidden) / assignment */
    if (ND(s).kind == N_INDEX && ANN_KIND(s) == RK_INDEX_STRING)
        cerr_node(n, code, "cannot %s a byte of a string (strings are immutable)", what);
    if (ND(s).kind == N_SELECT && (ANN_KIND(s) == RK_PAYLOAD || ANN_KIND(s) == RK_PAYLOAD_DEREF))
        cerr_node(n, code, "cannot %s a union payload (copy it out, change the copy and assign the whole union)", what);
    if (ND(s).kind == N_LITERAL)
        cerr_node(n, code, "cannot %s a composite literal", what);
    r = root_ident(n);
    if (r && ANN_REF(r)) {
        Sym *sy = &prog.syms[ANN_REF(r)];
        if (sy->kind == SK_PARAM)
            cerr_node(n, code, "cannot %s parameter '%s' or a part of it (parameters are immutable; copy it into a local variable)",
                      what, nm(sy->name));
        if (sy->kind == SK_BIND)
            cerr_node(n, code, "cannot %s binding '%s' or a part of it (bindings are immutable)", what, nm(sy->name));
        if (sy->kind == SK_CONST)
            cerr_node(n, code, "cannot %s constant '%s' or a part of it", what, nm(sy->name));
    }
    cerr_node(n, code, "cannot %s this expression (it is not a place)", what);
}

U32 check_place(U32 n, Place *pl, int reading, const char *what)
{
    U32 s = strip_paren(n), t, r;
    pl->root = 0;
    pl->local_rooted = 0;
    if (ND(s).kind == N_IDENT) {
        U32 name = TOKNAME(ND(s).tok), sym;
        Sym *sy;
        if (name == ck.names_blank)
            cerr_node(n, what[0] == 't' ? 478 : 477, "cannot %s '_'", what);
        sym = lookup_ident(s, name);
        if (!sym)
            cerr_node(n, 301, "undefined name '%s'", nm(name));
        sy = &prog.syms[sym];
        if (sy->kind != SK_VAR) {
            if (sy->kind == SK_CONST)
                need_sym(sym, s);
            ANN_REF(s) = sym;
            not_place(n, what);
        }
        if (!ck.fn || sy->func != ck.fn->func)
            cerr_node(n, 323, "'%s' is a variable of an enclosing function; function literals cannot capture runtime values",
                      nm(name));
        if (reading)
            sy->flags |= SF_READ;
        ANN_REF(s) = sym;
        ann_set(s, sy->type, 0);
        if (s != n)
            ann_set(n, sy->type, 0);
        pl->root = sym;
        pl->local_rooted = 1;
        return sy->type;
    }
    t = expr_value(n, 0);
    if (!place_of(n, pl))
        not_place(n, what);
    r = root_ident(n);
    (void)r;
    return t;
}

static U32 place_root_name(U32 n)
{
    U32 r = root_ident(n);
    return r ? TOKNAME(ND(r).tok) : 0;
}

/* ---- operators ---- */

static U32 fold_compare(int op, U32 t, U32 x, U32 y)
{
    U32 b = type_base(t);
    int c = 0, known = 1;
    if (!x || !y)
        return 0;
    if (VAL_IS_TYPE(x) || VAL_IS_TYPE(y)) {
        if (!VAL_IS_TYPE(x) || !VAL_IS_TYPE(y))
            return 0;
        c = x == y ? 0 : 1;
    } else {
        Val *a = VAL(x), *v = VAL(y);
        if (a->kind != v->kind)
            return 0;
        switch (a->kind) {
        case VK_INT: case VK_BOOL:
            c = vint_cmp(a->u.i, v->u.i, TKIND(b) == TY_INT && (TYPE(b)->flags & TFL_SIGNED));
            break;
        case VK_FLOAT: {
            double p = a->u.f, q = v->u.f;
            switch (op) {
            case T_EQ: return val_bool(p == q);
            case T_NE: return val_bool(p != q);
            case T_LT: return val_bool(p < q);
            case T_LE: return val_bool(p <= q);
            case T_GT: return val_bool(p > q);
            default: return val_bool(p >= q);
            }
        }
        case VK_STRING: {
            Str p = vt.strs[a->u.r.a], q = vt.strs[v->u.r.a];
            c = !(p.len == q.len && memcmp(p.p, q.p, p.len) == 0);
            break;
        }
        case VK_ERROR: case VK_FN:
            c = a->u.r.a != v->u.r.a;
            break;
        case VK_NULL:
            c = 0;
            break;
        default:
            known = 0;
        }
    }
    if (!known)
        return 0;
    switch (op) {
    case T_EQ: return val_bool(c == 0);
    case T_NE: return val_bool(c != 0);
    case T_LT: return val_bool(c < 0);
    case T_LE: return val_bool(c <= 0);
    case T_GT: return val_bool(c > 0);
    default: return val_bool(c >= 0);
    }
}

static int is_none_lit(U32 n)
{
    return ND(strip_paren(n)).kind == N_NONE;
}

/* mem.unsafe.rawptr: operations on a rawptr other than storing, copying
 * and ==/!= are errors in safe code (E0703). */
static int is_rawptr(U32 t)
{
    return t && TKIND(type_base(t)) == TY_RAWPTR;
}

static void rawptr_op(U32 n, int op, U32 ta, U32 tb)
{
    if ((is_rawptr(ta) || is_rawptr(tb)) && !in_unsafe())
        cerr_node(n, 703, "operator '%s' is not defined on 'rawptr' (use std/raw in unsafe code)", op_name(op));
}

static U32 check_binary(U32 n, U32 want)
{
    Node *nd = &ND(n);
    int op = nd->op;
    U32 a = nd->a, b = nd->b, ta, tb, v = 0, base;
    if (op == T_ANDAND || op == T_OROR) {
        ta = expr_value(a, TID_BOOL);
        if (TKIND(type_base(ta)) != TY_BOOL)
            cerr_node(n, 446, "operator '%s' needs 'bool' operands, not '%s'", op_name(op), type_str(ta));
        tb = expr_value(b, ta);
        if (tb != ta)
            cerr_node(n, 445, "mismatched types '%s' and '%s' for '%s'", type_str(ta), type_str(tb), op_name(op));
        if (ANN_VAL(a) && ANN_VAL(b))
            v = val_bool(op == T_ANDAND ? !u64_is_zero(VAL(ANN_VAL(a))->u.i) && !u64_is_zero(VAL(ANN_VAL(b))->u.i)
                                        : !u64_is_zero(VAL(ANN_VAL(a))->u.i) || !u64_is_zero(VAL(ANN_VAL(b))->u.i));
        ann_set(n, ta, v);
        return ta;
    }
    if (is_cmp_op(op)) {
        if (needs_context(a) && !needs_context(b)) {
            tb = expr_value(b, 0);
            ta = expr_value(a, tb);
        } else {
            ta = expr_value(a, 0);
            tb = expr_value(b, ta);
        }
        if (op != T_EQ && op != T_NE)
            rawptr_op(n, op, ta, tb);
        if (ta != tb)
            cerr_node(n, 445, "mismatched types '%s' and '%s' for '%s'", type_str(ta), type_str(tb), op_name(op));
        if (TKIND(ta) == TY_OPT) {
            if (op != T_EQ && op != T_NE)
                cerr_node(n, 446, "operator '%s' is not defined on optionals", op_name(op));
            if (!is_none_lit(a) && !is_none_lit(b))
                cerr_node(n, 446, "optionals can only be compared with 'none' (unwrap them with 'if v := x' first)");
        } else if (op == T_EQ || op == T_NE) {
            if (!types_comparable(ta))
                cerr_node(n, 446, "operator '%s' is not defined on '%s'", op_name(op), type_str(ta));
        } else {
            base = TKIND(type_base(ta));
            if (base != TY_INT && base != TY_FLOAT && base != TY_RUNE)
                cerr_node(n, 446, "operator '%s' is not defined on '%s'", op_name(op), type_str(ta));
        }
        v = fold_compare(op, ta, ANN_VAL(a), ANN_VAL(b));
        ann_set(n, TID_BOOL, v);
        return TID_BOOL;
    }
    if (op == T_SHL || op == T_SHR) {
        U32 lw = want && type_is_integer(want) ? want : 0;
        ta = expr_value(a, lw);
        tb = expr_value(b, 0);
        rawptr_op(n, op, ta, tb);
        if (!type_is_integer(ta))
            cerr_node(n, 446, "operator '%s' needs an integer left operand, not '%s'", op_name(op), type_str(ta));
        if (!type_is_integer(tb))
            cerr_node(n, 446, "shift count must be an integer, not '%s'", type_str(tb));
        v = fold_arith(op, ta, ANN_VAL(a), ANN_VAL(b), tb, n);
        ann_set(n, ta, v);
        return ta;
    }
    /* arithmetic and bitwise */
    if (needs_context(a) && !needs_context(b)) {
        tb = expr_value(b, 0);
        ta = expr_value(a, tb);
    } else {
        ta = expr_value(a, 0);
        tb = expr_value(b, ta);
    }
    rawptr_op(n, op, ta, tb);
    if (ta != tb)
        cerr_node(n, 445, "mismatched types '%s' and '%s' for '%s'", type_str(ta), type_str(tb), op_name(op));
    base = TKIND(type_base(ta));
    switch (op) {
    case T_PLUS: case T_MINUS: case T_STAR: case T_SLASH:
        if (base != TY_INT && base != TY_FLOAT)
            cerr_node(n, 446, "operator '%s' is not defined on '%s'", op_name(op), type_str(ta));
        break;
    default:
        if (base != TY_INT)
            cerr_node(n, 446, "operator '%s' is not defined on '%s'%s", op_name(op), type_str(ta),
                      op == T_PERCENT && base == TY_FLOAT ? " (use math.fmod)" : "");
    }
    v = fold_arith(op, ta, ANN_VAL(a), ANN_VAL(b), tb, n);
    ann_set(n, ta, v);
    return ta;
}

static U32 check_unary(U32 n, U32 want)
{
    Node *nd = &ND(n);
    U32 a = nd->a, t, v = 0, x;
    int k;
    switch (nd->op) {
    case T_MINUS:
        t = expr_value(a, want);
        k = TKIND(type_base(t));
        if (!(k == TY_FLOAT || (k == TY_INT && type_is_signed(t))))
            cerr_node(n, is_rawptr(t) && !in_unsafe() ? 703 : 446, "unary '-' needs a signed integer or float operand, not '%s'", type_str(t));
        x = ANN_VAL(a);
        if (x && !VAL_IS_TYPE(x)) {
            if (k == TY_FLOAT) {
                v = val_float(t, -VAL(x)->u.f);
            } else {
                U64 r;
                if (vint_neg(VAL(x)->u.i, type_int_bits(t), 1, &r) != VOP_OK)
                    cerr_node(n, 441, "constant expression overflows '%s'", type_str(t));
                v = val_int(t, r);
            }
        }
        break;
    case T_BANG:
        t = expr_value(a, TID_BOOL);
        if (TKIND(type_base(t)) != TY_BOOL)
            cerr_node(n, is_rawptr(t) && !in_unsafe() ? 703 : 446, "operator '!' needs a 'bool' operand, not '%s'", type_str(t));
        x = ANN_VAL(a);
        if (x)
            v = val_bool(u64_is_zero(VAL(x)->u.i));
        break;
    case T_TILDE:
        t = expr_value(a, want && type_is_integer(want) ? want : 0);
        if (!type_is_integer(t))
            cerr_node(n, is_rawptr(t) && !in_unsafe() ? 703 : 446, "operator '~' needs an integer operand, not '%s'", type_str(t));
        x = ANN_VAL(a);
        if (x)
            v = val_int(t, vint_not(VAL(x)->u.i, type_int_bits(t), type_is_signed(t)));
        break;
    default: {
        /* & */
        Place pl;
        U32 s = strip_paren(a);
        if (ND(s).kind == N_LITERAL)
            cerr_node(a, 478, "cannot take the address of a composite literal (allocate it, or store it in a variable first)");
        t = check_place(a, &pl, 1, "take the address of");
        if (pl.root && pl.local_rooted)
            prog.syms[pl.root].flags |= SF_BOXED;
        t = type_ptr(t);
        break;
    }
    }
    ann_set(n, t, v);
    return t;
}

/* ---- selection, indexing, slicing ---- */

static U32 check_select(U32 n)
{
    Node *nd = &ND(n);
    U32 a = nd->a, name = TOKNAME(nd->b), ta, b, f, s;
    int deref = 0;
    if ((s = resolve_select_sym(n)) != 0) {
        U32 t = sym_ref(n, s);
        ANN_KIND(n) = RK_MODULE;
        ANN_REF(n) = s;
        return t;
    }
    ta = expr_value(a, 0);
    if (ta == TID_TYPE) {
        U32 tv;
        if (!VAL_IS_TYPE(ANN_VAL(a)))
            cerr_node(a, 486, "type is not known at compile time");
        tv = VAL_TYPE_OF(ANN_VAL(a));
        b = type_base(tv);
        if (TKIND(b) != TY_ENUM && TKIND(b) != TY_UNION)
            cerr_tok(nd->b, 453, "type '%s' has no member '%s'", type_str(tv), nm(name));
        require_complete(b, n);
        f = find_field(b, name);
        if (f == U32_MAX)
            cerr_tok(nd->b, 453, "'%s' has no %s named '%s'", type_str(tv), TKIND(b) == TY_ENUM ? "member" : "variant", nm(name));
        ANN_REF(n) = f - TYPE(b)->a;
        if (TKIND(b) == TY_ENUM) {
            ANN_KIND(n) = RK_MEMBER;
            ann_set(n, tv, val_int(tv, tt.fields[f].val));
        } else {
            if (tt.fields[f].type)
                cerr_tok(nd->b, 455, "variant '%s' of '%s' has a payload: write '%s.%s(value)'",
                         nm(name), type_str(tv), type_str(tv), nm(name));
            ANN_KIND(n) = RK_VARIANT;
            ann_set(n, tv, val_simple(VK_UNION, tv, f - TYPE(b)->a, 0));
        }
        return tv;
    }
    b = type_base(ta);
    if (TKIND(b) == TY_PTR) {
        b = type_base(TYPE(b)->a);
        deref = 1;
    }
    if (TKIND(b) == TY_STRUCT) {
        U32 ft, v = 0;
        require_complete(b, n);
        f = find_field(b, name);
        if (f == U32_MAX)
            cerr_tok(nd->b, 453, "'%s' has no field named '%s'", type_str(deref ? TYPE(type_base(ta))->a : ta), nm(name));
        if (!tt.fields[f].pub && TYPE(b)->module != ck.module)
            cerr_tok(nd->b, 314, "field '%s' of '%s' is internal to module '%s'", nm(name), type_str(b),
                     module_display(TYPE(b)->module));
        ft = tt.fields[f].type;
        ANN_KIND(n) = (U8)(deref ? RK_FIELD_DEREF : RK_FIELD);
        ANN_REF(n) = f - TYPE(b)->a;
        if (!deref && ANN_VAL(a) && !VAL_IS_TYPE(ANN_VAL(a))) {
            Val *av = VAL(ANN_VAL(a));
            if (av->kind == VK_AGG)
                v = vt.list[av->u.r.a + (f - TYPE(b)->a)];
            else if (av->kind == VK_ZERO)
                v = val_simple(VK_ZERO, ft, 0, 0);
        }
        ann_set(n, ft, v);
        return ft;
    }
    if (TKIND(b) == TY_UNION) {
        U32 pt, ot;
        require_complete(b, n);
        f = find_field(b, name);
        if (f == U32_MAX)
            cerr_tok(nd->b, 453, "'%s' has no variant named '%s'", type_str(b), nm(name));
        pt = tt.fields[f].type;
        if (!pt)
            cerr_tok(nd->b, 455, "variant '%s' of '%s' has no payload (test for it with a switch)", nm(name), type_str(b));
        if (TKIND(pt) == TY_OPT)
            cerr_tok(nd->b, 455, "variant '%s' of '%s' has an optional payload; inspect it with a switch", nm(name), type_str(b));
        ot = type_opt(pt);
        ANN_KIND(n) = (U8)(deref ? RK_PAYLOAD_DEREF : RK_PAYLOAD);
        ANN_REF(n) = f - TYPE(b)->a;
        ann_set(n, ot, 0);
        return ot;
    }
    if (TKIND(b) == TY_PTR)
        cerr_tok(nd->b, 454, "cannot select '%s' through two levels of pointers (dereference with '.*' first)", nm(name));
    cerr_tok(nd->b, 453, "a value of type '%s' has no field '%s'", type_str(ta), nm(name));
    return 0;
}

/* type.array.index_ct / ct.known.fold: a comptime-known index into an
 * array (or *[N]T, or a comptime-known string) is checked at compile time;
 * E0442 at the first token of the indexing expression n (spec 17.3). */
static void const_index_check(U32 n, U32 idx, U32 ti, U64 len, int have_len, U32 t)
{
    U32 v = ANN_VAL(idx);
    U64 x;
    char num[32], lnum[32];
    if (!v || VAL_IS_TYPE(v) || !have_len)
        return;
    x = VAL(v)->u.i;
    u64_to_dec(len, lnum);
    if (type_is_signed(ti) && i64_is_neg(x)) {
        i64_to_dec(x, num);
        cerr_node(n, 442, "index %s out of range for length %s ('%s')", num, lnum, type_str(t));
    }
    if (u64_cmp(x, len) >= 0) {
        u64_to_dec(x, num);
        cerr_node(n, 442, "index %s out of range for length %s ('%s')", num, lnum, type_str(t));
    }
}

static U32 check_index(U32 n)
{
    Node *nd = &ND(n);
    U32 ta = expr_value(nd->a, 0), b = type_base(ta), ti, et, v = 0, av = ANN_VAL(nd->a);
    U64 len = U64_ZERO;
    int have_len = 0, kind;
    switch (TKIND(b)) {
    case TY_ARRAY:
        et = TYPE(b)->a;
        len = TYPE(b)->len;
        have_len = 1;
        kind = RK_INDEX_ARRAY;
        break;
    case TY_SLICE:
        et = TYPE(b)->a;
        kind = RK_INDEX_SLICE;
        break;
    case TY_STRING:
        et = TID_U8;
        kind = RK_INDEX_STRING;
        if (av && !VAL_IS_TYPE(av) && VAL(av)->kind == VK_STRING) {
            len = u64_from_ul(vt.strs[VAL(av)->u.r.a].len);
            have_len = 1;
        }
        break;
    case TY_PTR:
        if (TKIND(type_base(TYPE(b)->a)) == TY_ARRAY) {
            U32 at = type_base(TYPE(b)->a);
            et = TYPE(at)->a;
            len = TYPE(at)->len;
            have_len = 1;
            kind = RK_INDEX_PTR_ARRAY;
            break;
        }
        /* fall through */
    default:
        cerr_node(nd->a, is_rawptr(ta) && !in_unsafe() ? 703 : 456, "cannot index a value of type '%s'", type_str(ta));
        return 0;
    }
    ti = expr_value(nd->b, 0);
    if (!type_is_integer(ti))
        cerr_node(nd->b, 457, "index must be an integer, not '%s'", type_str(ti));
    const_index_check(n, nd->b, ti, len, have_len, ta);
    ANN_KIND(n) = (U8)kind;
    if (av && !VAL_IS_TYPE(av) && ANN_VAL(nd->b)) {
        U32 i = (U32)u64_to_ul(VAL(ANN_VAL(nd->b))->u.i);
        if (VAL(av)->kind == VK_AGG && kind == RK_INDEX_ARRAY)
            v = vt.list[VAL(av)->u.r.a + i];
        else if (VAL(av)->kind == VK_STRING)
            v = val_int(TID_U8, u64_from_ul((unsigned char)vt.strs[VAL(av)->u.r.a].p[i]));
        else if (VAL(av)->kind == VK_ZERO && kind == RK_INDEX_ARRAY)
            v = val_simple(VK_ZERO, et, 0, 0);
    }
    ann_set(n, et, v);
    return et;
}

static U32 check_slice(U32 n)
{
    Node *nd = &ND(n);
    U32 ta, b, rt, tl = 0, th = 0;
    U64 len = U64_ZERO;
    int have_len = 0, kind;
    ta = expr_value(nd->a, 0);
    b = type_base(ta);
    switch (TKIND(b)) {
    case TY_SLICE:
        rt = b;
        kind = RK_INDEX_SLICE;
        break;
    case TY_STRING:
        rt = TID_STRING;
        kind = RK_INDEX_STRING;
        break;
    case TY_ARRAY: {
        Place pl;
        if (!place_of(nd->a, &pl))
            cerr_node(nd->a, 458, "cannot slice an array that is not a place (store it in a variable first)");
        if (pl.root && pl.local_rooted)
            prog.syms[pl.root].flags |= SF_BOXED;
        rt = type_slice(TYPE(b)->a);
        len = TYPE(b)->len;
        have_len = 1;
        kind = RK_INDEX_ARRAY;
        break;
    }
    case TY_PTR:
        if (TKIND(type_base(TYPE(b)->a)) == TY_ARRAY) {
            U32 at = type_base(TYPE(b)->a);
            rt = type_slice(TYPE(at)->a);
            len = TYPE(at)->len;
            have_len = 1;
            kind = RK_INDEX_PTR_ARRAY;
            break;
        }
        /* fall through */
    default:
        cerr_node(nd->a, 456, "cannot slice a value of type '%s'", type_str(ta));
        return 0;
    }
    if (nd->b) {
        tl = expr_value(nd->b, 0);
        if (!type_is_integer(tl))
            cerr_node(nd->b, 457, "slice bound must be an integer, not '%s'", type_str(tl));
    }
    if (nd->c) {
        th = expr_value(nd->c, 0);
        if (!type_is_integer(th))
            cerr_node(nd->c, 457, "slice bound must be an integer, not '%s'", type_str(th));
    }
    /* slicing is never comptime-known (ct.known.def): constant bounds are
     * checked at run time (expr.slice.trap) */
    (void)have_len;
    (void)len;
    ANN_KIND(n) = (U8)kind;
    ann_set(n, rt, 0);
    return rt;
}

static U32 check_deref(U32 n)
{
    U32 t = expr_value(ND(n).a, 0), b = type_base(t);
    if (TKIND(b) == TY_RAWPTR)
        cerr_node(n, in_unsafe() ? 446 : 703, "cannot dereference a 'rawptr' (use raw.load in unsafe code)");
    if (TKIND(b) != TY_PTR)
        cerr_node(n, 446, "cannot dereference a value of type '%s'", type_str(t));
    ann_set(n, TYPE(b)->a, 0);
    return TYPE(b)->a;
}

/* ---- composite literals (spec 7.7) ---- */

static U32 literal_type(U32 tn, U32 count)
{
    U32 s = strip_paren(tn);
    if (ND(s).kind == N_ARRAY_TYPE) {
        U32 ln = strip_paren(ND(s).a);
        if (ND(ln).kind == N_IDENT && TOKNAME(ND(ln).tok) == ck.names_blank) {
            U32 elem = eval_type(ND(s).b), t = type_array(elem, u64_from_ul(count));
            if (type_contains_type(elem))
                cerr_node(ND(s).b, 485, "'type' cannot be used as an array element type");
            ann_set(s, TID_TYPE, VAL_OF_TYPE(t));
            ann_set(tn, TID_TYPE, VAL_OF_TYPE(t));
            return t;
        }
    }
    return eval_type(tn);
}

static U32 check_literal(U32 n, U32 want)
{
    Node *nd = &ND(n);
    U32 elems = nd->b, cnt = LLEN(elems), t, b, i, v = 0, mark = ck.nscratch;
    int all_const = 1;
    if (nd->a) {
        t = literal_type(nd->a, cnt);
    } else {
        if (!want)
            cerr_node(n, 451, "a composite literal without a type needs an expected type (write 'T.{...}')");
        t = want;
        if (TKIND(t) == TY_OPT && cnt > 0)
            t = TYPE(t)->a;
    }
    if (cnt == 0) {
        if (!zeroable(t, n))
            cerr_node(n, 473, "'%s' has no zero value, so '%s.{}' is not allowed", type_str(t), type_str(t));
        ann_set(n, t, val_simple(VK_ZERO, t, 0, 0));
        return t;
    }
    b = type_base(t);
    switch (TKIND(b)) {
    case TY_STRUCT: {
        U32 first = TYPE(b)->a, nf;
        require_complete(b, n);
        first = TYPE(b)->a;
        nf = TYPE(b)->b;
        for (i = 0; i < nf; i++)
            push_scratch(0);
        for (i = 0; i < cnt; i++) {
            U32 e = LAT(elems, i), f, ft;
            if (ND(e).kind != N_FIELD_INIT)
                cerr_node(e, 469, "struct literal elements must be written 'field = value'");
            f = find_field(b, TOKNAME(ND(e).a));
            if (f == U32_MAX)
                cerr_tok(ND(e).a, 453, "'%s' has no field named '%s'", type_str(t), nm(TOKNAME(ND(e).a)));
            if (ck.scratch[mark + (f - first)])
                cerr_tok(ND(e).a, 470, "field '%s' is given twice", nm(TOKNAME(ND(e).a)));
            ft = tt.fields[f].type;
            expr_to(ND(e).b, ft, "struct literal field");
            ck.scratch[mark + (f - first)] = ND(e).b;
            ann_set(e, ft, 0);
        }
        if (TYPE(b)->module != ck.module) {
            for (i = 0; i < nf; i++)
                if (!tt.fields[first + i].pub)
                    cerr_node(n, 315, "cannot build a literal of '%s' outside module '%s' because field '%s' is internal (only '%s.{}' is allowed)",
                              type_str(t), module_display(TYPE(b)->module), nm(tt.fields[first + i].name), type_str(t));
        }
        for (i = 0; i < nf; i++) {
            U32 e = ck.scratch[mark + i], ft = tt.fields[first + i].type;
            if (!e) {
                if (!zeroable(ft, n))
                    cerr_node(n, 472, "field '%s' of '%s' must be given a value (its type '%s' has no zero value)",
                              nm(tt.fields[first + i].name), type_str(t), type_str(ft));
                ck.scratch[mark + i] = val_simple(VK_ZERO, ft, 0, 0);
            } else {
                U32 ev = val_after(e, ft);
                if (!ev)
                    all_const = 0;
                ck.scratch[mark + i] = ev;
            }
        }
        if (all_const)
            v = val_simple(VK_AGG, t, val_list(ck.scratch + mark, nf), nf);
        ck.nscratch = mark;
        break;
    }
    case TY_ARRAY: {
        U32 et = TYPE(b)->a;
        char num[32];
        if (!u64_eq(TYPE(b)->len, u64_from_ul(cnt))) {
            u64_to_dec(TYPE(b)->len, num);
            cerr_node(n, 471, "an array literal of '%s' needs %s elements (or none), found %lu", type_str(t), num,
                      (unsigned long)cnt);
        }
        for (i = 0; i < cnt; i++) {
            U32 e = LAT(elems, i), ev;
            if (ND(e).kind == N_FIELD_INIT)
                cerr_node(e, 469, "array literal elements are positional (no 'name = value')");
            expr_to(e, et, "array literal element");
            ev = val_after(e, et);
            if (!ev)
                all_const = 0;
            push_scratch(ev);
        }
        if (all_const)
            v = val_simple(VK_AGG, t, val_list(ck.scratch + mark, cnt), cnt);
        ck.nscratch = mark;
        break;
    }
    case TY_UNION:
        cerr_node(n, 474, "unions are built with variant constructors ('%s.v(payload)'), not literals", type_str(t));
        break;
    default:
        cerr_node(n, 475, "a literal of type '%s' must be empty ('%s.{}')", type_str(t), type_str(t));
    }
    ann_set(n, t, v);
    return t;
}

/* ---- function literals and #foreign ---- */

static U32 check_fn_expr(U32 n)
{
    U32 t, func;
    if (ND(n).flags & FN_TYPE) {
        t = type_expr(n, 0);
        ann_set(n, TID_TYPE, VAL_OF_TYPE(t));
        return TID_TYPE;
    }
    if (fn_is_generic(n) || fn_is_typefn(n))
        cerr_node(n, 808, "a generic function or type function literal must be the value of a constant declaration");
    if (ck.fn) {
        func = check_fn_literal(n, 0);
    } else {
        t = fn_signature(n, 1);
        func = new_func(n, 0, t);
        if (ck.npending == ck.cappending)
            ck.pending = (U32 *)grow_array(ck.pending, &ck.cappending, ck.npending + 1, sizeof(U32));
        ck.pending[ck.npending++] = func;
    }
    t = prog.funcs[func].type;
    ANN_REF(n) = func;
    ann_set(n, t, val_simple(VK_FN, t, func, 0));
    return t;
}

/* Node of parameter i (results: i | 0x80000000) of a #foreign type, or the
 * whole type expression if it is not written as a function type. */
static U32 foreign_part(U32 tn, U32 i)
{
    U32 fn = strip_paren(tn), list;
    if (ND(fn).kind != N_FN)
        return tn;
    list = (i & 0x80000000UL) ? ND(fn).b : ND(fn).a;
    i &= 0x7FFFFFFFUL;
    if (i >= LLEN(list))
        return tn;
    return ND(LAT(list, i)).b;
}

static U32 check_foreign(U32 n)
{
    U32 t = eval_type(ND(n).b), blocker = 0, s;
    Str name = ck.f->strs[ND(n).a];
    int rc;
    if (TKIND(t) != TY_FN || !(TYPE(t)->flags & TFL_UNSAFE))
        cerr_node(ND(n).b, 704, "the type of a '#foreign' function must be an 'unsafe fn' type, not '%s'", type_str(t));
    if (TYPE(t)->flags & TFL_VARIADIC)
        cerr_node(n, 1, "C variadic functions cannot be declared in v0");
    if (LIST_LEN(TYPE(t)->b) > 1)
        cerr_node(foreign_part(ND(n).b, 0x80000001UL), 706, "a '#foreign' function can have at most one result");
    for (;;) {
        rc = type_ccompat(t, &blocker);
        if (rc >= 0)
            break;
        require_complete(blocker, n);
    }
    if (!rc) {
        U32 i, l = TYPE(t)->a;
        for (i = 0; i < LIST_LEN(l); i++)
            if (type_ccompat(LIST_AT(l, i), &blocker) != 1)
                cerr_node(foreign_part(ND(n).b, i), 705, "parameter %lu of a '#foreign' function has type '%s', which is not C-compatible",
                          (unsigned long)i + 1, type_str(LIST_AT(l, i)));
        cerr_node(foreign_part(ND(n).b, 0x80000000UL), 705, "the result type '%s' of a '#foreign' function is not C-compatible",
                  type_str(LIST_AT(TYPE(t)->b, 0)));
    }
    if (name.len == 0)
        cerr_tok(ND(n).tok + 1, 707, "the foreign symbol name cannot be empty");
    s = val_string(name);
    ann_set(n, t, val_simple(VK_FOREIGN, t, VAL(s)->u.r.a, 0));
    return t;
}

/* ---- dispatch ---- */

U32 expr(U32 n, U32 want)
{
    Node *nd = &ND(n);
    U32 t;
    switch (nd->kind) {
    case N_INT: case N_FLOAT: case N_CHAR:
        return lit_expr(n, want);
    case N_IDENT:
        return check_ident(n);
    case N_STRING:
        ann_set(n, TID_STRING, val_string(ck.f->strs[nd->a]));
        return TID_STRING;
    case N_TRUE: case N_FALSE:
        ann_set(n, TID_BOOL, val_bool(nd->kind == N_TRUE));
        return TID_BOOL;
    case N_NONE:
        if (!want || TKIND(want) != TY_OPT)
            cerr_node(n, 451, "'none' needs an optional type from the context");
        ann_set(n, want, val_simple(VK_NULL, want, 0, 0));
        return want;
    case N_IMPLICIT_SEL:
        return implicit_sel(n, want);
    case N_PAREN:
        if (is_untyped_lit(n))
            return lit_expr(n, want);
        t = expr(nd->a, want);
        ann_set(n, t, ANN_VAL(nd->a));
        return t;
    case N_UNARY:
        if (is_untyped_lit(n))
            return lit_expr(n, want);
        return check_unary(n, want);
    case N_BINARY:
        if (is_untyped_lit(n))
            return lit_expr(n, want);
        return check_binary(n, want);
    case N_PTR_TYPE: case N_OPT_TYPE: case N_SLICE_TYPE: case N_ARRAY_TYPE:
    case N_STRUCT: case N_ENUM: case N_UNION: case N_DISTINCT:
        t = type_expr(n, 0);
        ann_set(n, TID_TYPE, VAL_OF_TYPE(t));
        return TID_TYPE;
    case N_FN:
        return check_fn_expr(n);
    case N_CALL:
        return check_call(n, want);
    case N_SELECT:
        return check_select(n);
    case N_INDEX:
        return check_index(n);
    case N_SLICE:
        return check_slice(n);
    case N_DEREF:
        return check_deref(n);
    case N_LITERAL:
        return check_literal(n, want);
    case N_FOREIGN:
        return check_foreign(n);
    case N_RUN: {
        int saved = ck.const_ctx;
        U32 v = 0;
        ck.const_ctx = (int)nd->a;
        t = expr(nd->a, want);
        ck.const_ctx = saved;
        if (TKIND(t) == TY_TUPLE)
            cerr_node(nd->a, 462, "'#run' of a call with several results is not supported");
        if (t != TID_VOID && t != TID_TYPE && const_type_bad(t, 0))
            cerr_node(nd->a, 906, "a '#run' result of type '%s' cannot cross into the program (it contains pointers, slices, 'any' or 'rawptr')",
                      type_str(t));
        if (t == TID_VOID)
            (void)ct_run(ir_thunk(ck.file, ck.ann, nd->a, TID_VOID), TID_VOID, nd->a, "'#run'");
        else
            v = ct_value(nd->a, t);
        ann_set(n, t, v);
        return t;
    }
    case N_POLY:
        if (ck.gmode) {
            U32 s = gscope_find(TOKNAME(nd->a));
            if (s) {
                ann_set(n, prog.syms[s].type, prog.syms[s].val);
                return prog.syms[s].type;
            }
        }
        cerr_node(n, 801, "'$%s' is only allowed in the type of a parameter of a generic function", nm(TOKNAME(nd->a)));
        return 0;
    case N_IMPORT:
        cerr_node(n, 317, "'import' must be the entire value of a module-scope constant ('name :: import \"path\"')");
        return 0;
    case N_ERROR_DECL:
        cerr_node(n, 325, "'error \"...\"' must be the entire value of a module-scope constant without a type");
        return 0;
    case N_HASH_SYSTEM:
        cerr_node(n, 1, "'#system' is not supported in v0");
        return 0;
    case N_EXPORT:
        cerr_node(n, 1, "'#export' is not supported in v0");
        return 0;
    case N_SPREAD:
        cerr_node(n, 481, "a spread '..x' is only allowed as the last argument of a call to a variadic function");
        return 0;
    case N_FIELD_INIT:
        cerr_node(n, 469, "'name = value' is only allowed in a struct literal");
        return 0;
    default:
        cerr_node(n, 401, "expected an expression");
        return 0;
    }
}

int place_of_checked(U32 n, Place *pl)
{
    return place_of(n, pl);
}

/* used by statements: the root name of a place */
U32 place_name(U32 n)
{
    return place_root_name(n);
}
