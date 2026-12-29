/* check.c - checker core: the job queue, symbols, scopes, diagnostics, the
 * universe, and the whole-program passes.  See checkint.h. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include "checkint.h"
#include "ir.h"

Checker ck;

int load_program(const CheckOptions *opt);
U32 sym_alloc(void);

/* ---- diagnostics ---- */

U32 node_off(U32 n)
{
    return ck.toks[ast_first_tok(&ck.f->ast, n)].off;
}

void cerr_at(U32 file, U32 off, int code, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    diag_verror(prog.files[file], off, code, fmt, ap);
    va_end(ap);
    longjmp(ck.jb, JR_ERROR);
}

void cerr_tok(U32 tok, int code, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    diag_verror(ck.f, ck.toks[tok].off, code, fmt, ap);
    va_end(ap);
    longjmp(ck.jb, JR_ERROR);
}

void cerr_node(U32 n, int code, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    diag_verror(ck.f, node_off(n), code, fmt, ap);
    va_end(ap);
    longjmp(ck.jb, JR_ERROR);
}

void silent_abort(void)
{
    longjmp(ck.jb, JR_SILENT);
}

const char *nm(U32 name)
{
    return intern_str(&prog.ctx.names, name).p;
}

/* ---- symbols and scopes ---- */

U32 sym_new(int kind, U32 name, U32 tok, U32 node, U32 type)
{
    U32 s = sym_alloc();
    Sym *sy = &prog.syms[s];
    sy->kind = (U8)kind;
    sy->state = SS_DONE;
    sy->name = name;
    sy->tok = tok;
    sy->node = node;
    sy->type = type;
    sy->module = ck.module;
    sy->file = ck.file;
    sy->func = ck.fn ? ck.fn->func : 0;
    if (name == ck.names_blank)
        sy->flags |= SF_BLANK;
    return s;
}

void suspend_job(U32 j)
{
    if (!j || ck.jobs[j].state == JS_ERROR)
        silent_abort();
    ck.wait_job = j;
    longjmp(ck.jb, JR_SUSPEND);
}

void suspend_on(U32 sym)
{
    suspend_job(prog.syms[sym].job);
}

void need_sym(U32 s, U32 use_node)
{
    Sym *sy = &prog.syms[s];
    switch (sy->state) {
    case SS_DONE:
        return;
    case SS_ERROR:
        silent_abort();
        return;
    case SS_RUNNING:
        if (sy->flags & SF_PUBLISHED)
            return;
        (void)use_node;
        /* decl.order.cycle: E0309 at the name of the declaration */
        cerr_at(sy->file, prog.files[sy->file]->toks[sy->tok].off, 309, "the value of '%s' depends on itself",
                nm(sy->name));
        return;
    default:
        if (sy->flags & SF_PUBLISHED)
            return;
        if (!sy->job)
            silent_abort();
        suspend_on(s);
    }
}

U32 lookup(U32 name)
{
    U32 s;
    if (ck.gmode)
        s = gscope_find(name);
    else
        s = name < prog.univ_cap ? ck.bind[name] : 0;
    if (s)
        return s;
    s = mod_lookup(ck.module, name);
    if (s)
        return s;
    if (name < prog.univ_cap && (s = prog.univ[name]) != 0) {
        if (prog.syms[s].flags & SF_ALIAS)
            return prog.syms[s].val;
        return s;
    }
    return 0;
}

/* generic.local.scope: for each local generic (file, N_FN node), the
 * block-scope names of its enclosing function(s) visible at its
 * declaration (its own name included).  Few local generics exist, so a
 * linear list suffices. */
typedef struct LGen {
    U32 file, node, names, n;
} LGen;
static LGen *lgens;
static U32 nlgens, caplgens;
static U32 *lgnames;
static U32 nlgnames, caplgnames;

void local_generic_note(U32 fnode)
{
    U32 i, start = nlgnames;
    for (i = 0; i < nlgens; i++)
        if (lgens[i].file == ck.file && lgens[i].node == fnode)
            return;
    for (i = 0; i < ck.nss; i++) {
        U32 name = ck.ss[i].name;
        U32 j;
        if (!ck.bind[name])
            continue;
        for (j = start; j < nlgnames; j++)
            if (lgnames[j] == name)
                break;
        if (j < nlgnames)
            continue;
        if (nlgnames == caplgnames)
            lgnames = (U32 *)grow_array(lgnames, &caplgnames, nlgnames + 1, sizeof(U32));
        lgnames[nlgnames++] = name;
    }
    if (nlgens == caplgens)
        lgens = (LGen *)grow_array(lgens, &caplgens, nlgens + 1, sizeof(LGen));
    lgens[nlgens].file = ck.file;
    lgens[nlgens].node = fnode;
    lgens[nlgens].names = start;
    lgens[nlgens].n = nlgnames - start;
    nlgens++;
}

void local_generic_free(void)
{
    free(lgens);
    free(lgnames);
    lgens = 0;
    lgnames = 0;
    nlgens = caplgens = nlgnames = caplgnames = 0;
}

