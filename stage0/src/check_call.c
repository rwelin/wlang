/* check_call.c - calls (spec 7.6, 9.7), variant constructors and builtins
 * (Appendix A), casts (spec 7.9), format strings (spec 16). */
#include <stdio.h>
#include <string.h>
#include "checkint.h"
#include "fltfmt.h"

int in_unsafe(void)
{
    return ck.fn && ck.fn->unsafe_depth > 0;
}

U32 callee_name(U32 callee)
{
    callee = strip_paren(callee);
    if (ND(callee).kind == N_IDENT)
        return TOKNAME(ND(callee).tok);
    if (ND(callee).kind == N_SELECT || ND(callee).kind == N_IMPLICIT_SEL)
        return TOKNAME(ND(callee).kind == N_SELECT ? ND(callee).b : ND(callee).a);
    return 0;
}

void arg_ctx(char *buf, U32 i, U32 callee)
{
    U32 name = callee_name(callee);
    if (name)
        sprintf(buf, "argument %lu of the call to '%.60s'", (unsigned long)i + 1, nm(name));
    else
        sprintf(buf, "argument %lu of the call", (unsigned long)i + 1);
}

/* ---- casts ---- */

static int enum_has_value(U32 e, U64 v)
{
    Type *ty = TYPE(e);
    U32 i;
    for (i = 0; i < ty->b; i++)
        if (u64_eq(tt.fields[ty->a + i].val, v))
            return 1;
    return 0;
}

static void not_fit(U32 node, U32 v, U32 from, U32 to)
{
    char num[32];
    if (type_is_signed(from))
        i64_to_dec(VAL(v)->u.i, num);
    else
        u64_to_dec(VAL(v)->u.i, num);
    cerr_node(node, 443, "%s does not fit in %s", num, type_str(to));
}

U32 fold_cast(U32 to, U32 from, U32 v, U32 node)
{
    U32 bt = type_base(to), bf = type_base(from);
    int kt = TKIND(bt), kf = TKIND(bf);
    Val *x;
    if (!v || VAL_IS_TYPE(v))
        return 0;
    x = VAL(v);
    if (kt == TY_INT && (kf == TY_INT || kf == TY_ENUM || kf == TY_RUNE || kf == TY_BOOL)) {
        int fs = kf == TY_INT ? type_is_signed(bf) : kf == TY_ENUM ? type_is_signed(TYPE(bf)->c) : 0;
        if (!vint_fits(x->u.i, fs, TYPE(bt)->bits, type_is_signed(bt)))
            not_fit(node, v, kf == TY_ENUM ? TYPE(bf)->c : bf, to);
        return val_int(to, x->u.i);
    }
    if (kt == TY_FLOAT && kf == TY_INT)
        return val_float(to, TYPE(bt)->bits == 32 ? (double)(float)u64_to_double(x->u.i, type_is_signed(bf))
                                                   : u64_to_double(x->u.i, type_is_signed(bf)));
    if (kt == TY_FLOAT && kf == TY_FLOAT)
        return val_float(to, TYPE(bt)->bits == 32 ? (double)(float)x->u.f : x->u.f);
    if (kt == TY_INT && kf == TY_FLOAT) {
        U64 r;
        if (!double_to_int(x->u.f, TYPE(bt)->bits, type_is_signed(bt), &r))
        {
            char fb[40];
            if (x->u.f != x->u.f)
                cerr_node(node, 443, "NaN cannot be converted to %s", type_str(to));
            flt_format(fb, x->u.f, TYPE(bf)->bits);
            cerr_node(node, 443, "%s is out of range for %s", fb, type_str(to));
        }
        return val_int(to, r);
    }
    if (kt == TY_ENUM && kf == TY_INT) {
        U32 back = TYPE(bt)->c;
        if (!vint_fits(x->u.i, type_is_signed(bf), TYPE(back)->bits, type_is_signed(back)) ||
            !enum_has_value(bt, x->u.i)) {
            char num[32];
            if (type_is_signed(bf))
                i64_to_dec(x->u.i, num);
            else
                u64_to_dec(x->u.i, num);
            if (!vint_fits(x->u.i, type_is_signed(bf), TYPE(back)->bits, type_is_signed(back)))
                cerr_node(node, 443, "%s does not fit in %s", num, type_str(to));
            cerr_node(node, 443, "%s is not a value of enum %s", num, type_str(to));
        }
        return val_int(to, x->u.i);
    }
    if (kt == TY_RUNE && kf == TY_INT) {
        U64 c = x->u.i;
        unsigned long cv;
        if ((type_is_signed(bf) && i64_is_neg(c)) || !u64_fits_bits(c, 21) ||
            (cv = u64_to_ul(c)) > 0x10FFFFUL || (cv >= 0xD800UL && cv <= 0xDFFFUL))
        {
            char num[32];
            if (type_is_signed(bf))
                i64_to_dec(c, num);
            else
                u64_to_dec(c, num);
            cerr_node(node, 443, "%s is not a Unicode scalar value", num);
        }
        return val_int(to, c);
    }
    if (x->kind == VK_INT || x->kind == VK_FLOAT || x->kind == VK_BOOL) {
        U32 nv = x->kind == VK_FLOAT ? val_float(to, x->u.f) : val_int(to, x->u.i);
        return nv;
    }
    return 0;
}

/* The host's byte order for an n-byte object (n = 4 or 8): ord[i] is the
 * significance (0 = least) of byte i.  IEEE floats use the integer order. */
