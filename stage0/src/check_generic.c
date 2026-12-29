/* check_generic.c - generic functions and type functions (spec 12).
 *
 * A call of a generic function binds its `$` variables (explicit `$X: T`
 * parameters from the arguments' compile-time values, inferred `$T` by
 * matching argument types against the parameter type patterns, spec 12.2)
 * and computes the instance's signature.  Parameter types, results and the
 * compile-time-only requires clauses are evaluated in *generic context*:
 * the generic's file and module, with only the bound `$` names visible
 * (Checker.gmode, gsyms[gbase .. gtop)), annotating a per-generic scratch
 * annotation set (GSig) that covers the signature nodes.
 *
 * Instantiations (prog.insts) are cached by (generic N_FN, argument
 * values).  A new one gets a Func (FN_F_INST) whose type has only the
 * runtime parameters, its own annotation set covering the whole N_FN
 * subtree, and a JOB_INST that checks the body.  They are persistent: an
 * abort of the creating job keeps them (keep_* marks, see check.c run_job).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "checkint.h"
#include "ir.h"

/* per-generic signature scratch */
typedef struct GSig {
    U32 file, node, ann, sig_end;
    int busy;
} GSig;

static GSig *gsigs;
static U32 ngsigs, capgsigs;
static U32 *gstab, gsmask;

/* one binding: a `$` name and its value (a type value or a constant) */
static U32 *bnames, *bvals, nbind, capbind, capbvals;
/* runtime parameter types of the call being checked */
static U32 *rtypes, nrtypes, caprtypes;
/* the caller's argument nodes (a stack: nested calls push above) */
static U32 *cargs, ncargs, capcargs;
/* signature scratch sets in use (reset when a job aborts) */
static U32 *busy, nbusy, capbusy;

/* After an aborted job: no signature is being evaluated any more. */
void generic_reset(void)
{
    U32 i;
    for (i = 0; i < nbusy; i++)
        gsigs[busy[i]].busy = 0;
    nbusy = 0;
    nbind = nrtypes = ncargs = 0;
}

void generic_free(void)
{
    U32 i;
    (void)i;
    free(gsigs);
    free(gstab);
    free(bnames);
    free(bvals);
    free(rtypes);
    free(cargs);
    free(busy);
    cargs = busy = 0;
    ncargs = capcargs = nbusy = capbusy = 0;
    gsigs = 0;
    gstab = 0;
    bnames = bvals = rtypes = 0;
    ngsigs = capgsigs = gsmask = nbind = capbind = capbvals = nrtypes = caprtypes = 0;
}

static U32 hpair(U32 a, U32 b)
{
    U32 h = 2166136261UL;
    h = ((h ^ a) * 16777619UL) & 0xFFFFFFFFUL;
    h = ((h ^ b) * 16777619UL) & 0xFFFFFFFFUL;
    return h;
}

/* ---- generic context ---- */

typedef struct GSave {
    U32 file, module, ann, gbase, gtop, gcall_file, gcall_off, gfile, gnode;
    File *f;
    Node *nodes;
    Token *toks;
    FnCtx *fn;
    int gmode, const_ctx, pure, in_ensures, in_old;
} GSave;

static U32 g_site_file, g_site_off, g_fnode;

static void g_enter(GSave *s, U32 file, U32 ann, U32 base)
{
    File *f = prog.files[file];
    s->gcall_file = ck.gcall_file;
    s->gcall_off = ck.gcall_off;
    s->gfile = ck.gfile;
    s->gnode = ck.gnode;
    ck.gcall_file = g_site_file;
    ck.gcall_off = g_site_off;
    ck.gfile = file;
    ck.gnode = g_fnode;
    s->file = ck.file;
    s->module = ck.module;
    s->ann = ck.ann;
    s->gbase = ck.gbase;
    s->gtop = ck.gtop;
    s->f = ck.f;
    s->nodes = ck.nodes;
    s->toks = ck.toks;
    s->fn = ck.fn;
    s->gmode = ck.gmode;
    s->const_ctx = ck.const_ctx;
    s->pure = ck.pure;
    s->in_ensures = ck.in_ensures;
    s->in_old = ck.in_old;
    ck.file = file;
    ck.f = f;
    ck.nodes = f->ast.nodes;
    ck.toks = f->toks;
    ck.module = prog.file_module[file];
    ann_enter(ann);
    ck.gmode = 1;
    ck.gbase = base;
    ck.gtop = ck.ngs;
    ck.fn = 0;
    ck.const_ctx = 1;
    ck.pure = PURE_NONE;
    ck.in_ensures = ck.in_old = 0;
}