/* Is name a forbidden enclosing name for generic (file, node)? */
static int lgen_forbidden(U32 file, U32 node, U32 name)
{
    U32 i, j;
    for (i = 0; i < nlgens; i++)
        if (lgens[i].file == file && lgens[i].node == node) {
            for (j = 0; j < lgens[i].n; j++)
                if (lgnames[lgens[i].names + j] == name)
                    return 1;
            return 0;
        }
    return 0;
}

U32 lookup_ident(U32 n, U32 name)
{
    if (nlgens) {
        U32 gf = 0, gn = 0, own;
        if (ck.gmode) {
            gf = ck.gfile;
            gn = ck.gnode;
            own = gscope_find(name);
        } else if (ck.inst) {
            gf = prog.insts[ck.inst].file;
            gn = prog.insts[ck.inst].node;
            own = name < prog.univ_cap ? ck.bind[name] : 0;
        } else {
            own = 1;
        }
        if (!own && lgen_forbidden(gf, gn, name))
            cerr_node(n, 811, "'%s' is declared in the function enclosing this local generic, which cannot refer to it",
                      nm(name));
    }
    return lookup(name);
}

static void ss_push(U32 name, U32 prev)
{
    if (ck.nss == ck.capss)
        ck.ss = (ScopeEnt *)grow_array(ck.ss, &ck.capss, ck.nss + 1, sizeof(ScopeEnt));
    ck.ss[ck.nss].name = name;
    ck.ss[ck.nss].prev = prev;
    ck.nss++;
}

void scope_push_sym(U32 s)
{
    U32 name = prog.syms[s].name;
    if (prog.syms[s].flags & SF_BLANK)
        return;
    ss_push(name, ck.bind[name]);
    ck.bind[name] = s;
}

U32 scope_mark(void)
{
    return ck.nss;
}

/* Pops bindings down to mark, reporting unread Error variables (8.2). */
void scope_pop(U32 mark)
{
    while (ck.nss > mark) {
        ScopeEnt *e = &ck.ss[--ck.nss];
        U32 s = ck.bind[e->name];
        Sym *sy = &prog.syms[s];
        if (sy->kind == SK_VAR && sy->type == TID_ERROR && !(sy->flags & SF_READ)) {
            ck.bind[e->name] = e->prev;
            cerr_tok(sy->tok, 502, "error value '%s' is never checked (read it, or discard it with '_ = %s')",
                     nm(sy->name), nm(sy->name));
        }
        ck.bind[e->name] = e->prev;
    }
}

static void scope_reset(void)
{
    while (ck.nss > 0) {
        ScopeEnt *e = &ck.ss[--ck.nss];
        ck.bind[e->name] = e->prev;
    }
}

void declare_local(U32 s)
{
    Sym *sy = &prog.syms[s];
    U32 prev;
    if (sy->flags & SF_BLANK)
        return;
    prev = ck.bind[sy->name];
    if (prev && ck.fn && prog.syms[prev].func == ck.fn->func) {
        U32 line, col;
        file_linecol(prog.files[prog.syms[prev].file], prog.files[prog.syms[prev].file]->toks[prog.syms[prev].tok].off, &line, &col);
        cerr_tok(sy->tok, 304, "'%s' is already declared in this function (at line %lu); shadowing is not allowed",
                 nm(sy->name), (unsigned long)line);
    }
    scope_push_sym(s);
}

void push_scratch(U32 v)
{
    if (ck.nscratch == ck.capscratch)
        ck.scratch = (U32 *)grow_array(ck.scratch, &ck.capscratch, ck.nscratch + 1, sizeof(U32));
    ck.scratch[ck.nscratch++] = v;
}

void ann_set(U32 n, U32 type, U32 val)
{
    ANN_TYPE(n) = type;
    ANN_VAL(n) = val;
}

/* ---- annotation sets ---- */

U32 ann_new(U32 file, U32 lo, U32 n)
{
    AnnSet *a;
    if (prog.nanns == prog.capanns)
        prog.anns = (AnnSet *)grow_array(prog.anns, &prog.capanns, prog.nanns + 1, sizeof(AnnSet));
    a = &prog.anns[prog.nanns];
    a->file = file;
    a->lo = lo;
    a->n = n ? n : 1;
    a->type = (U32 *)xmalloc(a->n * 3 * sizeof(U32));
    a->val = a->type + a->n;
    a->ref = a->val + a->n;
    a->kind = (U8 *)xmalloc(a->n * 2);
    a->conv = a->kind + a->n;
    memset(a->type, 0, a->n * 3 * sizeof(U32));
    memset(a->kind, 0, a->n * 2);
    return prog.nanns++;
}

void ann_enter(U32 ann)
{
    AnnSet *a = &prog.anns[ann];
    ck.ann = ann;
    ck.alo = a->lo;
    ck.at = a->type;
    ck.av = a->val;
    ck.ar = a->ref;
    ck.ak = a->kind;
    ck.ac = a->conv;
}

U32 fn_first_node(U32 fnode)
{
    return XL(ND(fnode).c + 2);
}

void sym_canonical(U32 s, Buf *out)
{
    buf_puts(out, module_display(prog.syms[s].module));
    buf_putc(out, '.');
    buf_puts(out, nm(prog.syms[s].name));
}