static void host_order(int n, int *ord)
{
    unsigned long one = 1;
    int little = *(unsigned char *)&one == 1, i;
    for (i = 0; i < n; i++)
        ord[i] = little ? i : n - 1 - i;
}

/* bitcast of a constant: reinterprets the bits (spec 7.9). */
static U32 fold_bitcast(U32 to, U32 from, U32 v)
{
    Val *x = VAL(v);
    int kt = TKIND(type_base(to)), kf = TKIND(type_base(from)), bits = TYPE(type_base(to))->bits;
    int n = bits / 8, ord[8], i;
    unsigned char by[8];
    if (kf == kt) {
        if (kt == TY_FLOAT)
            return val_float(to, x->u.f);
        return val_int(to, vint_norm(x->u.i, bits, type_is_signed(to)));
    }
    host_order(n, ord);
    if (kf == TY_FLOAT) {
        U64 r = U64_ZERO;
        if (n == 4) {
            float g = (float)x->u.f;
            memcpy(by, &g, 4);
        } else {
            double d = x->u.f;
            memcpy(by, &d, 8);
        }
        for (i = 0; i < n; i++)
            r = u64_or(r, u64_shl(u64_from_ul((unsigned long)by[i]), (unsigned)(8 * ord[i])));
        return val_int(to, vint_norm(r, bits, type_is_signed(to)));
    }
    for (i = 0; i < n; i++)
        by[i] = (unsigned char)(u64_to_ul(u64_shr(x->u.i, (unsigned)(8 * ord[i]))) & 0xFF);
    if (n == 4) {
        float g;
        memcpy(&g, by, 4);
        return val_float(to, (double)g);
    } else {
        double d;
        memcpy(&d, by, 8);
        return val_float(to, d);
    }
}

static int distinct_related(U32 a, U32 b)
{
    U32 t = a;
    while (TKIND(t) == TY_DISTINCT && TYPE(t)->a && t != TYPE(t)->a) {
        t = TYPE(t)->a;
        if (t == b)
            return 1;
    }
    t = b;
    while (TKIND(t) == TY_DISTINCT && TYPE(t)->a && t != TYPE(t)->a) {
        t = TYPE(t)->a;
        if (t == a)
            return 1;
    }
    return 0;
}

static U32 check_cast(U32 n, U32 to, U32 arg)
{
    U32 from = expr_value(arg, 0), bt = type_base(to), bf = type_base(from), v;
    int kt = TKIND(bt), kf = TKIND(bf), ok = 0;
    if ((kt == TY_RAWPTR && kf == TY_INT && TYPE(bf)->bits == 64 && !type_is_signed(bf)) ||
        (kf == TY_RAWPTR && kt == TY_INT && TYPE(bt)->bits == 64 && !type_is_signed(bt))) {
        if (!in_unsafe())
            cerr_node(n, 702, "a cast between 'rawptr' and 'uint' requires an unsafe context");
        ann_set(n, to, 0);
        return to;
    }
    if (kt == TY_INT && (kf == TY_INT || kf == TY_FLOAT || kf == TY_ENUM || kf == TY_RUNE || kf == TY_BOOL))
        ok = 1;
    else if (kt == TY_FLOAT && (kf == TY_INT || kf == TY_FLOAT))
        ok = 1;
    else if ((kt == TY_ENUM || kt == TY_RUNE) && kf == TY_INT)
        ok = 1;
    else if (distinct_related(to, from))
        ok = 1;
    if (!ok)
        cerr_node(arg, 467, "cannot cast a value of type '%s' to '%s'", type_str(from), type_str(to));
    if (kt == TY_ENUM)
        require_complete(bt, n);
    v = fold_cast(to, from, ANN_VAL(arg), n);
    if (!v && ANN_VAL(arg) && distinct_related(to, from)) {
        U32 x = ANN_VAL(arg);
        if (!VAL_IS_TYPE(x)) {
            Val copy = *VAL(x);
            U32 nv = val_simple(copy.kind, to, 0, 0);
            VAL(nv)->u = copy.u;
            v = nv;
        }
    }
    ann_set(n, to, v);
    return to;
}

/* ---- format strings (spec 16) ---- */

void check_format(U32 msg, U32 args, const char *what)
{
    Str s = ck.f->strs[ND(msg).a];
    U32 i, holes = 0, n = LLEN(args);
    for (i = 0; i < s.len; i++) {
        if (s.p[i] == '%') {
            if (i + 1 < s.len && s.p[i + 1] == '%')
                i++;
            else
                holes++;
        }
    }
    ann_set(msg, TID_STRING, val_string(s));
    if (holes != n)
        cerr_node(msg, 611, "the %s message has %lu placeholder%s but %lu argument%s given", what,
                  (unsigned long)holes, holes == 1 ? "" : "s", (unsigned long)n, n == 1 ? " is" : "s are");
    for (i = 0; i < n; i++) {
        U32 a = LAT(args, i), t;
        int k;
        if (ND(a).kind == N_SPREAD)
            cerr_node(a, 481, "a spread is not allowed in the %s message", what);
        t = expr_value(a, 0);
        k = TKIND(type_base(t));
        if (!(k == TY_INT || k == TY_FLOAT || k == TY_BOOL || k == TY_RUNE || k == TY_STRING ||
              k == TY_ENUM || k == TY_ERROR))
            cerr_node(a, 612, "a value of type '%s' cannot be formatted in the %s message", type_str(t), what);
    }
}

/* ---- builtins ---- */

