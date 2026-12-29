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
        cerr_at(TYPE(t)->file, prog.files[TYPE(t)->file]->toks[ast_first_tok(&prog.files[TYPE(t)->file]->ast, TYPE(t)->node)].off,
                490, "type definitions nested too deeply (more than %d levels)", (int)(sizeof busy / sizeof busy[0]));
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
    ck.const_ctx = (int)n;
    t = expr(n, 0);
    ck.const_ctx = saved;
    v = ANN_VAL(n);
    if (t != TID_TYPE)
        cerr_node(n, 401, "expected a type, found a value of type '%s'", type_str(t));
    if (!VAL_IS_TYPE(v))
        cerr_node(n, 486, "expected a type that is known at compile time");
    return VAL_TYPE_OF(v);
}

/* A type used before its definition is complete: a cycle in the
 * evaluation of types (E0309 at the name of the declaration). */
static void incomplete_cycle(U32 t, U32 node)
{
    Type *ty = TYPE(t);
    U32 s = ty->sym ? ty->sym : ty->owner;
    if (s && prog.syms[s].file)
        cerr_at(prog.syms[s].file, prog.files[prog.syms[s].file]->toks[prog.syms[s].tok].off, 309,
                "type '%s' is used before its definition is complete", type_str(t));
    cerr_node(node, 309, "type '%s' is used before its definition is complete", type_str(t));
}