/* fn.name.display (spec 9.9) */
void func_display(U32 func, Buf *out)
{
    Func *fu = &prog.funcs[func];
    if (fu->flags & FN_F_TEST) {
        File *f = prog.files[fu->file];
        Str s = f->strs[f->ast.nodes[f->ast.nodes[fu->node].a].a];
        buf_puts(out, "test \"");
        buf_putn(out, s.p, s.len);
        buf_putc(out, '"');
        return;
    }
    if (fu->flags & FN_F_INST) {
        inst_name(fu->inst, out);
        return;
    }
    if (fu->sym && (prog.syms[fu->sym].flags & SF_GLOBAL)) {
        sym_canonical(fu->sym, out);
        return;
    }
    if (fu->parent) {
        func_display(fu->parent, out);
    } else if (!fu->sym && fu->owner) {
        /* a literal outside any function: the enclosing constant */
        sym_canonical(fu->owner, out);
    } else {
        buf_puts(out, module_display(fu->module));
    }
    buf_putc(out, '.');
    if (fu->sym) {
        buf_puts(out, intern_str(&prog.ctx.names, prog.syms[fu->sym].name).p);
    } else {
        File *f = prog.files[fu->file];
        U32 line, col;
        file_linecol(f, f->toks[f->ast.nodes[fu->node].tok].off, &line, &col);
        buf_puts(out, "fn@");
        buf_putul(out, (unsigned long)line);
        buf_putc(out, ':');
        buf_putul(out, (unsigned long)col);
    }
}

static void name_hook(U32 t, Buf *out)
{
    Type *ty = TYPE(t);
    if (ty->name_inst) {
        inst_name(ty->name_inst, out);
    } else if (ty->cname) {
        buf_puts(out, intern_str(&prog.ctx.names, ty->cname).p);
    } else if (ty->inst && ty->sym) {
        /* a named type of a generic body: per instantiation */
        inst_name(ty->inst, out);
        buf_putc(out, '.');
        buf_puts(out, nm(prog.syms[ty->sym].name));
    } else if (ty->sym) {
        sym_canonical(ty->sym, out);
    } else {
        File *f = prog.files[ty->file];
        U32 line, col;
        static const char *const kinds[] = { "struct", "enum", "union", "distinct" };
        int k = ty->kind == TY_STRUCT ? 0 : ty->kind == TY_ENUM ? 1 : ty->kind == TY_UNION ? 2 : 3;
        file_linecol(f, f->toks[f->ast.nodes[ty->node].tok].off, &line, &col);
        /* type.name.canonical: anonymous types by module path and the
         * keyword's position */
        buf_puts(out, module_display(ty->module));
        buf_puts(out, ".<");
        buf_puts(out, kinds[k]);
        buf_putc(out, ' ');
        buf_puts(out, FILE_DPATH(f));
        buf_putc(out, ':');
        buf_putul(out, (unsigned long)line);
        buf_putc(out, ':');
        buf_putul(out, (unsigned long)col);
        buf_putc(out, '>');
    }
}

/* ---- jobs ---- */

U32 job_add(int kind, U32 sym, U32 func, U32 file, U32 node)
{
    Job *j;
    U32 id;
    if (ck.njobs == ck.capjobs)
        ck.jobs = (Job *)grow_array(ck.jobs, &ck.capjobs, ck.njobs + 1, sizeof(Job));
    id = ck.njobs++;
    j = &ck.jobs[id];
    memset(j, 0, sizeof *j);
    j->kind = (U8)kind;
    j->sym = sym;
    j->func = func;
    j->file = file;
    j->node = node;
    j->state = JS_QUEUED;
    if (sym && kind != JOB_BODY && kind != JOB_INST)
        prog.syms[sym].job = id;
    if (func)
        prog.funcs[func].job = id;
    if (ck.qtail == ck.capqueue)
        ck.queue = (U32 *)grow_array(ck.queue, &ck.capqueue, ck.qtail + 1, sizeof(U32));
    ck.queue[ck.qtail++] = id;
    return id;
}

static void enqueue(U32 j)
{
    ck.jobs[j].state = JS_QUEUED;
    if (ck.qtail == ck.capqueue)
        ck.queue = (U32 *)grow_array(ck.queue, &ck.capqueue, ck.qtail + 1, sizeof(U32));
    ck.queue[ck.qtail++] = j;
}

static void wake_waiters(U32 j)
{
    U32 w = ck.jobs[j].waiters;
    ck.jobs[j].waiters = 0;
    while (w) {
        U32 next = ck.jobs[w].next_waiter;
        ck.jobs[w].next_waiter = 0;
        if (ck.jobs[w].state == JS_WAITING)
            enqueue(w);
        w = next;
    }
}

static void enter_file(U32 file)
{
    File *f = prog.files[file];
    ck.file = file;
    ck.f = f;
    ck.nodes = f->ast.nodes;
    ck.toks = f->toks;
    ck.module = prog.file_module[file];
    ann_enter(f->ann);
}

static void do_job(U32 j)
{
    Job *job = &ck.jobs[j];
    switch (job->kind) {
    case JOB_DECL:
        run_decl(job->sym);
        break;
    case JOB_BODY:
        check_fn_body(job->func);
        break;
    case JOB_TEST:
        run_test(job->sym);
        break;
    case JOB_INST:
        run_inst(job->inst);
        break;
    }
}

