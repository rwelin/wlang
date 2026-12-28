/* check_type.c - type expressions, nominal types, function signatures,
 * completeness and layout requirements. */
#include <string.h>
#include "checkint.h"

/* Nominal types whose members are being evaluated (TFL_BUSY); cleared when
 * a job is aborted (see busy_reset). */
static U32 busy[256];
static U32 nbusy;

void busy_reset(void)
{
    while (nbusy > 0)
        TYPE(busy[--nbusy])->flags &= (U16)~TFL_BUSY;
}

static void busy_push(U32 t)
{
    if (nbusy == sizeof busy / sizeof busy[0])
        cerr_node(TYPE(t)->node, "type definitions nested too deeply");
    TYPE(t)->flags |= TFL_BUSY;
    busy[nbusy++] = t;
}

static void busy_pop(U32 t)
{
    TYPE(t)->flags &= (U16)~TFL_BUSY;
    if (nbusy > 0 && busy[nbusy - 1] == t)
        nbusy--;
}

U32 eval_type(U32 n)
{
    int saved = ck.const_ctx;
    U32 t, v;
    ck.const_ctx = 1;
    t = expr(n, 0);
    ck.const_ctx = saved;
    v = ANN_VAL(n);
    if (t != TID_TYPE)
        cerr_node(n, "expected a type, found a value of type '%s'", type_str(t));
    if (!VAL_IS_TYPE(v))
        cerr_node(n, "expected a type that is known at compile time");
    return VAL_TYPE_OF(v);
}

void require_complete(U32 t, U32 node)
{
    Type *ty = TYPE(t);
    U32 owner;
    if (!type_is_nominal(t) || (ty->flags & TFL_COMPLETE))
        return;
    if (ty->flags & TFL_BUSY)
        cerr_node(node, "type '%s' is used before its definition is complete", type_str(t));
    owner = ty->owner;
    if (!owner)
        silent_abort();
    switch (prog.syms[owner].state) {
    case SS_ERROR:
    case SS_DONE:
        silent_abort();
        break;
    case SS_RUNNING:
        if (prog.syms[owner].job == ck.job)
            cerr_node(node, "type '%s' is used before its definition is complete", type_str(t));
        silent_abort();
        break;
    default:
        suspend_on(owner);
    }
}

void require_layout(U32 t, U32 node)
{
    for (;;) {
        U32 blk = 0;
        int rc = type_layout(t, &blk);
        switch (rc) {
        case LAY_OK:
            return;
        case LAY_INCOMPLETE:
            require_complete(blk, node);
            if (!(TYPE(blk)->flags & TFL_COMPLETE))
                silent_abort();
            break;
        case LAY_CYCLE:
            cerr_node(node, "type '%s' contains itself by value", type_str(blk));
            break;
        case LAY_TOO_BIG:
            cerr_node(node, "type '%s' is too large", type_str(blk));
            break;
        default:
            cerr_node(node, "type '%s' exists only at compile time and has no layout", type_str(blk));
        }
    }
}

int zeroable(U32 t, U32 node)
{
    require_layout(t, node);
    return (TYPE(t)->flags & TFL_ZEROABLE) != 0;
}

void type_mark_id(U32 t)
{
    TYPE(t)->flags |= TFL_TYPEID;
}

U32 find_field(U32 t, U32 name)
{
    Type *ty = TYPE(t);
    U32 i;
    for (i = 0; i < ty->b; i++)
        if (tt.fields[ty->a + i].name == name)
            return ty->a + i;
    return U32_MAX;
}

/* A component type of a composite type must be a runtime type. */
static void runtime_component(U32 t, U32 node, const char *what)
{
    if (type_contains_type(t))
        cerr_node(node, "'type' cannot be used as %s (types exist only at compile time)", what);
}

/* ---- generic detection ---- */

static int contains_poly(File *f, U32 n)
{
    Node *nd;
    U32 i;
    if (!n)
        return 0;
    nd = &f->ast.nodes[n];
    switch (nd->kind) {
    case N_POLY:
        return 1;
    case N_PTR_TYPE: case N_OPT_TYPE: case N_SLICE_TYPE: case N_PAREN:
    case N_DISTINCT:
        return contains_poly(f, nd->a);
    case N_ARRAY_TYPE:
        return contains_poly(f, nd->a) || contains_poly(f, nd->b);
    case N_SELECT:
        return contains_poly(f, nd->a);
    case N_CALL:
        if (contains_poly(f, nd->a))
            return 1;
        for (i = 0; i < AST_LIST_LEN(&f->ast, nd->b); i++)
            if (contains_poly(f, AST_LIST_AT(&f->ast, nd->b, i)))
                return 1;
        return 0;
    case N_FN:
        for (i = 0; i < AST_LIST_LEN(&f->ast, nd->a); i++) {
            U32 p = AST_LIST_AT(&f->ast, nd->a, i);
            if ((f->ast.nodes[p].flags & PARAM_POLY) || contains_poly(f, f->ast.nodes[p].b))
                return 1;
        }
        for (i = 0; i < AST_LIST_LEN(&f->ast, nd->b); i++)
            if (contains_poly(f, f->ast.nodes[AST_LIST_AT(&f->ast, nd->b, i)].b))
                return 1;
        return 0;
    default:
        return 0;
    }
}