static void g_leave(GSave *s)
{
    ck.gcall_file = s->gcall_file;
    ck.gcall_off = s->gcall_off;
    ck.gfile = s->gfile;
    ck.gnode = s->gnode;
    ck.file = s->file;
    ck.module = s->module;
    ann_enter(s->ann);
    ck.gbase = s->gbase;
    ck.gtop = s->gtop;
    ck.f = s->f;
    ck.nodes = s->nodes;
    ck.toks = s->toks;
    ck.fn = s->fn;
    ck.gmode = s->gmode;
    ck.const_ctx = s->const_ctx;
    ck.pure = s->pure;
    ck.in_ensures = s->in_ensures;
    ck.in_old = s->in_old;
}

U32 gscope_find(U32 name)
{
    U32 i;
    for (i = ck.gtop; i > ck.gbase; i--)
        if (prog.syms[ck.gsyms[i - 1]].name == name)
            return ck.gsyms[i - 1];
    return 0;
}

/* The scratch annotation set of the signature of generic (file, node). */
static GSig *gsig_of(U32 file, U32 fnode)
{
    U32 i;
    GSig *g;
    if ((ngsigs + 1) * 2 > gsmask) {
        U32 *old = gstab, om = gsmask, k;
        gsmask = gsmask ? gsmask * 2 + 1 : 63;
        gstab = (U32 *)xmalloc((gsmask + 1) * sizeof(U32));
        memset(gstab, 0, (gsmask + 1) * sizeof(U32));
        for (k = 0; old && k <= om; k++)
            if (old[k]) {
                U32 j = hpair(gsigs[old[k] - 1].file, gsigs[old[k] - 1].node) & gsmask;
                while (gstab[j])
                    j = (j + 1) & gsmask;
                gstab[j] = old[k];
            }
        free(old);
    }
    i = hpair(file, fnode) & gsmask;
    while (gstab[i]) {
        g = &gsigs[gstab[i] - 1];
        if (g->file == file && g->node == fnode)
            return g;
        i = (i + 1) & gsmask;
    }
    if (ngsigs == capgsigs)
        gsigs = (GSig *)grow_array(gsigs, &capgsigs, ngsigs + 1, sizeof(GSig));
    g = &gsigs[ngsigs++];
    gstab[i] = ngsigs;
    g->file = file;
    g->node = fnode;
    g->busy = 0;
    {
        Ast *a = &prog.files[file]->ast;
        Node *nd = &a->nodes[fnode];
        U32 first = a->extra[nd->c + 2], end = first, k, l;
        l = nd->a;
        for (k = 0; k < a->extra[l]; k++)
            if (a->extra[l + 1 + k] > end)
                end = a->extra[l + 1 + k];
        l = nd->b;
        for (k = 0; k < a->extra[l]; k++)
            if (a->extra[l + 1 + k] > end)
                end = a->extra[l + 1 + k];
        l = a->extra[nd->c];
        for (k = 0; k < a->extra[l]; k++)
            if (a->extra[l + 1 + k] > end)
                end = a->extra[l + 1 + k];
        g->sig_end = end;
        g->ann = ann_new(file, first, end - first + 1);
    }
    return g;
}

/* ---- bindings ---- */

static void bind(U32 name, U32 type, U32 val, U32 tok)
{
    U32 s = sym_new(SK_CONST, name, tok, 0, type);
    prog.syms[s].val = val;
    prog.syms[s].state = SS_DONE;
    if (ck.ngs == ck.capgs)
        ck.gsyms = (U32 *)grow_array(ck.gsyms, &ck.capgs, ck.ngs + 1, sizeof(U32));
    ck.gsyms[ck.ngs++] = s;
    ck.gtop = ck.ngs;
    if (nbind == capbind) {
        bnames = (U32 *)grow_array(bnames, &capbind, nbind + 1, sizeof(U32));
        bvals = (U32 *)grow_array(bvals, &capbvals, nbind + 1, sizeof(U32));
    }
    bnames[nbind] = name;
    bvals[nbind] = val;
    nbind++;
}

/* Does type pattern n (generic context) contain a `$` variable that is not
 * bound yet? */
static int unbound(U32 n)
{
    Node *nd;
    U32 i;
    if (!n)
        return 0;
    nd = &ND(n);
    switch (nd->kind) {
    case N_POLY:
        return !gscope_find(TOKNAME(nd->a));
    case N_PTR_TYPE: case N_OPT_TYPE: case N_SLICE_TYPE: case N_PAREN: case N_DISTINCT: case N_SELECT:
        return unbound(nd->a);
    case N_ARRAY_TYPE:
        return unbound(nd->a) || unbound(nd->b);
    case N_CALL:
        if (unbound(nd->a))
            return 1;
        for (i = 0; i < LLEN(nd->b); i++)
            if (unbound(LAT(nd->b, i)))
                return 1;
        return 0;
    case N_FN:
        for (i = 0; i < LLEN(nd->a); i++)
            if (unbound(ND(LAT(nd->a, i)).b))
                return 1;
        for (i = 0; i < LLEN(nd->b); i++)
            if (unbound(ND(LAT(nd->b, i)).b))
                return 1;
        return 0;
    default:
        return 0;
    }
}