/* Marks the functions [from, to) created by an aborted job unusable. */
static void kill_funcs(U32 from, U32 to)
{
    U32 i;
    for (i = from; i < to; i++) {
        if (prog.funcs[i].flags & FN_F_INST)
            continue;
        prog.funcs[i].flags = FN_F_DEAD;
        prog.funcs[i].job = 0;
    }
}

static void run_job(U32 j)
{
    U32 nsyms0 = prog.nsyms, nvals0 = vt.n, nvlist0 = vt.nlist, nstrs0 = vt.nstrs;
    U32 nfuncs0 = prog.nfuncs, nedges0 = ck.nedges, npsites0 = ck.npsites, npcalls0 = prog.npcalls;
    U32 sym = ck.jobs[j].sym, i;
    int r;
    Job *job;

    enter_file(ck.jobs[j].file);
    ck.job = j;
    ck.fn = 0;
    ck.pure = PURE_NONE;
    ck.req_track = 0;
    ck.in_ensures = ck.in_old = 0;
    ck.const_ctx = 0;
    ck.inst = 0;
    ck.gmode = 0;
    ck.ngs = ck.gbase = ck.gtop = 0;
    ck.npending = 0;
    ck.nloops = 0;
    ck.nscratch = 0;
    ck.keep_funcs = ck.keep_vals = ck.keep_vlist = ck.keep_strs = 0;
    ck.jobs[j].state = JS_RUNNING;
    if (ck.jobs[j].kind != JOB_BODY && ck.jobs[j].kind != JOB_INST && sym)
        prog.syms[sym].state = SS_RUNNING;

    r = setjmp(ck.jb);
    if (r == 0) {
        do_job(j);
        scope_reset();
        ck.inst = 0;
        job = &ck.jobs[j];
        job->state = JS_DONE;
        if (job->kind != JOB_BODY && job->kind != JOB_INST && sym)
            prog.syms[sym].state = SS_DONE;
        for (i = 0; i < ck.npending; i++) {
            Func *fu = &prog.funcs[ck.pending[i]];
            if (!(fu->flags & FN_F_CHECKED))
                job_add(JOB_BODY, fu->sym, ck.pending[i], fu->file, fu->node);
        }
        wake_waiters(j);
        return;
    }
    scope_reset();
    busy_reset();
    generic_reset();
    ck.fn = 0;
    ck.inst = 0;
    ck.gmode = 0;
    ck.ngs = ck.gbase = ck.gtop = 0;
    ck.nloops = 0;
    /* drop partial effects (but keep persistent instantiations) */
    prog.nsyms = nsyms0;
    vt.n = ck.keep_vals > nvals0 ? ck.keep_vals : nvals0;
    vt.nlist = ck.keep_vlist > nvlist0 ? ck.keep_vlist : nvlist0;
    vt.nstrs = ck.keep_strs > nstrs0 ? ck.keep_strs : nstrs0;
    if (ck.keep_funcs > nfuncs0) {
        kill_funcs(nfuncs0, ck.keep_funcs);
        kill_funcs(ck.keep_funcs, prog.nfuncs);
        ir_forget_funcs(nfuncs0);
        prog.nfuncs = ck.keep_funcs;
    } else {
        ir_forget_funcs(nfuncs0);
        prog.nfuncs = nfuncs0;
    }
    ck.nedges = nedges0;
    ck.npsites = npsites0;
    prog.npcalls = npcalls0;
    job = &ck.jobs[j];
    if (r == JR_SUSPEND) {
        U32 target = ck.wait_job;
        job->state = JS_WAITING;
        job->wait = target;
        if (job->kind != JOB_BODY && job->kind != JOB_INST && sym)
            prog.syms[sym].state = SS_WAITING;
        job->next_waiter = ck.jobs[target].waiters;
        ck.jobs[target].waiters = j;
        return;
    }
    job->state = JS_ERROR;
    if (job->kind != JOB_BODY && job->kind != JOB_INST && sym)
        prog.syms[sym].state = SS_ERROR;
    if (job->kind == JOB_INST)
        prog.insts[job->inst].state = IS_FAILED;
    if (job->func && job->func < prog.nfuncs)
        prog.funcs[job->func].flags &= ~(U32)FN_F_CHECKED;
    wake_waiters(j);
}

static void run_queue(void)
{
    while (ck.qhead < ck.qtail) {
        U32 j = ck.queue[ck.qhead++];
        if (ck.jobs[j].state == JS_QUEUED)
            run_job(j);
    }
}

/* A name for job j in cycle reports. */
static void job_label(U32 j, Buf *b)
{
    Job *job = &ck.jobs[j];
    switch (job->kind) {
    case JOB_INST:
        inst_name(job->inst, b);
        break;
    case JOB_BODY:
        if (job->func && prog.funcs[job->func].sym) {
            buf_puts(b, nm(prog.syms[prog.funcs[job->func].sym].name));
            buf_puts(b, " (body)");
        } else {
            buf_puts(b, "a function literal");
        }
        break;
    default:
        buf_puts(b, nm(prog.syms[job->sym].name));
    }
}

