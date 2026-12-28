/* check_decl.c - constant declarations (module scope: JOB_DECL; block scope:
 * inline), tests. */
#include <stdio.h>
#include <string.h>
#include "checkint.h"

/* Spec 6.2: a constant's type may not contain a pointer, slice, any or
 * rawptr (string is allowed). */
int const_type_bad(U32 t, int depth)
{
    Type *ty = TYPE(t);
    U32 i;
    if (depth > 64)
        return 0;
    switch (ty->kind) {
    case TY_PTR: case TY_SLICE: case TY_ANY: case TY_RAWPTR:
        return 1;
    case TY_ARRAY: case TY_OPT: case TY_DISTINCT:
        return const_type_bad(ty->a, depth + 1);
    case TY_STRUCT: case TY_UNION:
        for (i = 0; i < ty->b; i++)
            if (tt.fields[ty->a + i].type && const_type_bad(tt.fields[ty->a + i].type, depth + 1))
                return 1;
        return 0;
    default:
        return 0;
    }
}

static int is_nominal_expr(U32 n)
{
    int k = ND(n).kind;
    return k == N_STRUCT || k == N_ENUM || k == N_UNION || k == N_DISTINCT;
}

/* Type and value of a general constant initialiser v (declared type node
 * tnode or 0).  Sets *type / *val; reports errors. */
static void const_value(U32 sym, U32 tnode, U32 v, U32 *type, U32 *val)
{
    U32 t, x;
    int saved = ck.const_ctx;
    ck.const_ctx = (int)v;
    if (tnode) {
        U32 want = eval_type(tnode);
        t = expr_value(v, want);
        coerce(v, t, want, "the constant initialiser");
        x = ANN_VAL(v);
        if (x && ANN_CONV(v) == CONV_WRAP)
            x = val_simple(VK_SOME, want, x, 0);
        t = want;
    } else {
        t = expr_value(v, 0);
        x = ANN_VAL(v);
    }
    ck.const_ctx = saved;
    if (t == TID_VOID)
        cerr_node(v, 463, "the initialiser of constant '%s' does not produce a value", nm(prog.syms[sym].name));
    if (t != TID_TYPE)
        require_complete(type_base(t), v);
    if (const_type_bad(t, 0))
        cerr_tok(prog.syms[sym].tok, 327, "constant '%s' cannot have type '%s' (constants cannot contain pointers, slices, 'any' or 'rawptr')",
                  nm(prog.syms[sym].name), type_str(t));
    if (!x)
        x = ct_value(v, t);
    *type = t;
    *val = x;
}

/* Module-scope constant (JOB_DECL). */
void run_decl(U32 s)
{
    Sym *sy = &prog.syms[s];
    U32 node = sy->node, tnode = ND(node).b, v = ND(node).c, vs = strip_paren(v), t, val;
    switch (ND(vs).kind) {
    case N_ERROR_DECL:
        if (tnode)
            cerr_node(vs, 325, "an error declaration cannot have a type annotation");
        if (vs != v)
            cerr_node(vs, 325, "'error \"...\"' must be the entire value of the declaration");
        if (ck.f->strs[ND(vs).a].len == 0)
            cerr_tok(ND(vs).tok + 1, 326, "an error message cannot be empty");
        sy->type = TID_ERROR;
        sy->val = val_simple(VK_ERROR, TID_ERROR, s, 0);
        ann_set(vs, TID_ERROR, sy->val);
        return;
    case N_FN:
        if (ND(vs).flags & FN_TYPE)
            break;
        if (fn_is_generic(vs) || fn_is_typefn(vs)) {
            if (tnode)
                cerr_tok(ND(node).a, 809, "a generic function or type function cannot have a declared type");
            check_generic_patterns(vs);
            sy->flags |= fn_is_typefn(vs) ? SF_TYPEFN : SF_GENERIC;
            sy->type = 0;
            sy->val = 0;
            return;
        }
        t = fn_signature(vs, 1);
        if (tnode) {
            U32 want = eval_type(tnode);
            if (want != t)
                cerr_node(v, 450, "cannot use a function of type '%s' as '%s'", type_str(t), type_str(want));
        }
        {
            U32 func = new_func(vs, s, t);
            sy = &prog.syms[s];
            sy->type = t;
            sy->val = val_simple(VK_FN, t, func, 0);
            ANN_REF(vs) = func;
            ann_set(vs, t, sy->val);
            if (ck.npending == ck.cappending)
                ck.pending = (U32 *)grow_array(ck.pending, &ck.cappending, ck.npending + 1, sizeof(U32));
            ck.pending[ck.npending++] = func;
        }
        return;
    default:
        if (is_nominal_expr(vs)) {
            if (tnode) {
                U32 want = eval_type(tnode);
                if (want != TID_TYPE)
                    cerr_node(v, 450, "a type declaration can only have the declared type 'type'");
            }
            t = type_expr(vs, s);
            sy = &prog.syms[s];
            sy->type = TID_TYPE;
            sy->val = VAL_OF_TYPE(t);
            ann_set(vs, TID_TYPE, sy->val);
            if (vs != v)
                ann_set(v, TID_TYPE, sy->val);
            return;
        }
    }
    const_value(s, tnode, v, &t, &val);
    sy = &prog.syms[s];
    sy->type = t;
    sy->val = val;
}