static const char *const bi_names[] = {
    "", "len", "cast", "truncate", "bitcast", "to_any", "from_any", "any_is",
    "any_id", "any_type_name", "is_c_compatible", "unwrap", "min", "max",
    "abs", "add_checked", "sub_checked", "mul_checked", "size_of",
    "align_of", "type_of", "type_name", "type_id", "type_kind",
    "is_zeroable", "error_name", "error_message", "panic", "old",
    "type_info", "offset_of"
};

static void nargs_is(U32 n, U32 bi, U32 want)
{
    U32 args = ND(n).b, i;
    if (LLEN(args) > want)
        cerr_node(LAT(args, want), 460, "builtin '%s' takes %lu argument%s, found %lu", bi_names[bi], (unsigned long)want,
                  want == 1 ? "" : "s", (unsigned long)LLEN(args));
    if (LLEN(args) < want)
        cerr_node(n, 461, "builtin '%s' takes %lu argument%s, found %lu", bi_names[bi], (unsigned long)want,
                  want == 1 ? "" : "s", (unsigned long)LLEN(args));
    for (i = 0; i < LLEN(args); i++)
        if (ND(LAT(args, i)).kind == N_SPREAD)
            cerr_node(LAT(args, i), 481, "a spread argument is not allowed for builtin '%s'", bi_names[bi]);
}

static U32 type_kind_value(U32 t)
{
    static const signed char kind_of[TY_COUNT] = {
        -1, -1, 0, 1, 2, 3, 4, 13, 14, 15, 16, 7, 6, 5, 8, 12, -1, 9, 10, 11, -1
    };
    U32 b = type_base(t);
    int k = kind_of[TKIND(b)];
    if (b == TID_TYPEKIND)
        k = 10;
    return val_int(TID_TYPEKIND, u64_from_ul((unsigned long)(k < 0 ? 0 : k)));
}

static U32 error_string(U32 v, int message)
{
    U32 s;
    Buf b;
    if (!v || VAL_IS_TYPE(v) || VAL(v)->kind != VK_ERROR)
        return 0;
    s = VAL(v)->u.r.a;
    if (!s)
        return message ? val_string_copy("no error", 8) : val_string_copy("ok", 2);
    if (message) {
        Sym *sy = &prog.syms[s];
        File *f = prog.files[sy->file];
        return val_string(f->strs[f->ast.nodes[f->ast.nodes[sy->node].c].a]);
    }
    b.p = 0;
    b.n = b.cap = 0;
    sym_canonical(s, &b);
    s = val_string_copy(b.p, b.n);
    buf_free(&b);
    return s;
}

static U32 two_same(U32 n, U32 want, U32 *tb_out)
{
    U32 a = LAT(ND(n).b, 0), b = LAT(ND(n).b, 1), ta, tb;
    if (is_untyped_lit(a) && !is_untyped_lit(b)) {
        tb = expr_value(b, 0);
        ta = expr_value(a, tb);
    } else {
        ta = expr_value(a, want && type_is_numeric(want) ? want : 0);
        tb = expr_value(b, ta);
    }
    if (ta != tb)
        cerr_node(b, 467, "mismatched argument types '%s' and '%s'", type_str(ta), type_str(tb));
    *tb_out = tb;
    return ta;
}