static U32 job_pos(U32 j, U32 *off)
{
    Job *job = &ck.jobs[j];
    if (job->kind == JOB_DECL || job->kind == JOB_TEST) {
        Sym *sy = &prog.syms[job->sym];
        *off = prog.files[sy->file]->toks[sy->tok].off;
        return sy->file;
    }
    *off = prog.files[job->file]->toks[prog.files[job->file]->ast.nodes[job->node].tok].off;
    return job->file;
}

/* Reports cycles among waiting jobs; marks them failed and wakes their
 * waiters.  Returns 1 if anything was waiting. */
static int break_cycles(void)
{
    U32 j, any = 0;
    U32 *stamp = (U32 *)xmalloc((ck.njobs + 1) * sizeof(U32));
    memset(stamp, 0, (ck.njobs + 1) * sizeof(U32));
    for (j = 1; j < ck.njobs; j++) {
        U32 k = j, start;
        if (ck.jobs[j].state != JS_WAITING)
            continue;
        any = 1;
        while (ck.jobs[k].state == JS_WAITING && stamp[k] != j && stamp[k] == 0) {
            stamp[k] = j;
            k = ck.jobs[k].wait;
        }
        if (ck.jobs[k].state != JS_WAITING || stamp[k] != j)
            continue;
        /* k is on a cycle */
        start = k;
        {
            Buf b;
            U32 x = start, off, fid;
            int all_decl = 1;
            b.p = 0;
            b.n = b.cap = 0;
            do {
                if (ck.jobs[x].kind != JOB_DECL)
                    all_decl = 0;
                buf_putc(&b, '\'');
                job_label(x, &b);
                buf_puts(&b, "' -> ");
                x = ck.jobs[x].wait;
            } while (x != start);
            buf_putc(&b, '\'');
            job_label(start, &b);
            buf_putc(&b, '\'');
            buf_putc(&b, 0);
            /* located at the cycle's first declaration in source order */
            fid = job_pos(start, &off);
            x = start;
            do {
                U32 xoff, xfid = job_pos(x, &xoff);
                if (xfid < fid || (xfid == fid && xoff < off)) {
                    fid = xfid;
                    off = xoff;
                }
                x = ck.jobs[x].wait;
            } while (x != start);
            if (!all_decl) {
                /* ct.cycle: at the first token of the compile-time
                   expression, i.e. the initialiser of the cycle's first
                   constant in source order */
                U32 best = 0, boff = 0, bfid = 0;
                x = start;
                do {
                    if (ck.jobs[x].kind == JOB_DECL) {
                        Sym *sy = &prog.syms[ck.jobs[x].sym];
                        File *sf = prog.files[sy->file];
                        if (sy->node && sf->ast.nodes[sy->node].kind == N_CONST && sf->ast.nodes[sy->node].c) {
                            U32 xoff = sf->toks[ast_first_tok(&sf->ast, sf->ast.nodes[sy->node].c)].off;
                            if (!best || sy->file < bfid || (sy->file == bfid && xoff < boff)) {
                                best = 1;
                                bfid = sy->file;
                                boff = xoff;
                            }
                        }
                    }
                    x = ck.jobs[x].wait;
                } while (x != start);
                if (best) {
                    fid = bfid;
                    off = boff;
                }
            }
            diag_error(prog.files[fid], off, all_decl ? 309 : 907, all_decl ? "cycle in the definitions of constants or types: %s"
                                                      : "cycle in compile-time evaluation: %s", b.p);
            buf_free(&b);
            x = start;
            do {
                U32 nx = ck.jobs[x].wait;
                ck.jobs[x].state = JS_ERROR;
                if (ck.jobs[x].kind == JOB_DECL || ck.jobs[x].kind == JOB_TEST)
                    prog.syms[ck.jobs[x].sym].state = SS_ERROR;
                if (ck.jobs[x].kind == JOB_INST)
                    prog.insts[ck.jobs[x].inst].state = IS_FAILED;
                if (ck.jobs[x].func)
                    prog.funcs[ck.jobs[x].func].flags &= ~(U32)FN_F_CHECKED;
                x = nx;
            } while (ck.jobs[x].state == JS_WAITING);
        }
    }
    /* wake everything that waits on a failed job */
    for (j = 1; j < ck.njobs; j++)
        if (ck.jobs[j].state == JS_ERROR && ck.jobs[j].waiters)
            wake_waiters(j);
    free(stamp);
    return (int)any;
}

/* ---- universe ---- */

static U32 univ_sym(const char *name, int kind, U32 type, U32 val)
{
    U32 id = intern_cstr(&prog.ctx.names, name), s = sym_alloc();
    Sym *sy = &prog.syms[s];
    sy->kind = (U8)kind;
    sy->state = SS_DONE;
    sy->flags = SF_UNIVERSE | SF_GLOBAL;
    sy->name = id;
    sy->type = type;
    sy->val = val;
    sy->module = U32_MAX;
    if (id >= prog.univ_cap) {
        U32 old = prog.univ_cap;
        prog.univ = (U32 *)grow_array(prog.univ, &prog.univ_cap, id + 1, sizeof(U32));
        memset(prog.univ + old, 0, (prog.univ_cap - old) * sizeof(U32));
    }
    prog.univ[id] = s;
    return s;
}