/* Block-scope constant (spec 6.2, 6.3: visible from the start of its own
 * declaration, so local functions can recurse). */
void check_local_const(U32 n)
{
    U32 name = TOKNAME(ND(n).a), tnode = ND(n).b, v = ND(n).c, vs = strip_paren(v), s, t, val;
    s = sym_new(SK_CONST, name, ND(n).a, n, 0);
    prog.syms[s].state = SS_RUNNING;
    ANN_REF(n) = s;
    switch (ND(vs).kind) {
    case N_IMPORT:
        cerr_node(vs, 316, "imports are only allowed at module scope");
        return;
    case N_ERROR_DECL:
        cerr_node(vs, 325, "error declarations are only allowed at module scope");
        return;
    case N_FN:
        if (ND(vs).flags & FN_TYPE)
            break;
        declare_local(s);
        if (fn_is_generic(vs) || fn_is_typefn(vs)) {
            local_generic_note(vs);
            if (tnode)
                cerr_tok(ND(n).a, 809, "a generic function or type function cannot have a declared type");
            check_generic_patterns(vs);
            prog.syms[s].flags |= fn_is_typefn(vs) ? SF_TYPEFN : SF_GENERIC;
            prog.syms[s].state = SS_DONE;
            return;
        }
        if (tnode) {
            U32 want = eval_type(tnode), st = fn_signature(vs, 1);
            if (want != st)
                cerr_node(v, 450, "cannot use a function of type '%s' as '%s'", type_str(st), type_str(want));
        }
        check_fn_literal(vs, s);
        return;
    default:
        if (is_nominal_expr(vs)) {
            declare_local(s);
            t = type_expr(vs, s);
            prog.syms[s].type = TID_TYPE;
            prog.syms[s].val = VAL_OF_TYPE(t);
            prog.syms[s].state = SS_DONE;
            ann_set(vs, TID_TYPE, prog.syms[s].val);
            return;
        }
    }
    declare_local(s);
    const_value(s, tnode, v, &t, &val);
    prog.syms[s].type = t;
    prog.syms[s].val = val;
    prog.syms[s].state = SS_DONE;
}

/* A test block (JOB_TEST). */
void run_test(U32 s)
{
    Sym *sy = &prog.syms[s];
    U32 node = sy->node, p = ND(node).b, t, func;
    if (p) {
        U32 sys = mod_lookup(prog.core_module, ck.names_system), pt, want;
        if (!sys)
            cerr_node(p, 5, "a test parameter needs 'System' from std/core");
        need_sym(sys, p);
        if (ND(p).flags & (PARAM_POLY | PARAM_VARIADIC))
            cerr_node(p, 5, "a test parameter must be 'name: *System'");
        pt = eval_type(ND(p).b);
        want = type_ptr(VAL_TYPE_OF(prog.syms[sys].val));
        if (pt != want)
            cerr_node(p, 5, "a test parameter must have type '*System', not '%s'", type_str(pt));
        t = type_fn(&pt, 1, 0, 0, 0);
    } else {
        t = type_fn(0, 0, 0, 0, 0);
    }
    func = new_func(node, s, t);
    sy = &prog.syms[s];
    sy->type = t;
    sy->func = func;
    ck.jobs[ck.job].func = func;
    prog.funcs[func].job = ck.job;
    check_fn_body(func);
}