int fn_is_generic(U32 n)
{
    U32 params = ND(n).a, i;
    for (i = 0; i < LLEN(params); i++) {
        U32 p = LAT(params, i);
        if ((ND(p).flags & PARAM_POLY) || contains_poly(ck.f, ND(p).b))
            return 1;
    }
    return 0;
}

int fn_is_typefn(U32 n)
{
    U32 results = ND(n).b, i;
    for (i = 0; i < LLEN(results); i++) {
        U32 r = strip_paren(ND(LAT(results, i)).b);
        if (ND(r).kind == N_IDENT && TOKNAME(ND(r).tok) < prog.univ_cap &&
            lookup(TOKNAME(ND(r).tok)) == prog.univ[TOKNAME(ND(r).tok)] &&
            prog.univ[TOKNAME(ND(r).tok)] &&
            prog.syms[prog.univ[TOKNAME(ND(r).tok)]].val == VAL_OF_TYPE(TID_TYPE))
            return 1;
    }
    return 0;
}

/* ---- function signatures ---- */

U32 fn_signature(U32 n, int for_literal)
{
    U32 params = ND(n).a, results = ND(n).b, np = LLEN(params), nr = LLEN(results), i, j;
    U32 mark = ck.nscratch, t;
    int flags = (ND(n).flags & FN_UNSAFE) ? TFL_UNSAFE : 0;
    (void)for_literal;
    for (i = 0; i < np; i++) {
        U32 p = LAT(params, i), pt;
        if (ND(p).flags & PARAM_POLY)
            cerr_tok(ND(p).tok, "function types cannot have compile-time parameters ($%s)", nm(TOKNAME(ND(p).a)));
        if (ND(p).flags & PARAM_VARIADIC) {
            if (i + 1 != np)
                cerr_tok(ND(p).tok, "only the last parameter can be variadic");
            flags |= TFL_VARIADIC;
        }
        for (j = 0; j < i; j++) {
            U32 q = LAT(params, j);
            if (TOKNAME(ND(q).a) == TOKNAME(ND(p).a) && TOKNAME(ND(p).a) != ck.names_blank)
                cerr_tok(ND(p).a, "duplicate parameter name '%s'", nm(TOKNAME(ND(p).a)));
        }
        pt = eval_type(ND(p).b);
        if (pt == TID_TYPE)
            cerr_node(ND(p).b, "parameter '%s' of type 'type' must be a compile-time parameter ('$%s: type')",
                      nm(TOKNAME(ND(p).a)), nm(TOKNAME(ND(p).a)));
        runtime_component(pt, ND(p).b, "a parameter type");
        push_scratch(pt);
    }
    for (i = 0; i < nr; i++) {
        U32 r = LAT(results, i), rt;
        if (ND(r).a) {
            for (j = 0; j < np; j++)
                if (TOKNAME(ND(LAT(params, j)).a) == TOKNAME(ND(r).a))
                    cerr_tok(ND(r).a, "result name '%s' is also a parameter name", nm(TOKNAME(ND(r).a)));
            for (j = 0; j < i; j++)
                if (TOKNAME(ND(LAT(results, j)).a) == TOKNAME(ND(r).a))
                    cerr_tok(ND(r).a, "duplicate result name '%s'", nm(TOKNAME(ND(r).a)));
        }
        rt = eval_type(ND(r).b);
        if (rt == TID_TYPE)
            cerr_node(ND(r).b, "function types cannot return 'type' (only type functions can)");
        runtime_component(rt, ND(r).b, "a result type");
        push_scratch(rt);
    }
    t = type_fn(ck.scratch + mark, np, ck.scratch + mark + np, nr, flags);
    ck.nscratch = mark;
    return t;
}

/* ---- nominal types ---- */

