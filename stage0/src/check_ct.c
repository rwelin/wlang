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
#include <stdlib.h>
#include <string.h>
#include "checkint.h"
#include "interp.h"
#include "ir.h"

/* spec 13.5: step limit per evaluation (default 10^9, --ct-steps) */
unsigned long ct_steps = 1000000000UL;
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
        cerr_node(node, 907, "this compile-time evaluation needs a function that cannot be checked first");
    if (j == ck.job) {
        if (fu->sym)
            cerr_node(node, 907, "'%s' is called at compile time while it is being checked", nm(prog.syms[fu->sym].name));
        cerr_node(node, 907, "a function is called at compile time while it is being checked");
    }
    if (ck.jobs[j].state == JS_DONE || ck.jobs[j].state == JS_ERROR)
        silent_abort();     /* its body has errors (reported) */
    ck.jobs[ck.job].evwait = j;
    ck.jobs[ck.job].evfile = ck.file;
    ck.jobs[ck.job].evoff = node_off(node);
    suspend_job(j);
}

U32 ct_run(U32 irf, U32 t, U32 n, const char *what)
{
    Interp *I = ck.interp;
    for (;;) {
        U32 v = 0, len;
        const char *rep;
        int rc;
        interp_set_step_limit(I, ct_steps);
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
        if (rc == 0) {
            const char *kind = interp_trap_kind(I);
            U32 site = interp_trap_site(I);
            if (strcmp(kind, "step limit") == 0)
                cerr_node(n, 902, "compile-time %.*s", (int)len, rep);
            if (strcmp(kind, "out of memory") == 0)
                cerr_node(n, 903, "compile-time %.*s", (int)len, rep);
            if (site && strcmp(kind, "unsupported") == 0 && strstr(interp_trap_msg(I), "foreign"))
                cerr_at(irm.sites[site].file, irm.sites[site].off, 904,
                        "a #foreign function cannot be called at compile time:\n%.*s", (int)len, rep);
            if (site && strncmp(interp_trap_msg(I), "type_id is not available", 24) == 0)
                cerr_at(irm.sites[site].file, irm.sites[site].off, 905, "compile-time %.*s", (int)len, rep);
            cerr_node(n, 901, "compile-time %.*s", (int)len, rep);
        }
        cerr_node(n, 906, "%s: %.*s", what, (int)len, rep);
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
    v = ct_run(irf, t, n, "this compile-time value cannot be used");
    /* later stages see a folded expression (unless a conversion applies:
     * the value is the converted one) */
    if (!ANN_CONV(n) && (ANN_TYPE(n) == t || !ANN_TYPE(n)))
        ANN_VAL(n) = v;
    return v;
}

/* ---- spec 9.5: requires clauses with constant arguments ----
 *
 * After checking, every direct call of a function with requires clauses
 * (prog.pcalls) is examined: a clause whose referenced parameters all have
 * comptime-known arguments at the call (a variadic parameter may be used
 * only as len(xs), and the number of variadic arguments is known) is
 * evaluated by the interpreter with the parameters bound to the argument
 * values.  false is a compile error at the call site; exceeding the step
 * limit leaves the check to run time.  Results are cached by (function,
 * clause, argument values). */

typedef struct ReqEnt {
    U32 func, clause, varlen, args, nargs, hash, next;
    int result;         /* 1 holds, 0 violated, 2 unknown */
} ReqEnt;

static ReqEnt *rents;
static U32 nrents, caprents, *rtab, rmask, *rvals, nrvals, caprvals;

static int req_lookup(U32 func, U32 clause, const U32 *vals, U32 n, U32 varlen, U32 h)
{
    U32 i, k;
    if (!rtab)
        return -1;
    for (i = rtab[h & rmask]; i; i = rents[i].next) {
        ReqEnt *e = &rents[i];
        if (e->hash != h || e->func != func || e->clause != clause || e->varlen != varlen || e->nargs != n)
            continue;
        for (k = 0; k < n; k++)
            if (rvals[e->args + k] != vals[k] && !val_equal(rvals[e->args + k], vals[k]))
                break;
        if (k == n)
            return e->result;
    }
    return -1;
}

static void req_insert(U32 func, U32 clause, const U32 *vals, U32 n, U32 varlen, U32 h, int result)
{
    ReqEnt *e;
    U32 k;
    if (!rtab || nrents * 2 > rmask) {
        free(rtab);
        rmask = rmask ? rmask * 2 + 1 : 255;
        rtab = (U32 *)xmalloc((rmask + 1) * sizeof(U32));
        memset(rtab, 0, (rmask + 1) * sizeof(U32));
        for (k = 1; k < nrents; k++) {
            rents[k].next = rtab[rents[k].hash & rmask];
            rtab[rents[k].hash & rmask] = k;
        }
    }
    if (!nrents) {
        rents = (ReqEnt *)grow_array(rents, &caprents, 64, sizeof(ReqEnt));
        nrents = 1;
    }
    if (nrents == caprents)
        rents = (ReqEnt *)grow_array(rents, &caprents, nrents + 1, sizeof(ReqEnt));
    if (nrvals + n > caprvals)
        rvals = (U32 *)grow_array(rvals, &caprvals, nrvals + n, sizeof(U32));
    e = &rents[nrents];
    e->func = func;
    e->clause = clause;
    e->varlen = varlen;
    e->args = nrvals;
    e->nargs = n;
    e->hash = h;
    e->result = result;
    for (k = 0; k < n; k++)
        rvals[nrvals++] = vals[k];
    e->next = rtab[h & rmask];
    rtab[h & rmask] = nrents++;
}

void req_note_param(U32 s)
{
    Sym *sy = &prog.syms[s];
    Func *fu;
    U32 params, i, ri = 0;
    if (!ck.fn || sy->func != ck.fn->func)
        return;
    fu = &prog.funcs[ck.fn->func];
    if (ND(fu->node).kind != N_FN)
        return;
    params = ND(fu->node).a;
    for (i = 0; i < LLEN(params); i++) {
        U32 p = LAT(params, i);
        if (ANN_KIND(p) == RK_CTPARAM)
            continue;
        if (p == sy->node) {
            if (ND(p).flags & PARAM_VARIADIC)
                ck.req_var_refs++;
            if (ri >= 30)
                ck.req_mask |= REQ_UNKNOWN;
            else
                ck.req_mask |= (U32)1 << ri;
            return;
        }
        ri++;
    }
}

/* Can some requires clause of fu be evaluated with the comptime-known
 * arguments cmask (see PendingCall)? */
static int req_possible(Func *fu, U32 cmask)
{
    U32 i;
    if (fu->nreq > 4)
        return 1;
    for (i = 0; i < fu->nreq; i++)
        if (!(fu->reqm[i] & REQ_UNKNOWN) && (fu->reqm[i] & ~cmask & ~REQ_VAR_OTHER) == 0)
            return 1;
    return 0;
}

void ct_requires_pass(void)
{
    U32 pi, *vals = 0, capvals = 0, *kvbuf = 0, capkv = 0;
    Interp *I = ck.interp;
    for (pi = 0; pi < prog.npcalls; pi++) {
        PendingCall *pc = &prog.pcalls[pi];
        Func *fu = &prog.funcs[pc->func];
        File *cf = prog.files[pc->file], *gf;
        AnnSet *cas = &prog.anns[pc->ann];
        U32 cargs, ncargs, gparams, gnp, ft, pl, nrt, nfixed, i;
        int variadic;
        if (!(fu->flags & FN_F_CHECKED) || (fu->flags & FN_F_DEAD) || !req_possible(fu, pc->cmask))
            continue;
        gf = prog.files[fu->file];
        ft = fu->type;
        pl = TYPE(ft)->a;
        nrt = LIST_LEN(pl);
        variadic = (TYPE(ft)->flags & TFL_VARIADIC) != 0;
        nfixed = variadic ? nrt - 1 : nrt;
        gparams = gf->ast.nodes[fu->node].a;
        gnp = gf->ast.extra[gparams];
        cargs = cf->ast.nodes[pc->node].b;
        ncargs = cf->ast.extra[cargs];
        if (nrt + 1 > capvals)
            vals = (U32 *)grow_array(vals, &capvals, nrt + 1, sizeof(U32));
        /* argument values by runtime parameter index */
        memset(vals, 0, (nrt + 1) * sizeof(U32));
        {
            U32 ri = 0, varlen = 0;
            for (i = 0; i < ncargs; i++) {
                U32 a = cf->ast.extra[cargs + 1 + i], p, v;
                p = gf->ast.extra[gparams + 1 + (i < gnp ? i : gnp - 1)];
                if ((fu->flags & FN_F_INST) && (gf->ast.nodes[p].flags & PARAM_POLY))
                    continue;
                if (ri >= nfixed) {
                    if (cf->ast.nodes[a].kind == N_SPREAD)
                        varlen = U32_MAX;
                    else if (varlen != U32_MAX)
                        varlen++;
                    continue;
                }
                v = cas->val[a - cas->lo];
                if (v && cas->conv[a - cas->lo]) {
                    if (cas->conv[a - cas->lo] == CONV_WRAP)
                        v = val_simple(VK_SOME, LIST_AT(pl, ri), v, 0);
                    else
                        v = 0;
                }
                vals[ri++] = v;
            }
            /* the clauses */
            {
            U32 cl = gf->ast.extra[gf->ast.nodes[fu->node].c], ck2;
            AnnSet *fas = &prog.anns[fu->ann];
            for (ck2 = 0; ck2 < gf->ast.extra[cl]; ck2++) {
                U32 c = gf->ast.extra[cl + 1 + ck2], h, irf, v = 0, j, n, vl = U32_MAX, mask;
                int r, rc;
                if (!fas->kind[c - fas->lo])
                    continue;   /* ensures, audit, or not analysed */
                mask = fas->ref[c - fas->lo];
                if (mask & REQ_UNKNOWN)
                    continue;
                for (j = 0; j < nfixed; j++)
                    if (((mask >> j) & 1) && !vals[j])
                        break;
                if (j < nfixed)
                    continue;
                if (variadic && ((mask >> nfixed) & 1)) {
                    if ((mask & REQ_VAR_OTHER) || varlen == U32_MAX)
                        continue;
                    vl = varlen;
                }
                /* key: the used argument values */
                n = 0;
                h = mix(mix(mix(2166136261UL, pc->func), c), vl);
                for (j = 0; j < nfixed; j++) {
                    U32 x = ((mask >> j) & 1) ? vals[j] : 0;
                    h = mix(h, val_hash(x));
                }
                {
                    U32 *kv;
                    if (nfixed + 1 > capkv)
                        kvbuf = (U32 *)grow_array(kvbuf, &capkv, nfixed + 1, sizeof(U32));
                    kv = kvbuf;
                    for (j = 0; j < nfixed; j++)
                        kv[j] = ((mask >> j) & 1) ? vals[j] : 0;
                    n = nfixed;
                    r = req_lookup(pc->func, c, kv, n, vl, h);
                    if (r < 0) {
                        U32 len;
                        const char *rep;
                        irf = ir_clause_thunk(pc->func, c, kv, vl);
                        interp_set_step_limit(I, REQ_STEPS);
                        rc = interp_eval(I, irf, TID_BOOL, &v);
                        if (rc == 1)
                            r = !u64_is_zero(VAL(v)->u.i);
                        else {
                            r = 2;
                            rep = interp_report(I, &len);
                            /* a clause that traps or exceeds limit.ct.clause is
                             * left to the run-time check (spec 9.5) */
                            (void)rep;
                            (void)len;
                        }
                        req_insert(pc->func, c, kv, n, vl, h, r);
                    }
                }
                if (r == 0) {
                    const char *tp;
                    U32 tl;
                    Buf b;
                    b.p = 0;
                    b.n = b.cap = 0;
                    if (fu->flags & FN_F_INST)
                        inst_name(fu->inst, &b);
                    else if (fu->sym)
                        buf_puts(&b, nm(prog.syms[fu->sym].name));
                    else
                        buf_puts(&b, "the function");
                    buf_putc(&b, 0);
                    ir_expr_text(gf, gf->ast.nodes[c].a, &tp, &tl);
                    diag_error(cf, cf->toks[ast_first_tok(&cf->ast, pc->node)].off, 608,
                               "this call to '%s' violates its requirement '%.*s' (spec 9.5: the arguments are known at compile time)",
                               b.p, (int)tl, tp);
                    buf_free(&b);
                }
            }
            }
        }
    }
    free(vals);
    free(kvbuf);
    free(rents);
    free(rtab);
    free(rvals);
    rents = 0;
    rtab = rvals = 0;
    nrents = caprents = rmask = nrvals = caprvals = 0;
}