U32 check_builtin(U32 n, U32 bi, U32 want)
{
    U32 args = ND(n).b, a0 = LLEN(args) > 0 ? LAT(args, 0) : 0, a1 = LLEN(args) > 1 ? LAT(args, 1) : 0;
    U32 t, x, v = 0, r = 0;
    int k;
    ANN_KIND(n) = RK_CALL_BUILTIN;
    ANN_REF(n) = bi;
    switch (bi) {
    case BI_LEN:
        nargs_is(n, bi, 1);
        t = expr_value(a0, 0);
        if (ck.req_track && ND(strip_paren(a0)).kind == N_IDENT && ANN_REF(strip_paren(a0)) &&
            prog.syms[ANN_REF(strip_paren(a0))].kind == SK_PARAM &&
            (ND(prog.syms[ANN_REF(strip_paren(a0))].node).flags & PARAM_VARIADIC))
            ck.req_var_len++;
        x = type_base(t);
        if (TKIND(x) == TY_PTR && TKIND(type_base(TYPE(x)->a)) == TY_ARRAY)
            x = type_base(TYPE(x)->a);
        if (TKIND(x) == TY_ARRAY)
            v = val_int(TID_I64, TYPE(x)->len);
        else if (TKIND(x) == TY_STRING) {
            if (ANN_VAL(a0) && VAL(ANN_VAL(a0))->kind == VK_STRING)
                v = val_int(TID_I64, u64_from_ul(vt.strs[VAL(ANN_VAL(a0))->u.r.a].len));
        } else if (TKIND(x) != TY_SLICE)
            cerr_node(a0, 467, "'len' needs an array, a pointer to an array, a slice or a string, not '%s'", type_str(t));
        r = TID_I64;
        break;
    case BI_CAST:
        nargs_is(n, bi, 2);
        return check_cast(n, eval_type(a0), a1);
    case BI_TRUNCATE: {
        U32 to;
        nargs_is(n, bi, 2);
        to = eval_type(a0);
        t = expr_value(a1, 0);
        if (!type_is_integer(to) || !type_is_integer(t))
            cerr_node(a1, 467, "'truncate' converts between integer types, not from '%s' to '%s'", type_str(t), type_str(to));
        if (type_int_bits(to) > type_int_bits(t))
            cerr_node(a1, 467, "'truncate' cannot widen '%s' to '%s' (use cast)", type_str(t), type_str(to));
        if ((x = ANN_VAL(a1)) != 0)
            v = val_int(to, vint_norm(VAL(x)->u.i, type_int_bits(to), type_is_signed(to)));
        r = to;
        break;
    }
    case BI_BITCAST: {
        U32 to, bt, bf;
        nargs_is(n, bi, 2);
        to = eval_type(a0);
        t = expr_value(a1, 0);
        bt = type_base(to);
        bf = type_base(t);
        if (!((TKIND(bt) == TY_INT || TKIND(bt) == TY_FLOAT) && (TKIND(bf) == TY_INT || TKIND(bf) == TY_FLOAT) &&
              TYPE(bt)->bits == TYPE(bf)->bits && TYPE(bt)->bits >= 32))
            cerr_node(a1, 467, "'bitcast' converts between f32/i32/u32 or f64/i64/u64, not from '%s' to '%s'",
                      type_str(t), type_str(to));
        if ((x = ANN_VAL(a1)) != 0 && !VAL_IS_TYPE(x))
            v = fold_bitcast(to, t, x);
        r = to;
        break;
    }
    case BI_TO_ANY:
        nargs_is(n, bi, 1);
        t = expr_value(a0, 0);
        if (TKIND(t) != TY_PTR)
            cerr_node(a0, 467, "'to_any' needs a pointer, not '%s'", type_str(t));
        type_mark_id(TYPE(t)->a);
        r = TID_ANY;
        break;
    case BI_FROM_ANY:
        nargs_is(n, bi, 2);
        t = eval_type(a0);
        if (type_contains_type(t))
            cerr_node(a0, 485, "'type' values cannot be referenced at run time");
        expr_to(a1, TID_ANY, "argument 2 of 'from_any'");
        type_mark_id(t);
        r = type_ptr(t);
        break;
    case BI_ANY_IS:
        nargs_is(n, bi, 2);
        expr_to(a0, TID_ANY, "argument 1 of 'any_is'");
        t = eval_type(a1);
        type_mark_id(t);
        r = TID_BOOL;
        break;
    case BI_ANY_ID:
        nargs_is(n, bi, 1);
        expr_to(a0, TID_ANY, "the argument of 'any_id'");
        r = TID_U32;
        break;
    case BI_ANY_TYPE_NAME:
        nargs_is(n, bi, 1);
        expr_to(a0, TID_ANY, "the argument of 'any_type_name'");
        r = TID_STRING;
        break;
    case BI_IS_C_COMPATIBLE: {
        U32 blocker = 0;
        nargs_is(n, bi, 1);
        t = eval_type(a0);
        while ((k = type_ccompat(t, &blocker)) < 0)
            require_complete(blocker, n);
        v = val_bool(k);
        r = TID_BOOL;
        break;
    }
    case BI_UNWRAP:
        nargs_is(n, bi, 1);
        t = expr_value(a0, 0);
        if (TKIND(t) != TY_OPT)
            cerr_node(a0, 467, "'unwrap' needs an optional, not '%s'", type_str(t));
        r = TYPE(t)->a;
        if ((x = ANN_VAL(a0)) != 0 && VAL(x)->kind == VK_SOME)
            v = VAL(x)->u.r.a;
        else if (x && VAL(x)->kind == VK_NULL)
            cerr_node(n, 444, "unwrap of none");
        break;
    case BI_MIN: case BI_MAX: {
        U32 tb;
        nargs_is(n, bi, 2);
        t = two_same(n, want, &tb);
        k = TKIND(type_base(t));
        if (k != TY_INT && k != TY_FLOAT && k != TY_RUNE)
            cerr_node(a0, 467, "'%s' needs integer, float or rune arguments, not '%s'", bi_names[bi], type_str(t));
        if (ANN_VAL(a0) && ANN_VAL(a1)) {
            Val *p = VAL(ANN_VAL(a0)), *q = VAL(ANN_VAL(a1));
            int c;
            if (k == TY_FLOAT)
                c = flt_minmax_a(p->u.f, q->u.f, bi == BI_MAX) ? -1 : 1;
            else {
                c = vint_cmp(p->u.i, q->u.i, k == TY_INT && type_is_signed(t));
                if (bi == BI_MAX)
                    c = -c;
            }
            v = c <= 0 ? ANN_VAL(a0) : ANN_VAL(a1);
        }
        r = t;
        break;
    }
    case BI_ABS:
        nargs_is(n, bi, 1);
        t = expr_value(a0, want && type_is_numeric(want) ? want : 0);
        k = TKIND(type_base(t));
        if (!(k == TY_FLOAT || (k == TY_INT && type_is_signed(t))))
            cerr_node(a0, 467, "'abs' needs a signed integer or float, not '%s'", type_str(t));
        if ((x = ANN_VAL(a0)) != 0) {
            if (k == TY_FLOAT) {
                v = val_float(t, VAL(x)->u.f < 0 ? -VAL(x)->u.f : VAL(x)->u.f);
            } else if (i64_is_neg(VAL(x)->u.i)) {
                U64 res;
                if (vint_neg(VAL(x)->u.i, type_int_bits(t), 1, &res) != VOP_OK)
                    cerr_node(n, 441, "result of abs does not fit in %s", type_str(t));
                v = val_int(t, res);
            } else {
                v = x;
            }
        }
        r = t;
        break;
    case BI_ADD_CHECKED: case BI_SUB_CHECKED: case BI_MUL_CHECKED: {
        U32 tb, el[2];
        nargs_is(n, bi, 2);
        t = two_same(n, 0, &tb);
        if (!type_is_integer(t))
            cerr_node(a0, 467, "'%s' needs integer arguments, not '%s'", bi_names[bi], type_str(t));
        el[0] = t;
        el[1] = TID_BOOL;
        r = type_tuple(el, 2);
        break;
    }
    case BI_SIZE_OF: case BI_ALIGN_OF:
        nargs_is(n, bi, 1);
        t = eval_type(a0);
        if (type_contains_type(t))
            cerr_node(a0, 467, "'%s' cannot be applied to '%s' (it exists only at compile time)", bi_names[bi], type_str(t));
        require_layout(t, a0);
        v = val_int(TID_I64, bi == BI_SIZE_OF ? TYPE(t)->size : u64_from_ul(TYPE(t)->align));
        r = TID_I64;
        break;
    case BI_TYPE_OF: {
        int saved = ck.const_ctx;
        nargs_is(n, bi, 1);
        ck.const_ctx = 0;
        t = expr_value(a0, 0);
        ck.const_ctx = saved;
        v = VAL_OF_TYPE(t);
        r = TID_TYPE;
        break;
    }
    case BI_TYPE_NAME: {
        const char *s;
        nargs_is(n, bi, 1);
        t = eval_type(a0);
        s = type_str(t);
        v = val_string_copy(s, (U32)strlen(s));
        r = TID_STRING;
        break;
    }
    case BI_TYPE_ID:
        nargs_is(n, bi, 1);
        t = eval_type(a0);
        if (type_contains_type(t))
            cerr_node(a0, 467, "'type' values have no runtime type id");
        type_mark_id(t);
        r = TID_U32;
        break;
    case BI_TYPE_KIND:
        nargs_is(n, bi, 1);
        t = eval_type(a0);
        v = type_kind_value(t);
        r = TID_TYPEKIND;
        break;
    case BI_IS_ZEROABLE:
        nargs_is(n, bi, 1);
        t = eval_type(a0);
        v = val_bool(zeroable(t, a0));
        r = TID_BOOL;
        break;
    case BI_ERROR_NAME: case BI_ERROR_MESSAGE:
        nargs_is(n, bi, 1);
        expr_to(a0, TID_ERROR, "the argument of an error builtin");
        v = error_string(ANN_VAL(a0), bi == BI_ERROR_MESSAGE);
        r = TID_STRING;
        break;
    case BI_PANIC:
        if (LLEN(args) == 0)
            cerr_node(n, 461, "'panic' needs a message string literal as its first argument");
        if (ND(a0).kind != N_STRING)
            cerr_node(a0, 610, "'panic' needs a message string literal as its first argument");
        if (ck.pure)
            cerr_node(n, 604, "'panic' cannot be called in a contract or assert");
        {
            /* the format arguments follow the message */
            U32 i, cnt = LLEN(args) - 1, mark = ck.nscratch, l;
            Str s = ck.f->strs[ND(a0).a];
            U32 holes = 0;
            for (i = 0; i < s.len; i++)
                if (s.p[i] == '%') {
                    if (i + 1 < s.len && s.p[i + 1] == '%')
                        i++;
                    else
                        holes++;
                }
            ann_set(a0, TID_STRING, val_string(s));
            if (holes != cnt)
                cerr_node(a0, 611, "the panic message has %lu placeholder%s but %lu argument%s given",
                          (unsigned long)holes, holes == 1 ? "" : "s", (unsigned long)cnt, cnt == 1 ? " is" : "s are");
            (void)mark;
            (void)l;
            for (i = 1; i < LLEN(args); i++) {
                U32 a = LAT(args, i);
                if (ND(a).kind == N_SPREAD)
                    cerr_node(a, 481, "a spread is not allowed in a panic message");
                t = expr_value(a, 0);
                k = TKIND(type_base(t));
                if (!(k == TY_INT || k == TY_FLOAT || k == TY_BOOL || k == TY_RUNE || k == TY_STRING ||
                      k == TY_ENUM || k == TY_ERROR))
                    cerr_node(a, 612, "a value of type '%s' cannot be formatted in a panic message", type_str(t));
            }
        }
        mark_impure(IMP_PANIC, n, 0);
        r = TID_VOID;
        break;
    case BI_OLD:
        nargs_is(n, bi, 1);
        if (!ck.in_ensures)
            cerr_node(n, 605, "'old' can only be used in an 'ensures' clause");
        if (ck.in_old)
            cerr_node(n, 606, "'old' cannot be nested");
        ck.in_old = 1;
        r = expr_value(a0, want);
        ck.in_old = 0;
        v = 0;
        break;
    default:
        cerr_node(n, 1, "builtin '%s' is not supported in v0", bi_names[bi]);
    }
    ann_set(n, r, v);
    return r;
}

