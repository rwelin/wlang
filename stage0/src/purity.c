/* purity.c - inferred purity (spec 9.8): a backward worklist over the call
 * graph, then the check that contracts and asserts call only pure
 * functions.  Generic instantiations (stage 3) are added as further Funcs
 * with their own call edges before purity_solve runs. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "checkint.h"

void purity_solve(void)
{
    U32 n = prog.nfuncs, i, *cnt, *start, *rev, *work, nw = 0;
    cnt = (U32 *)xmalloc((n + 1) * sizeof(U32));
    start = (U32 *)xmalloc((n + 1) * sizeof(U32));
    rev = (U32 *)xmalloc((ck.nedges + 1) * sizeof(U32));
    work = (U32 *)xmalloc((n + 1) * sizeof(U32));
    memset(cnt, 0, (n + 1) * sizeof(U32));
    for (i = 0; i < ck.nedges; i++)
        cnt[ck.edges[i].callee]++;
    start[0] = 0;
    for (i = 0; i < n; i++)
        start[i + 1] = start[i] + cnt[i];
    memset(cnt, 0, (n + 1) * sizeof(U32));
    for (i = 0; i < ck.nedges; i++) {
        U32 c = ck.edges[i].callee;
        rev[start[c] + cnt[c]++] = ck.edges[i].caller;
    }
    for (i = 1; i < n; i++) {
        if (prog.funcs[i].flags & FN_F_LOCAL_IMPURE) {
            prog.funcs[i].flags |= FN_F_IMPURE;
            work[nw++] = i;
        }
    }
    while (nw > 0) {
        U32 f = work[--nw], k;
        for (k = start[f]; k < start[f + 1]; k++) {
            U32 c = rev[k];
            Func *fc = &prog.funcs[c];
            if (fc->flags & FN_F_IMPURE)
                continue;
            fc->flags |= FN_F_IMPURE;
            fc->reason = IMP_CALLS;
            fc->via = f;
            work[nw++] = c;
        }
    }
    free(cnt);
    free(start);
    free(rev);
    free(work);
}

static const char *func_name(U32 f)
{
    return prog.funcs[f].sym ? nm(prog.syms[prog.funcs[f].sym].name) : "a function literal";
}

void purity_check_sites(void)
{
    U32 i;
    for (i = 0; i < ck.npsites; i++) {
        PureSite *ps = &ck.psites[i];
        U32 g = ps->func, guard = 0;
        Func *fu;
        File *rf, *sf = prog.files[ps->file];
        const char *base;
        U32 line, col;
        char what[200];
        if (!(prog.funcs[g].flags & FN_F_IMPURE))
            continue;
        while (prog.funcs[g].reason == IMP_CALLS && guard++ < 100000)
            g = prog.funcs[g].via;
        fu = &prog.funcs[g];
        rf = prog.files[fu->rfile];
        file_linecol(rf, fu->roff, &line, &col);
        base = strrchr(rf->path, '/');
        base = base ? base + 1 : rf->path;
        switch (fu->reason) {
        case IMP_UNSAFE_FN:
            sprintf(what, "is an unsafe function");
            break;
        case IMP_UNSAFE_BLOCK:
            sprintf(what, "contains an unsafe block");
            break;
        case IMP_WRITE:
            if (fu->rname)
                sprintf(what, "writes through '%.60s'", nm(fu->rname));
            else
                sprintf(what, "writes through a reference");
            break;
        case IMP_FNVALUE:
            sprintf(what, "calls through a function value");
            break;
        case IMP_PANIC:
            sprintf(what, "calls 'panic'");
            break;
        default:
            sprintf(what, "is impure");
        }
        diag_error(sf, sf->toks[ps->tok].off,
                   "a contract or assert can only call pure functions: '%s' is impure: '%s' %s at %s:%lu:%lu",
                   ps->caller_name ? nm(ps->caller_name) : func_name(ps->func), func_name(g), what, base,
                   (unsigned long)line, (unsigned long)col);
    }
}
