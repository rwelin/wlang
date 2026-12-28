/* check_ct.c - compile-time execution in the checker (spec 13).
 *
 * Constant positions are checked in constant context; an expression there
 * that did not fold is lowered into an IR thunk (ir_thunk, in the
 * compile-time IR module) and run by the interpreter.  If the interpreter
 * needs a function whose body is not checked yet, the job suspends on that
 * function's job and is re-run from the start later (jobs are idempotent).
 * See checkint.h for the overall design.
 */
#include <stdio.h>
#include <string.h>
#include "checkint.h"
#include "interp.h"
#include "ir.h"

/* spec 13.5: default step limit per evaluation */
#define CT_STEPS 1000000000UL
/* spec 9.5: constant-argument requires clauses */
#define REQ_STEPS 100000UL

void ct_init(void)
{
    ir_init_ct();
    ck.interp = interp_new();
    interp_set_ct(ck.interp);
}

void ct_free(void)
{
    if (ck.interp)
        interp_free(ck.interp);
    ck.interp = 0;
    ir_free();
}

/* ---- values: equality and hashing (instantiation keys) ---- */

int val_equal(U32 a, U32 b)
{
    Val *x, *y;
    U32 i;
    if (a == b)
        return 1;
    if (!a || !b || VAL_IS_TYPE(a) || VAL_IS_TYPE(b))
        return 0;
    x = VAL(a);
    y = VAL(b);
    if (x->kind != y->kind || x->type != y->type)
        return 0;
    switch (x->kind) {
    case VK_INT: case VK_BOOL:
        return u64_eq(x->u.i, y->u.i);
    case VK_FLOAT:
        return memcmp(&x->u.f, &y->u.f, sizeof(double)) == 0;
    case VK_STRING: case VK_FOREIGN: {
        Str p = vt.strs[x->u.r.a], q = vt.strs[y->u.r.a];
        return p.len == q.len && memcmp(p.p, q.p, p.len) == 0;
    }
    case VK_ERROR: case VK_FN:
        return x->u.r.a == y->u.r.a;
    case VK_NULL: case VK_ZERO:
        return 1;
    case VK_SOME:
        return val_equal(x->u.r.a, y->u.r.a);
    case VK_UNION:
        return x->u.r.a == y->u.r.a && (x->u.r.b == y->u.r.b || val_equal(x->u.r.b, y->u.r.b));
    case VK_AGG:
        if (x->u.r.b != y->u.r.b)
            return 0;
        for (i = 0; i < x->u.r.b; i++)
            if (!val_equal(vt.list[x->u.r.a + i], vt.list[y->u.r.a + i]))
                return 0;
        return 1;
    default:
        return 0;
    }
}

static U32 mix(U32 h, U32 v)
{
    h ^= v;
    h *= 16777619UL;
    return h & 0xFFFFFFFFUL;
}

U32 val_hash(U32 v)
{
    Val *x;
    U32 h = 2166136261UL, i;
    if (!v || VAL_IS_TYPE(v))
        return mix(h, v);
    x = VAL(v);
    h = mix(mix(h, x->kind), x->type);
    switch (x->kind) {
    case VK_INT: case VK_BOOL:
        return mix(mix(h, (U32)(u64_to_ul(x->u.i) & 0xFFFFFFFFUL)), (U32)(u64_to_ul(u64_shr(x->u.i, 32)) & 0xFFFFFFFFUL));
    case VK_FLOAT: {
        unsigned char b[sizeof(double)];
        memcpy(b, &x->u.f, sizeof b);
        for (i = 0; i < sizeof b; i++)
            h = mix(h, b[i]);
        return h;
    }
    case VK_STRING: case VK_FOREIGN: {
        Str s = vt.strs[x->u.r.a];
        for (i = 0; i < s.len; i++)
            h = mix(h, (U8)s.p[i]);
        return h;
    }
    case VK_ERROR: case VK_FN:
        return mix(h, x->u.r.a);
    case VK_SOME:
        return mix(h, val_hash(x->u.r.a));
    case VK_UNION:
        return mix(mix(h, x->u.r.a), x->u.r.b ? val_hash(x->u.r.b) : 0);
    case VK_AGG:
        for (i = 0; i < x->u.r.b; i++)
            h = mix(h, val_hash(vt.list[x->u.r.a + i]));
        return h;
    default:
        return h;
    }
}

/* ---- running ---- */

static int in_pending(U32 func)
{
    U32 i;
    for (i = 0; i < ck.npending; i++)
        if (ck.pending[i] == func)
            return 1;
    return 0;
}

void ct_need_func(U32 func, U32 node)
{
    Func *fu = &prog.funcs[func];
    U32 j = fu->job;
    if (fu->flags & FN_F_CHECKED)
        return;
    if (!j && in_pending(func)) {
        /* a function literal of this job's declaration: check it now */
        check_fn_body(func);
        return;
    }
    if (!j || (fu->flags & FN_F_DEAD))
        cerr_node(node, "this compile-time evaluation needs a function that cannot be checked first");
    if (j == ck.job) {
        if (fu->sym)
            cerr_node(node, "'%s' is called at compile time while it is being checked", nm(prog.syms[fu->sym].name));
        cerr_node(node, "a function is called at compile time while it is being checked");
    }
    if (ck.jobs[j].state == JS_DONE || ck.jobs[j].state == JS_ERROR)
        silent_abort();     /* its body has errors (reported) */
    suspend_job(j);
}

U32 ct_run(U32 irf, U32 t, U32 n, const char *what)
{
    Interp *I = ck.interp;
    for (;;) {
        U32 v = 0, len;
        const char *rep;
        int rc;
        interp_set_step_limit(I, CT_STEPS);
        rc = interp_eval(I, irf, t, &v);
        if (rc == 1)
            return v;
        if (rc == 2) {
            ct_need_func(interp_need(I), n);
            continue;
        }
        rep = interp_report(I, &len);
        while (len && rep[len - 1] == '\n')
            len--;
        if (rc == 0)
            cerr_node(n, "compile-time %.*s", (int)len, rep);
        cerr_node(n, "%s: %.*s", what, (int)len, rep);
    }
}

U32 ct_value(U32 n, U32 t)
{
    U32 v = ANN_VAL(n), irf;
    if (v)
        return v;
    if (t == TID_INVALID)
        silent_abort();
    irf = ir_thunk(ck.file, ck.ann, n, t);
    return ct_run(irf, t, n, "this compile-time value cannot be used");
}

/* ---- spec 9.5: requires clauses with constant arguments ---- */

void ct_requires_pass(void)
{
}