/* Where to report a failed match: the argument in the caller's file. */
static U32 m_file, m_off, m_arg, m_ptype;
static const char *m_gname;

static void mismatch_code(U32 at, int code)
{
    char have[200];
    if (!at)
        cerr_at(m_file, m_off, code, "argument %lu of the call to '%s' does not match its parameter type",
                (unsigned long)m_arg + 1, m_gname);
    sprintf(have, "%.190s", type_str(at));
    cerr_at(m_file, m_off, code, "argument %lu of the call to '%s' has type '%s', which does not match its parameter type",
            (unsigned long)m_arg + 1, m_gname, have);
}

static void mismatch(U32 at)
{
    mismatch_code(at, 804);
}

/* Does type pattern n contain a `$`? */
static int has_dollar(U32 n)
{
    U32 i;
    n = strip_paren(n);
    switch (ND(n).kind) {
    case N_POLY:
        return 1;
    case N_PTR_TYPE: case N_OPT_TYPE: case N_SLICE_TYPE:
        return has_dollar(ND(n).a);
    case N_ARRAY_TYPE:
        return has_dollar(ND(n).a) || has_dollar(ND(n).b);
    case N_CALL:
        for (i = 0; i < LLEN(ND(n).b); i++)
            if (has_dollar(LAT(ND(n).b, i)))
                return 1;
        return 0;
    default:
        return 0;
    }
}

/* The type function symbol a pattern F(...) calls (generic context). */
static U32 typefn_of(U32 callee)
{
    U32 s = 0;
    callee = strip_paren(callee);
    if (ND(callee).kind == N_IDENT)
        s = lookup_ident(callee, TOKNAME(ND(callee).tok));
    else if (ND(callee).kind == N_SELECT)
        s = resolve_select_sym(callee);
    if (s && prog.syms[s].kind == SK_CONST && (prog.syms[s].flags & SF_TYPEFN))
        return s;
    return 0;
}

static U32 generic_node(U32 s, U32 *file)
{
    Sym *sy = &prog.syms[s];
    File *f = prog.files[sy->file];
    U32 v = f->ast.nodes[sy->node].c;
    while (f->ast.nodes[v].kind == N_PAREN)
        v = f->ast.nodes[v].a;
    *file = sy->file;
    return v;
}

static void match_value(U32 pn, U32 v)
{
    pn = strip_paren(pn);
    if (ND(pn).kind == N_POLY) {
        U32 s = gscope_find(TOKNAME(ND(pn).a));
        if (!s) {
            bind(TOKNAME(ND(pn).a), VAL_IS_TYPE(v) ? TID_TYPE : VAL(v)->type, v, ND(pn).a);
            return;
        }
        if (!val_equal(prog.syms[s].val, v))
            mismatch_code(0, 805);
        return;
    }
    {
        U32 t = expr_value(pn, VAL_IS_TYPE(v) ? 0 : VAL(v)->type), x = ct_value(pn, t);
        if (!val_equal(x, v))
            mismatch(0);
    }
}

/* Matches type pattern pn (generic context) against type a (spec 12.2). */
static void match(U32 pn, U32 a)
{
    Node *nd;
    pn = strip_paren(pn);
    nd = &ND(pn);
    if (!unbound(pn)) {
        /* a `$T` already bound by an earlier parameter binds it again
         * (generic.infer.twice, E0805) */
        if (eval_type(pn) != a)
            mismatch_code(a, has_dollar(pn) ? 805 : 804);
        return;
    }
    switch (nd->kind) {
    case N_POLY: {
        U32 s = gscope_find(TOKNAME(nd->a));
        if (!s) {
            if (a == TID_VOID || TKIND(a) == TY_TUPLE)
                mismatch(a);
            bind(TOKNAME(nd->a), TID_TYPE, VAL_OF_TYPE(a), nd->a);
        } else if (prog.syms[s].val != VAL_OF_TYPE(a)) {
            mismatch_code(a, 805);
        }
        return;
    }
    case N_PTR_TYPE:
        if (TKIND(a) != TY_PTR)
            mismatch(a);
        match(nd->a, TYPE(a)->a);
        return;
    case N_OPT_TYPE:
        if (TKIND(a) != TY_OPT)
            mismatch(a);
        match(nd->a, TYPE(a)->a);
        return;
    case N_SLICE_TYPE:
        if (TKIND(a) != TY_SLICE)
            mismatch(a);
        match(nd->a, TYPE(a)->a);
        return;
    case N_ARRAY_TYPE:
        if (TKIND(a) != TY_ARRAY)
            mismatch(a);
        match_value(nd->a, val_int(TID_I64, TYPE(a)->len));
        match(nd->b, TYPE(a)->a);
        return;
    case N_CALL: {
        U32 fs = typefn_of(nd->a), gf, gn, in, i;
        Inst *ip;
        if (!fs)
            break;
        need_sym(fs, pn);
        gn = generic_node(fs, &gf);
        in = type_is_nominal(a) ? TYPE(a)->name_inst : 0;
        if (!in)
            mismatch(a);
        ip = &prog.insts[in];
        if (ip->file != gf || ip->node != gn || ip->nargs != LLEN(nd->b))
            mismatch(a);
        for (i = 0; i < LLEN(nd->b); i++) {
            U32 v = prog.iargs[prog.insts[in].args + i];
            if (VAL_IS_TYPE(v))
                match(LAT(nd->b, i), VAL_TYPE_OF(v));
            else
                match_value(LAT(nd->b, i), v);
        }
        return;
    }
    default:
        break;
    }
    (void)pn;
    cerr_node(m_ptype, 803, "this parameter type cannot be inferred from an argument (patterns are $T, *P, ?P, []P, [N]P and type-function calls)");
}