/* ---- calls ---- */

/* The token of the variant name in the callee of a constructor call. */
static U32 variant_name_tok(U32 n)
{
    U32 c = strip_paren(ND(n).a);
    if (ND(c).kind == N_SELECT)
        return ND(c).b;
    if (ND(c).kind == N_IMPLICIT_SEL)
        return ND(c).a;
    return ast_first_tok(&ck.f->ast, n);
}

static U32 variant_ctor(U32 n, U32 ut, U32 vidx)
{
    U32 args = ND(n).b, b = type_base(ut), f = TYPE(b)->a + vidx, pt = tt.fields[f].type, arg, v = 0;
    char ctx[128];
    if (!pt)
        cerr_tok(variant_name_tok(n), 455, "variant '%s' of '%s' has no payload: write it without parentheses",
                  nm(tt.fields[f].name), type_str(ut));
    if (LLEN(args) > 1)
        cerr_node(LAT(args, 1), 460, "variant constructor '%s' takes exactly one payload value, found %lu",
                  nm(tt.fields[f].name), (unsigned long)LLEN(args));
    if (LLEN(args) != 1)
        cerr_node(n, 461, "variant constructor '%s' takes exactly one payload value, found %lu",
                  nm(tt.fields[f].name), (unsigned long)LLEN(args));
    arg = LAT(args, 0);
    if (ND(arg).kind == N_SPREAD)
        cerr_node(arg, 481, "a spread is not allowed in a variant constructor");
    sprintf(ctx, "the payload of variant '%.60s'", nm(tt.fields[f].name));
    expr_to(arg, pt, ctx);
    if (ANN_VAL(arg)) {
        U32 pv = ANN_VAL(arg);
        if (ANN_CONV(arg) == CONV_WRAP)
            pv = val_simple(VK_SOME, pt, pv, 0);
        v = val_simple(VK_UNION, ut, vidx, pv);
    }
    ANN_KIND(n) = RK_CALL_VARIANT;
    ANN_REF(n) = vidx;
    ann_set(n, ut, v);
    return ut;
}