static void setup_universe(void)
{
    static const struct { const char *n; U32 t; } types[] = {
        {"bool", TID_BOOL}, {"i8", TID_I8}, {"i16", TID_I16}, {"i32", TID_I32},
        {"i64", TID_I64}, {"int", TID_I64}, {"u8", TID_U8}, {"u16", TID_U16},
        {"u32", TID_U32}, {"u64", TID_U64}, {"uint", TID_U64}, {"f32", TID_F32},
        {"f64", TID_F64}, {"rune", TID_RUNE}, {"string", TID_STRING},
        {"Error", TID_ERROR}, {"rawptr", TID_RAWPTR}, {"any", TID_ANY},
        {"type", TID_TYPE}, {"TypeKind", TID_TYPEKIND}
    };
    static const char *const builtins[] = {
        0, "len", "cast", "truncate", "bitcast", "to_any", "from_any", "any_is",
        "any_id", "any_type_name", "is_c_compatible", "unwrap", "min", "max",
        "abs", "add_checked", "sub_checked", "mul_checked", "size_of",
        "align_of", "type_of", "type_name", "type_id", "type_kind",
        "is_zeroable", "error_name", "error_message", "panic", "old",
        "type_info", "offset_of"
    };
    static const char *const kinds[] = {
        "boolean", "integer", "float", "rune", "string", "array", "slice",
        "pointer", "optional", "record", "enumeration", "tagged", "function",
        "error_value", "any_value", "raw_pointer", "type_value"
    };
    U32 i, first = 0, s;
    for (i = 0; i < sizeof types / sizeof types[0]; i++)
        univ_sym(types[i].n, SK_CONST, TID_TYPE, VAL_OF_TYPE(types[i].t));
    for (i = 1; i < BI_COUNT; i++)
        univ_sym(builtins[i], SK_BUILTIN, 0, i);
    univ_sym("ok", SK_CONST, TID_ERROR, val_simple(VK_ERROR, TID_ERROR, 0, 0));
    s = univ_sym("System", SK_CONST, 0, 0);
    prog.syms[s].flags |= SF_ALIAS;
    s = univ_sym("Allocator", SK_CONST, 0, 0);
    prog.syms[s].flags |= SF_ALIAS;
    for (i = 0; i < sizeof kinds / sizeof kinds[0]; i++) {
        U32 f = type_add_field(intern_cstr(&prog.ctx.names, kinds[i]), 0, u64_from_ul(i), 0, 1);
        if (i == 0)
            first = f;
    }
    type_set_members(TID_TYPEKIND, first, sizeof kinds / sizeof kinds[0]);
    TYPE(TID_TYPEKIND)->c = TID_U32;
    ck.names_main = intern_cstr(&prog.ctx.names, "main");
    ck.names_blank = intern_cstr(&prog.ctx.names, "_");
    ck.names_system = intern_cstr(&prog.ctx.names, "System");
    ck.names_allocator = intern_cstr(&prog.ctx.names, "Allocator");
}

static void resolve_aliases(void)
{
    U32 names[2], i;
    names[0] = ck.names_system;
    names[1] = ck.names_allocator;
    for (i = 0; i < 2; i++) {
        U32 u = prog.univ[names[i]];
        prog.syms[u].val = mod_lookup(prog.core_module, names[i]);
    }
}

/* ---- whole-program passes ---- */

static void alloc_annotations(void)
{
    U32 i;
    if (!prog.nanns) {
        prog.anns = (AnnSet *)grow_array(0, &prog.capanns, prog.nfiles + 16, sizeof(AnnSet));
        memset(&prog.anns[0], 0, sizeof(AnnSet));
        prog.nanns = 1;
    }
    for (i = 1; i < prog.nfiles; i++) {
        File *f = prog.files[i];
        AnnSet *a;
        if (f->broken)
            continue;
        f->ann = ann_new(i, 0, f->ast.nnodes);
        a = &prog.anns[f->ann];
        /* the file's own view of its base set (dump-types, tools) */
        f->ann_type = a->type;
        f->ann_val = a->val;
        f->ann_ref = a->ref;
        f->ann_kind = a->kind;
        f->ann_conv = a->conv;
    }
}

static int same_str(Str a, Str b)
{
    return a.len == b.len && memcmp(a.p, b.p, a.len) == 0;
}

static void check_test_names(void)
{
    U32 i, j;
    for (i = 0; i < prog.ntests; i++) {
        Sym *a = &prog.syms[prog.tests[i]];
        File *fa = prog.files[a->file];
        Str na = fa->strs[fa->ast.nodes[fa->ast.nodes[a->node].a].a];
        for (j = 0; j < i; j++) {
            Sym *b = &prog.syms[prog.tests[j]];
            File *fb = prog.files[b->file];
            if (b->module == a->module && same_str(na, fb->strs[fb->ast.nodes[fb->ast.nodes[b->node].a].a])) {
                diag_error(fa, fa->toks[fa->ast.nodes[fa->ast.nodes[a->node].a].tok].off, 4, "duplicate test name \"%.*s\" in this module",
                           (int)na.len, na.p);
                a->state = SS_ERROR;
                break;
            }
        }
    }
}