/* ---- instantiation cache ---- */

static U32 inst_hash(U32 file, U32 node, const U32 *vals, U32 n)
{
    U32 h = hpair(file, node), i;
    for (i = 0; i < n; i++)
        h = ((h ^ val_hash(vals[i])) * 16777619UL) & 0xFFFFFFFFUL;
    return h;
}

static U32 inst_find(U32 file, U32 node, const U32 *vals, U32 n, U32 h)
{
    U32 i, k;
    if (!prog.itab)
        return 0;
    for (i = prog.itab[h & prog.itmask]; i; i = prog.insts[i].next) {
        Inst *in = &prog.insts[i];
        if (in->hash != h || in->file != file || in->node != node || in->nargs != n)
            continue;
        for (k = 0; k < n; k++)
            if (!val_equal(prog.iargs[in->args + k], vals[k]))
                break;
        if (k == n)
            return i;
    }
    return 0;
}

static void itab_insert(U32 id)
{
    if (!prog.itab || prog.ninsts * 2 > prog.itmask) {
        U32 k;
        free(prog.itab);
        prog.itmask = prog.itmask ? prog.itmask * 2 + 1 : 255;
        prog.itab = (U32 *)xmalloc((prog.itmask + 1) * sizeof(U32));
        memset(prog.itab, 0, (prog.itmask + 1) * sizeof(U32));
        for (k = 1; k < prog.ninsts; k++) {
            if (k == id)
                continue;
            prog.insts[k].next = prog.itab[prog.insts[k].hash & prog.itmask];
            prog.itab[prog.insts[k].hash & prog.itmask] = k;
        }
    }
    prog.insts[id].next = prog.itab[prog.insts[id].hash & prog.itmask];
    prog.itab[prog.insts[id].hash & prog.itmask] = id;
}

void inst_name(U32 inst, Buf *out)
{
    Inst *in = &prog.insts[inst];
    U32 i;
    if (in->sym)
        sym_canonical(in->sym, out);
    else {
        buf_puts(out, module_display(in->module));
        buf_putc(out, '.');
        buf_puts(out, nm(in->name));
    }
    buf_putc(out, '(');
    for (i = 0; i < in->nargs; i++) {
        if (i)
            buf_puts(out, ", ");
        canon_val(out, prog.iargs[in->args + i]);
    }
    buf_putc(out, ')');
}

/* Does expression n (generic file) mention one of the runtime parameter
 * names of generic g? */
static int mentions_runtime(U32 n, U32 params)
{
    Node *nd;
    U32 i;
    if (!n)
        return 0;
    nd = &ND(n);
    if (nd->kind == N_IDENT) {
        for (i = 0; i < LLEN(params); i++) {
            U32 p = LAT(params, i);
            if (!(ND(p).flags & PARAM_POLY) && TOKNAME(ND(p).a) == TOKNAME(nd->tok))
                return 1;
        }
        return 0;
    }
    /* conservative walk over the children that are nodes */
    switch (nd->kind) {
    case N_UNARY: case N_PAREN: case N_DEREF:
        return mentions_runtime(nd->a, params);
    case N_BINARY: case N_INDEX:
        return mentions_runtime(nd->a, params) || mentions_runtime(nd->b, params);
    case N_SELECT:
        return mentions_runtime(nd->a, params);
    case N_CALL:
        if (mentions_runtime(nd->a, params))
            return 1;
        for (i = 0; i < LLEN(nd->b); i++)
            if (mentions_runtime(LAT(nd->b, i), params))
                return 1;
        return 0;
    case N_INT: case N_FLOAT: case N_CHAR: case N_STRING: case N_TRUE: case N_FALSE: case N_NONE:
    case N_IMPLICIT_SEL: case N_POLY:
        return 0;
    default:
        return 1;   /* unknown shape: treat as a runtime clause */
    }
}