/* The generic intrinsics of std/raw (spec 18.5).  They are implemented by
 * the compiler, so a call needs only its type: the $T parameters are bound
 * by the simple patterns of their signatures, without instantiating a body.
 * The call is annotated RK_CALL_RAW (ref = the symbol). */
static U32 raw_block_type(U32 s, U32 n)
{
    U32 b = mod_lookup(prog.syms[s].module, intern_cstr(&prog.ctx.names, "Block"));
    if (!b)
        cerr_node(n, 301, "std/raw has no 'Block' type");
    need_sym(b, n);
    if (!VAL_IS_TYPE(prog.syms[b].val))
        cerr_node(n, 301, "'raw.Block' is not a type");
    return VAL_TYPE_OF(prog.syms[b].val);
}

static U32 raw_type_arg(U32 a)
{
    U32 t = eval_type(a);
    if (type_contains_type(t))
        cerr_node(a, 485, "'type' values exist only at compile time");
    require_layout(t, a);
    return t;
}

static U32 check_raw_generic(U32 n, U32 s)
{
    const char *name = nm(prog.syms[s].name);
    U32 args = ND(n).b, nargs = LLEN(args), i, r = TID_VOID, t, blk;
    for (i = 0; i < nargs; i++)
        if (ND(LAT(args, i)).kind == N_SPREAD)
            cerr_node(LAT(args, i), 481, "a spread argument is not allowed here");
    if (!in_unsafe())
        cerr_node(n, 701, "calling an unsafe function requires an unsafe context ('unsafe { ... }')");
#define RAW_NARGS(k) if (nargs != (k)) cerr_node(nargs > (k) ? LAT(args, (k)) : n, nargs > (k) ? 460 : 461, "'raw.%s' takes %d argument%s, found %lu", name, (k), (k) == 1 ? "" : "s", (unsigned long)nargs)
    if (strcmp(name, "load") == 0) {
        RAW_NARGS(2);
        r = raw_type_arg(LAT(args, 0));
        expr_to(LAT(args, 1), TID_RAWPTR, "argument 2 of 'raw.load'");
    } else if (strcmp(name, "store") == 0) {
        RAW_NARGS(2);
        expr_to(LAT(args, 0), TID_RAWPTR, "argument 1 of 'raw.store'");
        t = expr_value(LAT(args, 1), 0);
        if (type_contains_type(t))
            cerr_node(LAT(args, 1), 485, "'type' values exist only at compile time");
        require_layout(t, LAT(args, 1));
    } else if (strcmp(name, "make_ptr") == 0) {
        RAW_NARGS(2);
        t = raw_type_arg(LAT(args, 0));
        blk = raw_block_type(s, n);
        expr_to(LAT(args, 1), blk, "argument 2 of 'raw.make_ptr'");
        r = type_ptr(t);
    } else if (strcmp(name, "make_slice") == 0) {
        RAW_NARGS(3);
        t = raw_type_arg(LAT(args, 0));
        blk = raw_block_type(s, n);
        expr_to(LAT(args, 1), blk, "argument 2 of 'raw.make_slice'");
        expr_to(LAT(args, 2), TID_I64, "argument 3 of 'raw.make_slice'");
        r = type_slice(t);
    } else if (strcmp(name, "block_of") == 0 || strcmp(name, "slice_block") == 0) {
        int want_ptr = name[0] == 'b';
        RAW_NARGS(1);
        t = expr_value(LAT(args, 0), 0);
        if (TKIND(t) != (want_ptr ? TY_PTR : TY_SLICE))
            cerr_node(LAT(args, 0), 467, "'raw.%s' needs a %s, not '%s'", name, want_ptr ? "pointer" : "slice", type_str(t));
        require_layout(TYPE(t)->a, LAT(args, 0));
        r = raw_block_type(s, n);
    } else {
        cerr_node(n, 1, "calling generic function '%s' requires compile-time execution (not yet implemented)", name);
    }
#undef RAW_NARGS
    ANN_KIND(n) = RK_CALL_RAW;
    ANN_REF(n) = s;
    ann_set(n, r, 0);
    return r;
}