void require_complete(U32 t, U32 node)
{
    Type *ty = TYPE(t);
    U32 owner;
    if (!type_is_nominal(t) || (ty->flags & TFL_COMPLETE))
        return;
    if (ty->flags & TFL_BUSY)
        incomplete_cycle(t, node);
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
            incomplete_cycle(t, node);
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
        case LAY_CYCLE: {
            /* E0419 at the type's declaration name (anonymous: keyword) */
            Type *bt = TYPE(blk);
            if (bt->file) {
                File *f = prog.files[bt->file];
                cerr_at(bt->file, bt->sym ? f->toks[prog.syms[bt->sym].tok].off : f->toks[f->ast.nodes[bt->node].tok].off,
                        419, "type '%s' contains itself by value", type_str(blk));
            }
            cerr_node(node, 419, "type '%s' contains itself by value", type_str(blk));
            break;
        }
        case LAY_TOO_BIG: {
            Type *bt = TYPE(blk);
            if (bt->file && type_is_nominal(blk)) {
                File *f = prog.files[bt->file];
                cerr_at(bt->file, f->toks[f->ast.nodes[bt->node].tok].off, 420, "type '%s' is too large",
                        type_str(blk));
            }
            cerr_node(node, 420, "type '%s' is too large", type_str(blk));
            break;
        }
            break;
        default:
            cerr_node(node, 485, "type '%s' exists only at compile time and has no layout", type_str(blk));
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
        cerr_node(node, 485, "'type' cannot be used as %s (types exist only at compile time)", what);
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
    case N_SELECT: case N_UNARY:
        return contains_poly(f, nd->a);
    case N_BINARY: case N_INDEX:
        return contains_poly(f, nd->a) || contains_poly(f, nd->b);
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

/* type.fn.no_dollar, generic.infer.pattern: checked at the declaration of
   a generic function, before any instantiation.  A function type in a
   parameter type may not declare a $ parameter (E0422) and is not a
   pattern, so a $ inside it cannot be matched (E0803 at the parameter
   type). */
static void check_fn_patterns(U32 n, U32 ptype)
{
    Node *nd;
    U32 i;
    if (!n)
        return;
    nd = &ND(n);
    switch (nd->kind) {
    case N_PTR_TYPE: case N_OPT_TYPE: case N_SLICE_TYPE: case N_PAREN:
        check_fn_patterns(nd->a, ptype);
        return;
    case N_ARRAY_TYPE:
        if (ND(strip_paren(nd->a)).kind != N_POLY && contains_poly(ck.f, nd->a))
            cerr_node(ptype, 803, "this parameter type cannot be inferred from an argument (patterns are $T, *P, ?P, []P, [N]P and type-function calls)");
        check_fn_patterns(nd->b, ptype);
        return;
    case N_CALL:
        for (i = 0; i < LLEN(nd->b); i++)
            check_fn_patterns(LAT(nd->b, i), ptype);
        return;
    case N_POLY:
        return;
    case N_FN:
        for (i = 0; i < LLEN(nd->a); i++) {
            U32 p = LAT(nd->a, i);
            if (ND(p).flags & PARAM_POLY)
                cerr_tok(ND(p).tok - 1, 422, "function types cannot have compile-time parameters ($%s)",
                         nm(TOKNAME(ND(p).a)));
        }
        if (contains_poly(ck.f, n))
            cerr_node(ptype, 803, "this parameter type cannot be inferred from an argument (patterns are $T, *P, ?P, []P, [N]P and type-function calls)");
        return;
    default:
        /* $ in any other form, e.g. as an operand of an operator */
        if (contains_poly(ck.f, n))
            cerr_node(ptype, 803, "this parameter type cannot be inferred from an argument (patterns are $T, *P, ?P, []P, [N]P and type-function calls)");
        return;
    }
}

void check_generic_patterns(U32 fn)
{
    U32 params = ND(fn).a, i;
    for (i = 0; i < LLEN(params); i++) {
        U32 p = LAT(params, i);
        /* fn.variadic.last, fn.variadic.not_ct: E0615 at the '..' */
        if ((ND(p).flags & PARAM_VARIADIC) && i + 1 != LLEN(params))
            cerr_tok(ND(p).tok + 2, 615, "only the last parameter can be variadic");
        if ((ND(p).flags & PARAM_VARIADIC) && (ND(p).flags & PARAM_POLY))
            cerr_tok(ND(p).tok + 2, 615, "a variadic parameter cannot be a compile-time parameter");
        check_fn_patterns(ND(p).b, ND(p).b);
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

/* err.detail.form: the type expression of a last result, which may be
 * written Error(D); *detail = D, or 0 for NoDetail / no detail. */
U32 eval_last_result(U32 tnode, U32 *detail)
{
    U32 sn = ck.detail_node, st = ck.detail_type, rt, d;
    ck.detail_node = strip_paren(tnode);
    ck.detail_type = 0;
    rt = eval_type(tnode);
    d = ck.detail_type;
    ck.detail_node = sn;
    ck.detail_type = st;
    if (d && d == nodetail_type(tnode))
        d = 0;
    *detail = d;
    return rt;
}

U32 fn_signature(U32 n, int for_literal)
{
    U32 params = ND(n).a, results = ND(n).b, np = LLEN(params), nr = LLEN(results), i, j;
    U32 mark = ck.nscratch, t, detail = 0;
    int flags = (ND(n).flags & FN_UNSAFE) ? TFL_UNSAFE : 0;
    (void)for_literal;
    for (i = 0; i < np; i++) {
        U32 p = LAT(params, i), pt;
        if (ND(p).flags & PARAM_POLY)
            cerr_tok(ND(p).tok - 1, 422, "function types cannot have compile-time parameters ($%s)", nm(TOKNAME(ND(p).a)));
        if (ND(p).flags & PARAM_VARIADIC) {
            if (i + 1 != np)
                cerr_tok(ND(p).tok + 2, 615, "only the last parameter can be variadic");
            flags |= TFL_VARIADIC;
        }
        for (j = 0; j < i; j++) {
            U32 q = LAT(params, j);
            if (TOKNAME(ND(q).a) == TOKNAME(ND(p).a) && TOKNAME(ND(p).a) != ck.names_blank)
                cerr_tok(ND(p).a, 305, "duplicate parameter name '%s'", nm(TOKNAME(ND(p).a)));
        }
        pt = eval_type(ND(p).b);
        if (pt == TID_TYPE && (ND(p).flags & PARAM_VARIADIC))
            cerr_tok(ND(p).tok + 2, 615, "a variadic parameter cannot have type 'type'");
        if (pt == TID_TYPE)
            cerr_tok(ND(p).a, 424, "parameter '%s' of type 'type' must be a compile-time parameter ('$%s: type')",
                      nm(TOKNAME(ND(p).a)), nm(TOKNAME(ND(p).a)));
        runtime_component(pt, ND(p).b, "a parameter type");
        push_scratch(pt);
    }
    for (i = 0; i < nr; i++) {
        U32 r = LAT(results, i), rt;
        if (ND(r).a) {
            for (j = 0; j < np; j++)
                if (TOKNAME(ND(LAT(params, j)).a) == TOKNAME(ND(r).a))
                    cerr_tok(ND(r).a, 616, "result name '%s' is also a parameter name", nm(TOKNAME(ND(r).a)));
            for (j = 0; j < i; j++)
                if (TOKNAME(ND(LAT(results, j)).a) == TOKNAME(ND(r).a))
                    cerr_tok(ND(r).a, 616, "duplicate result name '%s'", nm(TOKNAME(ND(r).a)));
        }
        rt = i + 1 == nr ? eval_last_result(ND(r).b, &detail) : eval_type(ND(r).b);
        if (rt == TID_TYPE)
            cerr_node(ND(r).b, 423, "function types cannot return 'type' (only type functions can)");
        runtime_component(rt, ND(r).b, "a result type");
        push_scratch(rt);
    }
    t = type_fn_detail(ck.scratch + mark, np, ck.scratch + mark + np, nr, flags, detail);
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
                cerr_tok(ND(fd).a, 410, "duplicate field name '%s'", nm(TOKNAME(ND(fd).a)));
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
        cerr_node(n, 413, "a union needs at least one variant");
    if (cnt > 65536)
        cerr_node(n, 418, "a union can have at most 65536 variants");
    for (i = 0; i < cnt; i++) {
        U32 v = LAT(list, i), pt = 0;
        for (j = 0; j < i; j++)
            if (TOKNAME(ND(LAT(list, j)).a) == TOKNAME(ND(v).a))
                cerr_tok(ND(v).a, 412, "duplicate variant name '%s'", nm(TOKNAME(ND(v).a)));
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
            cerr_node(ND(n).a, 414, "the backing type of an enum must be an integer type, not '%s'", type_str(bt));
    }
    if (cnt == 0)
        cerr_node(n, 413, "an enum needs at least one member");
    bits = TYPE(bt)->bits;
    sgn = (TYPE(bt)->flags & TFL_SIGNED) != 0;
    for (i = 0; i < cnt; i++) {
        U32 m = LAT(list, i);
        U64 v;
        for (j = 0; j < i; j++)
            if (TOKNAME(ND(LAT(list, j)).a) == TOKNAME(ND(m).a))
                cerr_tok(ND(m).a, 411, "duplicate enum member '%s'", nm(TOKNAME(ND(m).a)));
        if (ND(m).b) {
            U32 val;
            ck.const_ctx = (int)ND(m).b;
            expr_to(ND(m).b, bt, "enum member value");
            ck.const_ctx = saved;
            val = ANN_VAL(ND(m).b);
            if (!val)
                val = ct_value(ND(m).b, bt);
            if (!val || VAL_IS_TYPE(val) || VAL(val)->kind != VK_INT)
                cerr_node(ND(m).b, 486, "enum member value must be a constant");
            v = VAL(val)->u.i;
        } else if (i == 0) {
            v = U64_ZERO;
        } else if (vint_binop(T_PLUS, prev, U64_ONE, bits, sgn, 0, &v) != VOP_OK) {
            cerr_tok(ND(m).a, 416, "the value of enum member '%s' (previous + 1) does not fit in '%s'",
                     nm(TOKNAME(ND(m).a)), type_str(bt));
        }
        push_scratch((U32)v.hi);
        push_scratch((U32)v.lo);
        for (j = 0; j < i; j++) {
            if (ck.scratch[mark + 2 * j] == (U32)v.hi && ck.scratch[mark + 2 * j + 1] == (U32)v.lo)
                cerr_tok(ND(m).a, 417, "enum member '%s' has the same value as '%s'",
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
            cerr_node(n, 404, "'?type' is not allowed");
        runtime_component(e, nd->a, "an optional payload type");
        if (TKIND(e) == TY_OPT)
            cerr_node(n, 403, "an optional of an optional ('??T') is not allowed");
        return type_opt(e);
    case N_ARRAY_TYPE: {
        U32 ln = nd->a, v, lt;
        int saved = ck.const_ctx;
        U32 elem;
        if (ND(strip_paren(ln)).kind == N_IDENT && TOKNAME(ND(strip_paren(ln)).tok) == ck.names_blank)
            cerr_node(n, 405, "'[_]' is only allowed as the type of a composite literal");
        ck.const_ctx = (int)ln;
        lt = expr_value(ln, TID_I64);
        ck.const_ctx = saved;
        v = ANN_VAL(ln);
        if (!type_is_integer(lt))
            cerr_node(ln, 406, "array length must be an integer, not '%s'", type_str(lt));
        if (!v)
            v = ct_value(ln, lt);
        if (!v || VAL_IS_TYPE(v) || VAL(v)->kind != VK_INT)
            cerr_node(ln, 486, "array length must be known at compile time");
        if (type_is_signed(lt) && i64_is_neg(VAL(v)->u.i))
            cerr_node(ln, 408, "array length cannot be negative");
        elem = eval_type(nd->b);
        runtime_component(elem, nd->b, "an array element type");
        {
            /* type.size.max: an array type of a laid-out element type that is
               2^62 bytes or more is reported at its type expression */
            U32 at = type_array(elem, VAL(v)->u.i), blk = 0;
            if ((TYPE(elem)->flags & TFL_LAYOUT) && type_layout(at, &blk) == LAY_TOO_BIG && blk == at)
                cerr_node(n, 420, "type '%s' is too large", type_str(at));
            return at;
        }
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
            if (sym && !(prog.syms[sym].flags & SF_GLOBAL) && ck.fn) {
                /* type.name.canonical: the enclosing function's display
                 * name, '.', the constant's name */
                Buf b;
                b.p = 0;
                b.n = b.cap = 0;
                func_display(ck.fn->func, &b);
                buf_putc(&b, '.');
                buf_puts(&b, nm(prog.syms[sym].name));
                TYPE(t)->cname = intern(&prog.ctx.names, b.p, (U32)b.n);
                buf_free(&b);
            }
        } else if (sym) {
            /* a re-run of a suspended job: its symbols were renumbered */
            TYPE(t)->sym = sym;
            TYPE(t)->owner = sym;
        }
        if (sym) {
            prog.syms[sym].type = TID_TYPE;
            prog.syms[sym].val = VAL_OF_TYPE(t);
            prog.syms[sym].flags |= SF_PUBLISHED;
        }
        if (TYPE(t)->flags & TFL_COMPLETE)
            return t;
        if (TYPE(t)->flags & TFL_BUSY)
            incomplete_cycle(t, n);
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
                cerr_node(n, 421, "'distinct type' is not allowed");
            runtime_component(e, ND(n).a, "the base of a distinct type");
            TYPE(t)->a = e;
            TYPE(t)->flags |= TFL_COMPLETE;
        }
        busy_pop(t);
        return t;
    }
    default:
        cerr_node(n, 401, "expected a type");
        return 0;
    }
}