/* ---- calls ---- */

U32 check_generic_call(U32 n, U32 s, U32 want)
{
    U32 callee = ND(n).a, args = ND(n).b, nargs = LLEN(args), gfile, gnode, params, np, i, ai = 0;
    U32 coff, base = ck.ngs, bmark = nbind, rmark = nrtypes, amark = ncargs, cfile = ck.file, nr, results, cl, inst, h, func;
    int typefn = (prog.syms[s].flags & SF_TYPEFN) != 0, variadic = 0;
    char ctx[200], gname[100];
    GSave sv;
    GSig *g;
    U32 sig_types[64], detail = 0;
    int last_spread;
    (void)want;
    gnode = generic_node(s, &gfile);
    sprintf(gname, "%.90s", nm(prog.syms[s].name));
    m_gname = gname;
    g = gsig_of(gfile, gnode);
    if (g->busy)
        cerr_node(n, 812, "'%s' is instantiated while its own signature is evaluated", gname);
    g->busy = 1;
    if (nbusy == capbusy)
        busy = (U32 *)grow_array(busy, &capbusy, nbusy + 1, sizeof(U32));
    busy[nbusy++] = (U32)(g - gsigs);
    if (ncargs + nargs > capcargs)
        cargs = (U32 *)grow_array(cargs, &capcargs, ncargs + nargs, sizeof(U32));
    for (i = 0; i < nargs; i++)
        cargs[ncargs++] = LAT(args, i);
#define CARG(k) (cargs[amark + (k)])
#define G_ENTER() (g_site_file = cfile, g_site_off = coff, g_fnode = gnode, g_enter(&sv, gfile, g->ann, base))

    {
        AnnSet *a = &prog.anns[g->ann];
        memset(a->type, 0, a->n * 3 * sizeof(U32));
        memset(a->kind, 0, a->n * 2);
    }
    for (i = 0; i < nargs; i++)
        if (ND(CARG(i)).kind == N_SPREAD && i + 1 != nargs)
            cerr_node(CARG(i), 481, "a spread must be the last argument");
    /* the argument nodes belong to the caller's file: classify them here,
       before G_ENTER switches the node table to the generic's file */
    last_spread = nargs > 0 && ND(CARG(nargs - 1)).kind == N_SPREAD;

    coff = node_off(n);
    G_ENTER();
    params = ND(gnode).a;
    np = LLEN(params);
    for (i = 0; i < np; i++) {
        U32 p = LAT(params, i), tn = ND(p).b, pt, a, aoff;
        int flags = ND(p).flags;
        if (flags & PARAM_VARIADIC) {
            U32 k = nargs > ai ? nargs - ai : 0, j;
            variadic = 1;
            g_leave(&sv);
            if (k == 1 && ND(CARG(ai)).kind == N_SPREAD) {
                U32 sp = CARG(ai), st;
                aoff = node_off(sp);
                st = expr_value(ND(sp).a, 0);
                if (TKIND(st) != TY_SLICE)
                    cerr_node(sp, 481, "a spread argument must be a slice, not '%s'", type_str(st));
                ann_set(sp, st, 0);
                G_ENTER();
                m_file = cfile;
                m_off = aoff;
                m_arg = ai;
                m_gname = gname;
                m_ptype = tn;
                match(tn, TYPE(st)->a);
                pt = eval_type(tn);
                if (TYPE(st)->a != pt) {
                    g_leave(&sv);
                    cerr_node(sp, 481, "cannot spread a '%s' as '..%s'", type_str(st), type_str(pt));
                }
                ai++;
            } else {
                for (j = 0; j < k; j++) {
                    a = CARG(ai);
                    if (ND(a).kind == N_SPREAD)
                        cerr_node(a, 481, "a spread must be the only argument for the variadic parameter");
                    G_ENTER();
                    if (unbound(tn)) {
                        U32 at;
                        g_leave(&sv);
                        aoff = node_off(a);
                        at = expr_value(a, 0);
                        G_ENTER();
                        m_file = cfile;
                        m_off = aoff;
                        m_arg = ai;
                        m_gname = gname;
                        m_ptype = tn;
                        match(tn, at);
                        pt = eval_type(tn);
                        g_leave(&sv);
                        coerce(a, at, pt, "a variadic argument");
                    } else {
                        pt = eval_type(tn);
                        g_leave(&sv);
                        if (pt == TID_ANY) {
                            check_any_arg(a);
                        } else {
                            arg_ctx(ctx, ai, callee);
                            expr_to(a, pt, ctx);
                        }
                    }
                    ai++;
                }
                G_ENTER();
                if (unbound(tn)) {
                    g_leave(&sv);
                    cerr_node(n, 806, "cannot infer the compile-time parameters of '%s' from an empty variadic argument list", gname);
                }
            }
            pt = eval_type(tn);
            if (pt == TID_TYPE)
                cerr_tok(ND(p).tok + 2, 615, "a variadic parameter cannot have type 'type'");
            if (nrtypes == caprtypes)
                rtypes = (U32 *)grow_array(rtypes, &caprtypes, nrtypes + 1, sizeof(U32));
            rtypes[nrtypes++] = pt;
            continue;
        }
        if (ai >= nargs) {
            int var = (ND(LAT(params, np - 1)).flags & PARAM_VARIADIC) != 0;
            g_leave(&sv);
            cerr_node(n, 461, "not enough arguments in the call to '%s' (expected %s%lu, found %lu)", gname,
                      var ? "at least " : "", (unsigned long)(var ? np - 1 : np), (unsigned long)nargs);
        }
        a = CARG(ai);
        if (flags & PARAM_POLY) {
            U32 v, at;
            pt = eval_type(tn);
            if (pt != TID_TYPE && const_type_bad(pt, 0))
                cerr_node(tn, 813, "a compile-time parameter cannot have type '%s'", type_str(pt));
            g_leave(&sv);
            if (ND(a).kind == N_SPREAD)
                cerr_node(a, 481, "a spread argument is not allowed here");
            arg_ctx(ctx, ai, callee);
            {
                int saved = ck.const_ctx;
                ck.const_ctx = (int)a;
                at = expr_to(a, pt, ctx);
                ck.const_ctx = saved;
            }
            if (at == TID_TYPE) {
                v = ANN_VAL(a);
                if (!VAL_IS_TYPE(v))
                    cerr_node(a, 486, "the argument for '$%s' must be a type known at compile time",
                              nm(prog.files[gfile]->toks[prog.files[gfile]->ast.nodes[p].a].aux));
            } else {
                v = ct_value(a, pt);
            }
            G_ENTER();
            bind(TOKNAME(ND(p).a), pt, v, ND(p).a);
            ai++;
            continue;
        }
        if (last_spread && ai + 1 == nargs) {
            g_leave(&sv);
            cerr_node(a, 481, "a spread argument needs a variadic function");
        }
        if (unbound(tn)) {
            U32 at;
            g_leave(&sv);
            aoff = node_off(a);
            at = expr_value(a, 0);
            G_ENTER();
            m_file = cfile;
            m_off = aoff;
            m_arg = ai;
            m_gname = gname;
            m_ptype = tn;
            match(tn, at);
            pt = eval_type(tn);
            g_leave(&sv);
            arg_ctx(ctx, ai, callee);
            coerce(a, at, pt, ctx);
            G_ENTER();
        } else {
            pt = eval_type(tn);
            g_leave(&sv);
            arg_ctx(ctx, ai, callee);
            expr_to(a, pt, ctx);
            G_ENTER();
        }
        if (pt == TID_TYPE)
            cerr_tok(ND(p).a, 424, "parameter '%s' of type 'type' must be a compile-time parameter ('$%s: type')",
                      nm(TOKNAME(ND(p).a)), nm(TOKNAME(ND(p).a)));
        if (nrtypes == caprtypes)
            rtypes = (U32 *)grow_array(rtypes, &caprtypes, nrtypes + 1, sizeof(U32));
        rtypes[nrtypes++] = pt;
        ai++;
    }
    if (ai < nargs) {
        g_leave(&sv);
        cerr_node(CARG(ai), 460, "too many arguments in the call to '%s' (expected %lu, found %lu)", gname,
                  (unsigned long)np, (unsigned long)nargs);
    }
    /* results */
    results = ND(gnode).b;
    nr = LLEN(results);
    if (nr > 64)
        cerr_node(gnode, 423, "too many results");
    for (i = 0; i < nr; i++)
        sig_types[i] = i + 1 == nr ? eval_last_result(ND(LAT(results, i)).b, &detail)
                                   : eval_type(ND(LAT(results, i)).b);
    if (typefn && (nr != 1 || sig_types[0] != TID_TYPE)) {
        /* at the result list: the token after '->' */
        U32 t = nr ? ast_first_tok(&ck.f->ast, LAT(results, 0)) : ND(gnode).tok;
        while (t > 0 && ck.f->toks[t - 1].kind != T_ARROW)
            t--;
        cerr_tok(t, 810, "a type function must have the single result 'type'");
    }
    for (i = 0; !typefn && i < nr; i++)
        if (sig_types[i] == TID_TYPE)
            cerr_node(ND(LAT(results, i)).b, 423, "only a type function can return 'type' (and then only that)");

    /* the cache */
    h = inst_hash(gfile, gnode, bvals + bmark, nbind - bmark);
    inst = inst_find(gfile, gnode, bvals + bmark, nbind - bmark, h);
    if (!inst) {
        U32 ft, k, ia;
        Inst *in;
        /* compile-time requires clauses (spec 12.4): only on a new key */
        cl = XL(ND(gnode).c);
        for (k = 0; k < LLEN(cl); k++) {
            U32 c = LAT(cl, k), e = ND(c).a, v, t;
            /* fn.requires.ct_audit: audit clauses only at run time */
            if (ND(c).flags & (CONTRACT_ENSURES | CONTRACT_AUDIT))
                continue;
            if (mentions_runtime(e, params))
                continue;
            ck.pure = PURE_CONTRACT;
            t = expr_value(e, TID_BOOL);
            ck.pure = PURE_NONE;
            if (TKIND(type_base(t)) != TY_BOOL)
                cerr_node(e, 601, "a contract must be a 'bool' expression, not '%s'", type_str(t));
            v = ct_value(e, t);
            if (u64_is_zero(VAL(v)->u.i)) {
                Buf b;
                U32 j, tl;
                const char *tp;
                char text[200];
                ir_expr_text(ck.f, e, &tp, &tl);
                sprintf(text, "%.*s", (int)(tl > 150 ? 150 : tl), tp);
                b.p = 0;
                b.n = b.cap = 0;
                for (j = bmark; j < nbind; j++) {
                    if (j > bmark)
                        buf_puts(&b, ", ");
                    buf_puts(&b, nm(bnames[j]));
                    buf_puts(&b, " = ");
                    dump_val(&b, bvals[j]);
                }
                {
                    static char with[400];
                    sprintf(with, "%.*s", (int)(b.n > 390 ? 390 : b.n), b.p ? b.p : "");
                    buf_free(&b);
                    g_leave(&sv);
                    cerr_node(n, 607, "the call to '%s' does not satisfy its requirement '%s' (with %s)", gname, text, with);
                }
            }
        }
        /* a new instantiation; bound the nesting (a generic body is checked
         * entirely, so recursion with changing arguments never ends) */
        {
            U32 d = 0, q = ck.inst;
            while (q && d < 200) {
                q = prog.insts[q].parent;
                d++;
            }
            if (d >= 100) {
                g_leave(&sv);
                cerr_node(n, 890, "instantiations of generic functions nested too deeply (100 levels): '%s' recurses with ever new compile-time arguments", gname);
            }
        }
        /* a new instantiation */
        ft = typefn ? type_fn(0, 0, sig_types, 1, 0)
                    : type_fn_detail(rtypes + rmark, nrtypes - rmark, sig_types, nr,
                                     ((ND(gnode).flags & FN_UNSAFE) ? TFL_UNSAFE : 0) | (variadic ? TFL_VARIADIC : 0),
                                     detail);
        if (prog.ninsts == 0) {
            prog.insts = (Inst *)grow_array(prog.insts, &prog.capinsts, 64, sizeof(Inst));
            memset(&prog.insts[0], 0, sizeof(Inst));
            prog.ninsts = 1;
        }
        if (prog.ninsts == prog.capinsts)
            prog.insts = (Inst *)grow_array(prog.insts, &prog.capinsts, prog.ninsts + 1, sizeof(Inst));
        inst = prog.ninsts++;
        in = &prog.insts[inst];
        memset(in, 0, sizeof *in);
        in->file = gfile;
        in->node = gnode;
        in->name = prog.syms[s].name;
        in->module = prog.syms[s].module;
        in->sym = (prog.syms[s].flags & SF_GLOBAL) ? s : 0;
        in->nargs = nbind - bmark;
        in->hash = h;
        in->typefn = (U8)typefn;
        in->site_file = cfile;
        in->site_off = prog.files[cfile]->toks[sv.nodes[n].tok].off;
        in->parent = ck.inst;
        ia = prog.niargs;
        if (prog.niargs + in->nargs > prog.capiargs) {
            U32 c2 = prog.capiargs;
            prog.iargs = (U32 *)grow_array(prog.iargs, &prog.capiargs, prog.niargs + in->nargs, sizeof(U32));
            prog.inames = (U32 *)grow_array(prog.inames, &c2, prog.niargs + in->nargs, sizeof(U32));
        }
        for (k = 0; k < in->nargs; k++) {
            prog.iargs[ia + k] = bvals[bmark + k];
            prog.inames[ia + k] = bnames[bmark + k];
        }
        prog.niargs += in->nargs;
        in->args = ia;
        itab_insert(inst);
        func = new_func(gnode, in->sym, ft);
        in = &prog.insts[inst];
        prog.funcs[func].flags |= FN_F_INST;
        prog.funcs[func].inst = inst;
        prog.funcs[func].parent = 0;
        prog.funcs[func].module = in->module;
        prog.funcs[func].ann = ann_new(gfile, fn_first_node(gnode), gnode - fn_first_node(gnode) + 1);
        in->ann = prog.funcs[func].ann;
        in->func = func;
        in->state = IS_RUNNING;
        in->job = job_add(JOB_INST, 0, func, gfile, gnode);
        ck.jobs[in->job].inst = inst;
        /* persistent: survives an abort of this job */
        ck.keep_funcs = prog.nfuncs;
        ck.keep_vals = vt.n;
        ck.keep_vlist = vt.nlist;
        ck.keep_strs = vt.nstrs;
    }
    g_leave(&sv);
    g->busy = 0;
    nbusy--;
    ck.ngs = base;
    nbind = bmark;
    nrtypes = rmark;
    ncargs = amark;
#undef CARG
#undef G_ENTER
    {
        Inst *in = &prog.insts[inst];
        func = in->func;
        if (typefn) {
            if (in->state == IS_DONE) {
                ANN_REF(callee) = s;
                ann_set(n, TID_TYPE, VAL_OF_TYPE(in->result));
                return TID_TYPE;
            }
            if (in->state == IS_FAILED)
                silent_abort();
            if (in->job == ck.job)
                cerr_node(n, 907, "type function '%s' is used in its own definition", gname);
            suspend_job(in->job);
        }
    }
    {
        U32 ft = prog.funcs[func].type;
        if ((TYPE(ft)->flags & TFL_UNSAFE) && !in_unsafe())
            cerr_node(n, 701, "calling an unsafe function requires an unsafe context ('unsafe { ... }')");
        ANN_REF(callee) = s;
        ann_set(callee, ft, val_simple(VK_FN, ft, func, 0));
        ANN_KIND(n) = RK_CALL_DIRECT;
        ANN_REF(n) = func;
        return finish_direct_call(n, func, ft);
    }
}