U32 check_call(U32 n, U32 want)
{
    U32 callee = ND(n).a, args = ND(n).b, nargs = LLEN(args), c = strip_paren(callee);
    U32 s = 0, ct, ft, pl, np, nfixed, i, func = 0, r;
    int variadic, direct = 0;
    char ctx[160];

    /* .v(payload) with an expected union type */
    if (ND(c).kind == N_IMPLICIT_SEL) {
        U32 tw = want, b, f, name = TOKNAME(ND(c).a);
        if (tw && TKIND(tw) == TY_OPT)
            tw = TYPE(tw)->a;
        b = tw ? type_base(tw) : 0;
        if (!b || TKIND(b) != TY_UNION)
            cerr_node(c, 451, "'.%s(...)' needs a union type from the context", nm(name));
        require_complete(b, c);
        f = find_field(b, name);
        if (f == U32_MAX)
            cerr_tok(ND(c).a, 453, "'%s' has no variant named '%s'", type_str(tw), nm(name));
        ANN_KIND(c) = RK_VARIANT;
        ANN_REF(c) = f - TYPE(b)->a;
        ann_set(c, tw, 0);
        return variant_ctor(n, tw, f - TYPE(b)->a);
    }
    if (ND(c).kind == N_IDENT) {
        s = lookup_ident(c, TOKNAME(ND(c).tok));
        if (s && prog.syms[s].kind == SK_BUILTIN) {
            ANN_REF(c) = s;
            return check_builtin(n, prog.syms[s].val, want);
        }
        if (s && prog.syms[s].kind != SK_CONST)
            s = 0;
    } else if (ND(c).kind == N_SELECT) {
        s = resolve_select_sym(c);
        if (!s) {
            /* T.variant(payload) */
            U32 ta = expr_value(ND(c).a, 0);
            if (ta == TID_TYPE && VAL_IS_TYPE(ANN_VAL(ND(c).a))) {
                U32 tv = VAL_TYPE_OF(ANN_VAL(ND(c).a)), b = type_base(tv), f;
                if (TKIND(b) == TY_UNION) {
                    require_complete(b, c);
                    f = find_field(b, TOKNAME(ND(c).b));
                    if (f == U32_MAX)
                        cerr_tok(ND(c).b, 453, "'%s' has no variant named '%s'", type_str(tv), nm(TOKNAME(ND(c).b)));
                    ANN_KIND(c) = RK_VARIANT;
                    ANN_REF(c) = f - TYPE(b)->a;
                    ann_set(c, tv, 0);
                    return variant_ctor(n, tv, f - TYPE(b)->a);
                }
            }
        }
    }
    if (s && prog.syms[s].kind == SK_CONST) {
        need_sym(s, c);
        if ((prog.syms[s].flags & SF_GENERIC) && strcmp(prog.mods[prog.syms[s].module].path, "std/raw") == 0)
            return check_raw_generic(n, s);
        if (prog.syms[s].flags & (SF_GENERIC | SF_TYPEFN))
            return check_generic_call(n, s, want);
    }
    ct = expr_value(callee, 0);
    if (ct == TID_TYPE && ANN_VAL(callee) == VAL_OF_TYPE(TID_ERROR)) {
        /* err.detail.where, err.detail.type: Error(D) as the last result */
        U32 d;
        if (n != ck.detail_node || nargs != 1)
            cerr_node(callee, 425, "'Error(...)' is permitted only as the last result of a function type, with one detail type");
        d = eval_type(LAT(args, 0));
        if (!zeroable(d, LAT(args, 0)))
            cerr_node(LAT(args, 0), 426, "the detail type '%s' is not zeroable", type_str(d));
        ck.detail_type = d;
        ann_set(n, TID_TYPE, VAL_OF_TYPE(TID_ERROR));
        return TID_TYPE;
    }
    if (ct == TID_TYPE)
        cerr_node(n, 464, "a type cannot be called; conversions are written 'cast(T, x)'");
    ft = type_base(ct);
    if (TKIND(ft) != TY_FN)
        cerr_node(callee, 459, "cannot call a value of type '%s'", type_str(ct));
    if (s && prog.syms[s].kind == SK_CONST && prog.syms[s].val && !VAL_IS_TYPE(prog.syms[s].val)) {
        Val *sv = VAL(prog.syms[s].val);
        if (sv->kind == VK_FN) {
            func = sv->u.r.a;
            direct = 1;
            ANN_KIND(n) = RK_CALL_DIRECT;
            ANN_REF(n) = func;
        } else if (sv->kind == VK_FOREIGN) {
            direct = 2;
            ANN_KIND(n) = RK_CALL_FOREIGN;
            ANN_REF(n) = s;
        }
    }
    if (!direct) {
        ANN_KIND(n) = RK_CALL_VALUE;
        if (ck.pure)
            cerr_node(n, 603, "a contract or assert cannot call through a function value (it might not be pure)");
        mark_impure(IMP_FNVALUE, n, 0);
    }
    if (direct == 2 && (ck.const_ctx || !ck.fn))
        cerr_node(n, 904, "'#foreign' functions cannot be called at compile time");
    if ((TYPE(ft)->flags & TFL_UNSAFE) && !in_unsafe())
        cerr_node(n, 701, "calling an unsafe function requires an unsafe context ('unsafe { ... }')");
    pl = TYPE(ft)->a;
    np = LIST_LEN(pl);
    variadic = (TYPE(ft)->flags & TFL_VARIADIC) != 0;
    nfixed = variadic ? np - 1 : np;
    for (i = 0; i < nargs; i++) {
        U32 a = LAT(args, i);
        arg_ctx(ctx, i, callee);
        if (ND(a).kind == N_SPREAD) {
            U32 st, et;
            if (!variadic)
                cerr_node(a, 481, "a spread argument needs a variadic function");
            if (i != nfixed || i + 1 != nargs)
                cerr_node(a, 481, "a spread must be the only argument for the variadic parameter");
            et = LIST_AT(pl, np - 1);
            st = type_slice(et);
            expr_to(ND(a).a, st, ctx);
            ann_set(a, st, 0);
            continue;
        }
        if (i < nfixed) {
            expr_to(a, LIST_AT(pl, i), ctx);
        } else if (variadic) {
            U32 et = LIST_AT(pl, np - 1);
            if (et == TID_ANY) {
                check_any_arg(a);
            } else {
                expr_to(a, et, ctx);
            }
        } else {
            cerr_node(a, 460, "too many arguments in the call (expected %lu, found %lu)", (unsigned long)np,
                      (unsigned long)nargs);
        }
    }
    if (nargs < nfixed)
        cerr_node(n, 461, "not enough arguments in the call (expected %s%lu, found %lu)", variadic ? "at least " : "",
                  (unsigned long)nfixed, (unsigned long)nargs);
    if (direct == 1)
        return finish_direct_call(n, func, ft);
    r = call_result_type(ft);
    ann_set(n, r, 0);
    return r;
}