static void complete_struct(U32 t, U32 n)
{
    U32 list = ND(n).a, cnt = LLEN(list), i, j, mark = ck.nscratch, first = 0;
    for (i = 0; i < cnt; i++) {
        U32 fd = LAT(list, i), ft;
        for (j = 0; j < i; j++)
            if (TOKNAME(ND(LAT(list, j)).a) == TOKNAME(ND(fd).a))
                cerr_tok(ND(fd).a, "duplicate field name '%s'", nm(TOKNAME(ND(fd).a)));
        ft = eval_type(ND(fd).b);
        runtime_component(ft, ND(fd).b, "a field type");
        push_scratch(ft);
    }
    for (i = 0; i < cnt; i++) {
        U32 fd = LAT(list, i);
        U32 f = type_add_field(TOKNAME(ND(fd).a), ck.scratch[mark + i], U64_ZERO, ND(fd).a,
                               (ND(fd).flags & DECL_PUB) != 0);
        if (i == 0)
            first = f;
    }
    ck.nscratch = mark;
    type_set_members(t, cnt ? first : tt.nfields, cnt);
}

static void complete_union(U32 t, U32 n)
{
    U32 list = ND(n).a, cnt = LLEN(list), i, j, mark = ck.nscratch, first = 0;
    if (cnt == 0)
        cerr_node(n, "a union needs at least one variant");
    if (cnt > 65536)
        cerr_node(n, "a union can have at most 65536 variants");
    for (i = 0; i < cnt; i++) {
        U32 v = LAT(list, i), pt = 0;
        for (j = 0; j < i; j++)
            if (TOKNAME(ND(LAT(list, j)).a) == TOKNAME(ND(v).a))
                cerr_tok(ND(v).a, "duplicate variant name '%s'", nm(TOKNAME(ND(v).a)));
        if (ND(v).b) {
            pt = eval_type(ND(v).b);
            runtime_component(pt, ND(v).b, "a variant payload type");
        }
        push_scratch(pt);
    }
    for (i = 0; i < cnt; i++) {
        U32 v = LAT(list, i);
        U32 f = type_add_field(TOKNAME(ND(v).a), ck.scratch[mark + i], U64_ZERO, ND(v).a, 1);
        if (i == 0)
            first = f;
    }
    ck.nscratch = mark;
    TYPE(t)->c = cnt <= 256 ? TID_U8 : TID_U16;
    type_set_members(t, first, cnt);
}

static void complete_enum(U32 t, U32 n)
{
    U32 list = ND(n).b, cnt = LLEN(list), i, j, mark = ck.nscratch, first = 0, bt = TID_U32;
    U64 prev = U64_ZERO;
    int bits, sgn, saved = ck.const_ctx;
    if (ND(n).a) {
        bt = eval_type(ND(n).a);
        if (TKIND(bt) != TY_INT)
            cerr_node(ND(n).a, "the backing type of an enum must be an integer type, not '%s'", type_str(bt));
    }
    if (cnt == 0)
        cerr_node(n, "an enum needs at least one member");
    bits = TYPE(bt)->bits;
    sgn = (TYPE(bt)->flags & TFL_SIGNED) != 0;
    for (i = 0; i < cnt; i++) {
        U32 m = LAT(list, i);
        U64 v;
        for (j = 0; j < i; j++)
            if (TOKNAME(ND(LAT(list, j)).a) == TOKNAME(ND(m).a))
                cerr_tok(ND(m).a, "duplicate enum member '%s'", nm(TOKNAME(ND(m).a)));
        if (ND(m).b) {
            U32 val;
            ck.const_ctx = 1;
            expr_to(ND(m).b, bt, "enum member value");
            ck.const_ctx = saved;
            val = ANN_VAL(ND(m).b);
            if (!val)
                val = ct_value(ND(m).b, bt);
            if (!val || VAL_IS_TYPE(val) || VAL(val)->kind != VK_INT)
                cerr_node(ND(m).b, "enum member value must be a constant");
            v = VAL(val)->u.i;
        } else if (i == 0) {
            v = U64_ZERO;
        } else if (vint_binop(T_PLUS, prev, U64_ONE, bits, sgn, 0, &v) != VOP_OK) {
            cerr_tok(ND(m).a, "the value of enum member '%s' (previous + 1) does not fit in '%s'",
                     nm(TOKNAME(ND(m).a)), type_str(bt));
        }
        push_scratch((U32)v.hi);
        push_scratch((U32)v.lo);
        for (j = 0; j < i; j++) {
            if (ck.scratch[mark + 2 * j] == (U32)v.hi && ck.scratch[mark + 2 * j + 1] == (U32)v.lo)
                cerr_tok(ND(m).a, "enum member '%s' has the same value as '%s'",
                         nm(TOKNAME(ND(m).a)), nm(TOKNAME(ND(LAT(list, j)).a)));
        }
        prev = v;
    }
    for (i = 0; i < cnt; i++) {
        U32 m = LAT(list, i);
        U32 f = type_add_field(TOKNAME(ND(m).a), 0,
                               u64_make(ck.scratch[mark + 2 * i], ck.scratch[mark + 2 * i + 1]), ND(m).a, 1);
        if (i == 0)
            first = f;
    }
    ck.nscratch = mark;
    TYPE(t)->c = bt;
    type_set_members(t, first, cnt);
}