/* Layout of every type; by-value cycles are reported at the type. */
static void layout_all(void)
{
    U32 t;
    for (t = TID_FIRST_FREE; t < tt.n; t++) {
        Type *ty = TYPE(t);
        U32 blocker;
        int rc;
        if (ty->flags & TFL_LAYOUT)
            continue;
        if (type_is_nominal(t) && !(ty->flags & TFL_COMPLETE))
            continue;   /* its declaration failed */
        rc = type_layout(t, &blocker);
        if (rc == LAY_CYCLE || rc == LAY_TOO_BIG) {
            Type *bt = TYPE(blocker);
            File *f = prog.files[bt->file];
            U32 off = bt->file ? f->toks[f->ast.nodes[bt->node].tok].off : 0;
            if (bt->sym)
                off = f->toks[prog.syms[bt->sym].tok].off;
            if (!bt->file)
                continue;
            if (rc == LAY_CYCLE)
                diag_error(f, off, 419, "type '%s' contains itself by value (use a pointer, slice or optional pointer)",
                           type_str(blocker));
            else
                diag_error(f, f->toks[f->ast.nodes[bt->node].tok].off, 420, "type '%s' is too large",
                           type_str(blocker));
            /* stop it from being reported again */
            TYPE(blocker)->flags |= TFL_LAYOUT;
            if (bt->sym)
                prog.syms[bt->sym].state = SS_ERROR;
        }
    }
}

static void check_main(const CheckOptions *opt)
{
    U32 s = mod_lookup(0, ck.names_main), sys, want;
    File *f = prog.files[prog.mods[0].first_file];
    if (!opt->require_main)
        return;
    if (!s) {
        diag_error(f, 0, 2, "the root module must declare 'main :: fn(sys: *System) -> int'");
        return;
    }
    if (prog.syms[s].state != SS_DONE)
        return;
    sys = mod_lookup(prog.core_module, ck.names_system);
    if (!sys || prog.syms[sys].state != SS_DONE || !VAL_IS_TYPE(prog.syms[sys].val))
        return;
    {
        U32 p = type_ptr(VAL_TYPE_OF(prog.syms[sys].val)), r = TID_I64;
        want = type_fn(&p, 1, &r, 1, 0);
    }
    if (prog.syms[s].type != want) {
        File *mf = prog.files[prog.syms[s].file];
        diag_error(mf, mf->toks[prog.syms[s].tok].off, 3,
                   "'main' must have type 'fn(*std/core.System) -> i64' (declare it as 'main :: fn(sys: *System) -> int'), not '%s'",
                   prog.syms[s].flags & SF_GENERIC ? "generic function" : type_str(prog.syms[s].type));
    }
}

static int cmp_canon(const void *a, const void *b)
{
    U32 x = *(const U32 *)a, y = *(const U32 *)b;
    Buf bx, by;
    int r;
    bx.p = by.p = 0;
    bx.n = bx.cap = by.n = by.cap = 0;
    sym_canonical(x, &bx);
    buf_putc(&bx, 0);
    sym_canonical(y, &by);
    buf_putc(&by, 0);
    r = strcmp(bx.p, by.p);
    buf_free(&bx);
    buf_free(&by);
    return r;
}

/* Error declarations are recognised syntactically (spec 10.2: `error "..."`
 * is the entire initialiser of a module-scope constant), so they are
 * numbered before checking and compile-time code sees the final ids. */
static int is_error_decl(U32 s)
{
    Sym *sy = &prog.syms[s];
    File *f;
    Node *nd;
    if (sy->kind != SK_CONST || !(sy->flags & SF_GLOBAL) || (sy->flags & SF_UNIVERSE) || !sy->file)
        return 0;
    f = prog.files[sy->file];
    nd = &f->ast.nodes[sy->node];
    return nd->kind == N_CONST && !nd->b && nd->c && f->ast.nodes[nd->c].kind == N_ERROR_DECL;
}

static void number_errors(void)
{
    U32 s, cap = 0;
    prog.error_syms = (U32 *)grow_array(0, &cap, 16, sizeof(U32));
    prog.nerrors = 0;
    for (s = 1; s < prog.nsyms; s++)
        if (prog.syms[s].kind == SK_CONST && is_error_decl(s)) {
            if (prog.nerrors == cap)
                prog.error_syms = (U32 *)grow_array(prog.error_syms, &cap, prog.nerrors + 1, sizeof(U32));
            prog.error_syms[prog.nerrors++] = s;
        }
    qsort(prog.error_syms, prog.nerrors, sizeof(U32), cmp_canon);
}

U32 error_id(U32 error_sym)
{
    U32 i;
    if (!error_sym)
        return 0;
    for (i = 0; i < prog.nerrors; i++)
        if (prog.error_syms[i] == error_sym)
            return i + 1;
    return 0;
}

static int cmp_type_name(const void *a, const void *b)
{
    U32 x = *(const U32 *)a, y = *(const U32 *)b;
    int r = strcmp(type_str(x), type_str(y));
    return r ? r : (x < y ? -1 : x > y);
}

static void number_types(void)
{
    U32 t, n = 0, *v;
    for (t = 1; t < tt.n; t++)
        if (TYPE(t)->flags & TFL_TYPEID)
            n++;
    v = (U32 *)xmalloc((n + 1) * sizeof(U32));
    n = 0;
    for (t = 1; t < tt.n; t++)
        if (TYPE(t)->flags & TFL_TYPEID)
            v[n++] = t;
    qsort(v, n, sizeof(U32), cmp_type_name);
    for (t = 0; t < n; t++)
        TYPE(v[t])->typeid = t + 1;
    free(v);
}