/* ---- JOB_INST ---- */

void inst_bind_args(U32 inst)
{
    Inst *in = &prog.insts[inst];
    U32 k;
    for (k = 0; k < in->nargs; k++) {
        U32 v = prog.iargs[in->args + k];
        U32 s = sym_new(SK_CONST, prog.inames[in->args + k], ND(in->node).tok, 0,
                        VAL_IS_TYPE(v) ? TID_TYPE : VAL(v)->type);
        prog.syms[s].val = v;
        scope_push_sym(s);
    }
}

void run_inst(U32 inst)
{
    Inst *in = &prog.insts[inst];
    U32 func = in->func;
    ann_enter(in->ann);
    ck.inst = inst;
    inst_bind_args(inst);
    check_fn_body(func);
    in = &prog.insts[inst];
    if (in->typefn) {
        U32 body = XL(ND(in->node).c + 1), stmts = ND(body).a, r = 0, v = 0;
        if (LLEN(stmts) == 1 && ND(LAT(stmts, 0)).kind == N_RETURN && LLEN(ND(LAT(stmts, 0)).a) == 1)
            v = ANN_VAL(LAT(ND(LAT(stmts, 0)).a, 0));
        if (!v || !VAL_IS_TYPE(v))
            v = ct_run(ir_func_of(func), TID_TYPE, in->node, "a type function result");
        r = VAL_TYPE_OF(v);
        in = &prog.insts[inst];
        in->result = r;
        if (type_is_nominal(r) && TYPE(r)->inst == inst && !TYPE(r)->name_inst)
            TYPE(r)->name_inst = inst;
    }
    in->state = IS_DONE;
}

/* diag_trailer: the instantiation chain of an error in a generic body or
 * signature (spec 12.4). */
static void put_site(FILE *out, U32 file, U32 off)
{
    U32 line, col;
    file_linecol(prog.files[file], off, &line, &col);
    fprintf(out, "%s:%lu:%lu", prog.files[file]->path, (unsigned long)line, (unsigned long)col);
}

void inst_trailer(FILE *out)
{
    U32 i = ck.inst, depth = 0;
    Buf b;
    if (ck.gmode && ck.gcall_file) {
        fputs("    while instantiating the call at ", out);
        put_site(out, ck.gcall_file, ck.gcall_off);
        fputc('\n', out);
    }
    b.p = 0;
    b.n = b.cap = 0;
    while (i && depth < 10) {
        Inst *in = &prog.insts[i];
        b.n = 0;
        inst_name(i, &b);
        buf_putc(&b, 0);
        fprintf(out, "    in %s, instantiated at ", b.p);
        put_site(out, in->site_file, in->site_off);
        fputc('\n', out);
        i = in->parent;
        depth++;
    }
    buf_free(&b);
}