/* Builds the type denoted by a type-syntax node.  sym is the constant
 * whose entire initialiser this is (it names nominal types), or 0. */
U32 type_expr(U32 n, U32 sym)
{
    Node *nd = &ND(n);
    U32 e;
    switch (nd->kind) {
    case N_PTR_TYPE:
        e = eval_type(nd->a);
        runtime_component(e, nd->a, "a pointer element type");
        return type_ptr(e);
    case N_SLICE_TYPE:
        e = eval_type(nd->a);
        runtime_component(e, nd->a, "a slice element type");
        return type_slice(e);
    case N_OPT_TYPE:
        e = eval_type(nd->a);
        if (e == TID_TYPE)
            cerr_node(n, "'?type' is not allowed");
        runtime_component(e, nd->a, "an optional payload type");
        if (TKIND(e) == TY_OPT)
            cerr_node(n, "an optional of an optional ('??T') is not allowed");
        return type_opt(e);
    case N_ARRAY_TYPE: {
        U32 ln = nd->a, v, lt;
        int saved = ck.const_ctx;
        U32 elem;
        if (ND(strip_paren(ln)).kind == N_IDENT && TOKNAME(ND(strip_paren(ln)).tok) == ck.names_blank)
            cerr_node(n, "'[_]' is only allowed as the type of a composite literal");
        ck.const_ctx = 1;
        lt = expr_value(ln, TID_I64);
        ck.const_ctx = saved;
        v = ANN_VAL(ln);
        if (!type_is_integer(lt))
            cerr_node(ln, "array length must be an integer, not '%s'", type_str(lt));
        if (!v)
            v = ct_value(ln, lt);
        if (!v || VAL_IS_TYPE(v) || VAL(v)->kind != VK_INT)
            cerr_node(ln, "array length must be known at compile time");
        if (type_is_signed(lt) && i64_is_neg(VAL(v)->u.i))
            cerr_node(ln, "array length cannot be negative");
        elem = eval_type(nd->b);
        runtime_component(elem, nd->b, "an array element type");
        return type_array(elem, VAL(v)->u.i);
    }
    case N_FN:
        return fn_signature(n, 0);
    case N_STRUCT: case N_UNION: case N_ENUM: case N_DISTINCT: {
        int kind = nd->kind == N_STRUCT ? TY_STRUCT : nd->kind == N_UNION ? TY_UNION :
                   nd->kind == N_ENUM ? TY_ENUM : TY_DISTINCT;
        int created;
        U32 t = type_nominal(kind, ck.file, n, ck.inst, &created);
        if (created) {
            Type *ty = TYPE(t);
            ty->sym = sym;
            ty->module = ck.module;
            ty->owner = sym ? sym : ck.jobs[ck.job].sym;
        }
        if (sym) {
            prog.syms[sym].type = TID_TYPE;
            prog.syms[sym].val = VAL_OF_TYPE(t);
            prog.syms[sym].flags |= SF_PUBLISHED;
        }
        if (TYPE(t)->flags & TFL_COMPLETE)
            return t;
        if (TYPE(t)->flags & TFL_BUSY)
            cerr_node(n, "type '%s' is used before its definition is complete", type_str(t));
        busy_push(t);
        switch (kind) {
        case TY_STRUCT:
            complete_struct(t, n);
            break;
        case TY_UNION:
            complete_union(t, n);
            break;
        case TY_ENUM:
            complete_enum(t, n);
            break;
        default:
            e = eval_type(ND(n).a);
            if (e == TID_TYPE)
                cerr_node(ND(n).a, "'distinct type' is not allowed");
            runtime_component(e, ND(n).a, "the base of a distinct type");
            TYPE(t)->a = e;
            TYPE(t)->flags |= TFL_COMPLETE;
        }
        busy_pop(t);
        return t;
    }
    default:
        cerr_node(n, "expected a type");
        return 0;
    }
}