int check_program(const CheckOptions *opt)
{
    U32 i, s;
    unsigned long errs0 = diag_errors;
    memset(&prog, 0, sizeof prog);
    memset(&ck, 0, sizeof ck);
    ctx_init(&prog.ctx);
    types_init();
    values_init();
    type_name_hook = name_hook;
    sym_alloc();            /* symbol 0 = none */
    prog.funcs = (Func *)grow_array(0, &prog.capfuncs, 64, sizeof(Func));
    memset(&prog.funcs[0], 0, sizeof(Func));
    prog.nfuncs = 1;
    prog.files = (File **)grow_array(0, &prog.capfiles, 16, sizeof(File *));
    prog.file_module = (U32 *)xmalloc(prog.capfiles * sizeof(U32));
    prog.file_module[0] = 0;
    prog.files[0] = 0;
    prog.nfiles = 1;
    {
        U32 dummy = 0;
        job_add(JOB_DECL, 0, 0, 0, 0);  /* job 0 = none */
        ck.qhead = ck.qtail = 0;
        (void)dummy;
    }
    ck.jobs[0].state = JS_DONE;
    setup_universe();
    if (!load_program(opt) || diag_errors != errs0)
        return 0;
    for (i = 1; i < prog.nfiles; i++)
        if (prog.files[i]->broken)
            return 0;
    if (diag_later_errors)
        return 0;   /* v0.later.syntactic: those errors only */
    resolve_aliases();
    {
        U32 n = prog.ctx.names.n + 1, old = prog.univ_cap;
        if (n > prog.univ_cap) {
            prog.univ = (U32 *)grow_array(prog.univ, &prog.univ_cap, n, sizeof(U32));
            memset(prog.univ + old, 0, (prog.univ_cap - old) * sizeof(U32));
        }
        ck.bind = (U32 *)xmalloc(prog.univ_cap * sizeof(U32));
        memset(ck.bind, 0, prog.univ_cap * sizeof(U32));
    }
    alloc_annotations();
    for (s = 1; s < prog.nsyms; s++) {
        Sym *sy = &prog.syms[s];
        if ((sy->kind == SK_CONST || sy->kind == SK_IMPORT || sy->kind == SK_TEST) && sy->file &&
            !(sy->flags & SF_UNIVERSE))
            prog.files[sy->file]->ann_ref[sy->node] = s;
    }
    check_test_names();
    diag_trailer = inst_trailer;
    number_errors();
    ct_init();
    ct_steps = opt->ct_steps ? opt->ct_steps : 1000000000UL;

    /* phase 1: declarations */
    for (s = 1; s < prog.nsyms; s++) {
        Sym *sy = &prog.syms[s];
        if (sy->kind == SK_CONST && (sy->flags & SF_GLOBAL) && !(sy->flags & SF_UNIVERSE) &&
            sy->state == SS_UNRESOLVED)
            job_add(JOB_DECL, s, 0, sy->file, sy->node);
    }
    for (;;) {
        run_queue();
        if (!break_cycles())
            break;
    }
    layout_all();
    /* phase 2: bodies were queued as their declarations finished; tests */
    for (i = 0; i < prog.ntests; i++) {
        Sym *sy = &prog.syms[prog.tests[i]];
        if (sy->state == SS_UNRESOLVED)
            job_add(JOB_TEST, prog.tests[i], 0, sy->file, sy->node);
    }
    for (;;) {
        run_queue();
        if (!break_cycles())
            break;
    }
    ct_requires_pass();
    purity_solve();
    purity_check_sites();
    check_main(opt);
    ct_free();
    diag_trailer = 0;
    number_types();
    return diag_errors == errs0;
}

void check_free(void)
{
    U32 i;
    for (i = 1; i < prog.nfiles; i++) {
        File *f = prog.files[i];
        free((void *)f->path);
        free((void *)f->dpath);
        if (f->src)
            free((void *)f->src);
        file_free(f);
        free(f);
    }
    for (i = 0; i < prog.nmods; i++) {
        free(prog.mods[i].path);
        free(prog.mods[i].dir);
    }
    free(prog.files);
    free(prog.file_module);
    free(prog.mods);
    free(prog.syms);
    free(prog.funcs);
    free(prog.pcalls);
    for (i = prog.nanns; i > 1; i--) {
        free(prog.anns[i - 1].type);
        free(prog.anns[i - 1].kind);
    }
    free(prog.anns);
    free(prog.insts);
    free(prog.iargs);
    free(prog.inames);
    free(prog.itab);
    free(ck.gsyms);
    generic_free();
    local_generic_free();
    free(prog.mtab);
    free(prog.univ);
    free(prog.tests);
    free(prog.error_syms);
    free((void *)prog.std_root);
    free((void *)prog.proj_root);
    free(ck.jobs);
    free(ck.queue);
    free(ck.bind);
    free(ck.ss);
    free(ck.loops);
    free(ck.pending);
    free(ck.edges);
    free(ck.psites);
    free(ck.scratch);
    ctx_free(&prog.ctx);
    types_free();
    values_free();
}