/* A variadic `..any` argument. */
void check_any_arg(U32 a)
{
    U32 t = expr_value(a, 0);
    if (type_contains_type(t))
        cerr_node(a, 485, "a value of type '%s' cannot be passed as 'any' (types exist only at compile time)",
                  type_str(t));
    if (t != TID_ANY) {
        ANN_CONV(a) = CONV_ANY;
        type_mark_id(t);
    }
}

/* ---- spec 10.5 error details ---- */

U32 nodetail_type(U32 node)
{
    U32 s;
    if (prog.tid_nodetail)
        return prog.tid_nodetail;
    s = mod_lookup(prog.core_module, ck.names_nodetail);
    if (!s)
        cerr_node(node, 5, "error details need 'NoDetail' from std/core");
    need_sym(s, node);
    if (!VAL_IS_TYPE(prog.syms[s].val))
        cerr_node(node, 5, "std/core.NoDetail is not a type");
    prog.tid_nodetail = VAL_TYPE_OF(prog.syms[s].val);
    return prog.tid_nodetail;
}

U32 fn_detail(U32 ft)
{
    U32 rl, nr;
    ft = type_base(ft);
    if (TKIND(ft) != TY_FN)
        return 0;
    rl = TYPE(ft)->b;
    nr = LIST_LEN(rl);
    if (nr == 0 || LIST_AT(rl, nr - 1) != TID_ERROR)
        return 0;
    return TYPE(ft)->c ? TYPE(ft)->c : nodetail_type(0);
}

U32 call_fn_type(U32 e)
{
    e = strip_paren(e);
    if (ND(e).kind != N_CALL)
        return 0;
    switch (ANN_KIND(e)) {
    case RK_CALL_DIRECT:
        return prog.funcs[ANN_REF(e)].type;
    case RK_CALL_VALUE:
        return type_base(ANN_TYPE(ND(e).a));
    default:
        return 0;
    }
}

U32 call_result_type(U32 ft)
{
    U32 rl = TYPE(ft)->b, nr = LIST_LEN(rl);
    if (nr == 0)
        return TID_VOID;
    if (nr == 1)
        return LIST_AT(rl, 0);
    return type_tuple(&tt.lists[rl + 1], nr);
}

/* The runtime parameters of func with comptime-known arguments at call n
 * (bit i = runtime parameter i; the variadic parameter's bit if the
 * argument count is known), see check_ct.c. */
static U32 const_arg_mask(U32 n, U32 func, U32 ft)
{
    Func *fu = &prog.funcs[func];
    File *gf = prog.files[fu->file];
    U32 args = ND(n).b, i, ri = 0, m = 0, np = LIST_LEN(TYPE(ft)->a);
    U32 gparams = gf->ast.nodes[fu->node].a, gnp = gf->ast.extra[gparams];
    int variadic = (TYPE(ft)->flags & TFL_VARIADIC) != 0, spread = 0;
    U32 nfixed = variadic ? np - 1 : np;
    for (i = 0; i < LLEN(args); i++) {
        U32 a = LAT(args, i);
        if ((fu->flags & FN_F_INST) &&
            (gf->ast.nodes[gf->ast.extra[gparams + 1 + (i < gnp ? i : gnp - 1)]].flags & PARAM_POLY))
            continue;
        if (ri >= nfixed) {
            if (ND(a).kind == N_SPREAD)
                spread = 1;
            continue;
        }
        if (ANN_VAL(a) && !VAL_IS_TYPE(ANN_VAL(a)) && ri < 30)
            m |= (U32)1 << ri;
        ri++;
    }
    if (variadic && !spread && nfixed < 30)
        m |= (U32)1 << nfixed;
    return m;
}

/* The bookkeeping of a direct call n of func (arguments checked). */
U32 finish_direct_call(U32 n, U32 func, U32 ft)
{
    U32 r = call_result_type(ft);
    record_call_edge(func);
    check_pure_call(func, n);
    if (prog.funcs[func].contracts) {
        PendingCall *pc;
        U32 cmask = const_arg_mask(n, func, ft);
        /* (the callee's clauses may not be analysed yet: filtered later) */
        if (!cmask)
            goto done;
        if (prog.npcalls == prog.cappcalls)
            prog.pcalls = (PendingCall *)grow_array(prog.pcalls, &prog.cappcalls, prog.npcalls + 1, sizeof(PendingCall));
        pc = &prog.pcalls[prog.npcalls++];
        pc->file = ck.file;
        pc->node = n;
        pc->ann = ck.ann;
        pc->func = func;
        pc->cmask = cmask;
    }
done:
    ann_set(n, r, 0);
    return r;
}
