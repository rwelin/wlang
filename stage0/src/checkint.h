/* checkint.h - internals shared by the checker's source files.
 *
 * The checker is a work list of jobs (design.md 12.2):
 *   JOB_DECL  resolves one module-scope constant: its type and value (and
 *             for a function its signature; for a nominal type its members)
 *   JOB_BODY  checks one function body (module-level functions and function
 *             literals found in constant initialisers)
 *   JOB_TEST  checks one test block
 * A job that needs a symbol whose job has not finished *suspends*: it
 * longjmps out, all its partial effects (symbols, values, functions, call
 * edges created since it started) are truncated, it is linked into the
 * waiter list of the job it waits for, and it is re-run from the start once
 * that job finishes.  Effects that must survive a restart are idempotent:
 * nominal types are memoised by their AST node, structural types are
 * hash-consed, annotations are overwritten.  A job that hits an error
 * reports it and stops (first error per declaration); jobs waiting for it
 * stop silently.  When the queue is empty and jobs are still waiting, the
 * wait-for graph contains cycles, which are reported.
 *
 * Compile-time execution hook (stage 3): ct_hook_call is called wherever a
 * value can only be obtained by running code (a call to a generic or type
 * function, a call in a constant position, #run).  Stage 2's implementation
 * reports "requires compile-time execution (not yet implemented)".  Stage 3
 * replaces it with: create an evaluation job, record it as the waited-for
 * dependency (ck.wait_job) and suspend exactly like a symbol dependency, so
 * no restructuring is needed.
 */
#ifndef W_CHECKINT_H
#define W_CHECKINT_H

#include <setjmp.h>
#include "check.h"
#include "diag.h"
#include "parser.h"

enum JobKind { JOB_DECL, JOB_BODY, JOB_TEST };
enum JobState { JS_QUEUED, JS_RUNNING, JS_WAITING, JS_DONE, JS_ERROR };

typedef struct Job {
    U8 kind, state;
    U32 sym;            /* JOB_DECL, JOB_TEST */
    U32 func;           /* JOB_BODY, JOB_TEST */
    U32 file, node;
    U32 wait;           /* symbol waited for */
    U32 waiters;        /* first job waiting for this one */
    U32 next_waiter;
} Job;

/* longjmp codes */
enum { JR_SUSPEND = 1, JR_ERROR = 2, JR_SILENT = 3 };

typedef struct Loop {
    U32 node;           /* N_WHILE / N_FOR, or 0 for a defer barrier */
    U32 label;          /* label name id or 0 */
    int broken;
} Loop;

typedef struct FnCtx {
    U32 func;
    U32 type;
    struct FnCtx *outer;
    int unsafe_depth;   /* > 0: unsafe context (spec 14.9) */
    int defer_depth;
    U32 loop_base;      /* first Loop of this function */
    U32 body_node;
    int is_test;
} FnCtx;

typedef struct ScopeEnt {
    U32 name, prev;
} ScopeEnt;

/* Purity: a call that must be to a pure function (from a contract or an
 * assert), checked after the fixpoint. */
typedef struct PureSite {
    U32 func;           /* callee */
    U32 file, tok;      /* call position */
    U32 caller_name;    /* name of the called function as written */
} PureSite;

typedef struct Edge {
    U32 caller, callee;
} Edge;

enum { PURE_NONE, PURE_CONTRACT, PURE_ASSERT };

typedef struct Checker {
    U32 file, module, job;
    File *f;
    Node *nodes;
    Token *toks;
    jmp_buf jb;
    FnCtx *fn;
    int pure;           /* PURE_*: checking a contract or assert expression */
    int in_ensures, in_old;
    U32 wait_sym;
    U32 ct_node;        /* first node needing compile-time execution */
    int const_ctx;      /* evaluating a constant initialiser / type position */

    Job *jobs;
    U32 njobs, capjobs;
    U32 *queue;
    U32 qhead, qtail, capqueue;

    U32 *bind;          /* name id -> innermost local symbol */
    ScopeEnt *ss;
    U32 nss, capss;
    Loop *loops;
    U32 nloops, caploops;

    U32 *pending;       /* Funcs whose body jobs start when this job is done */
    U32 npending, cappending;
    Edge *edges;
    U32 nedges, capedges;
    PureSite *psites;
    U32 npsites, cappsites;
    U32 *scratch;
    U32 nscratch, capscratch;

    U32 names_main, names_blank, names_system, names_allocator;
    U32 errors_before;
} Checker;

extern Checker ck;

/* ---- check.c: jobs, symbols, diagnostics ---- */
void cerr_tok(U32 tok, const char *fmt, ...);
void cerr_node(U32 n, const char *fmt, ...);
void cerr_at(U32 file, U32 off, const char *fmt, ...);
void silent_abort(void);
void suspend_on(U32 sym);
void need_sym(U32 s, U32 use_node);
U32 sym_new(int kind, U32 name, U32 tok, U32 node, U32 type);
const char *nm(U32 name);               /* interned name as a C string */
#define TOKNAME(t) (ck.toks[(t)].aux)
U32 lookup(U32 name);                   /* local, module, universe */
void scope_push_sym(U32 s);             /* binds the symbol's name */
U32 scope_mark(void);
void scope_pop(U32 mark);
void declare_local(U32 s);              /* shadowing check + bind */
void push_scratch(U32 v);
void ann_set(U32 n, U32 type, U32 val);
#define ANN_TYPE(n) (ck.f->ann_type[(n)])
#define ANN_VAL(n) (ck.f->ann_val[(n)])
#define ANN_REF(n) (ck.f->ann_ref[(n)])
#define ANN_KIND(n) (ck.f->ann_kind[(n)])
#define ANN_CONV(n) (ck.f->ann_conv[(n)])
#define ND(n) (ck.nodes[(n)])
#define XL(l) (ck.f->ast.extra[(l)])
#define LLEN(l) (ck.f->ast.extra[(l)])
#define LAT(l, i) (ck.f->ast.extra[(l) + 1 + (i)])
U32 node_off(U32 n);                    /* byte offset of n's first token */
void job_add(int kind, U32 sym, U32 func, U32 file, U32 node);
void ct_hook_call(U32 node, const char *what);  /* never returns */

/* ---- check_type.c: type expressions, nominal types, layout ---- */
U32 eval_type(U32 n);                   /* n must denote a type */
U32 type_expr(U32 n, U32 sym);          /* type syntax node -> type */
void require_complete(U32 t, U32 node);
void require_layout(U32 t, U32 node);
int zeroable(U32 t, U32 node);
U32 fn_signature(U32 n, int for_literal);
int fn_is_generic(U32 n);
int fn_is_typefn(U32 n);
U32 find_field(U32 t, U32 name);        /* index into tt.fields or U32_MAX */
void type_mark_id(U32 t);
void busy_reset(void);

/* ---- check_expr.c ---- */
U32 expr(U32 n, U32 want);
U32 expr_to(U32 n, U32 want, const char *ctx);
void coerce(U32 n, U32 from, U32 want, const char *ctx);
U32 expr_value(U32 n, U32 want);        /* single value; rejects void/tuples */
int is_untyped_lit(U32 n);
U32 strip_paren(U32 n);
int is_blank(U32 n);
U32 try_module(U32 n);                  /* module index + 1 if n names one */
U32 resolve_select_sym(U32 n);          /* module member symbol or 0 */
void check_pure_call(U32 callee_func, U32 call_node);
void record_call_edge(U32 callee);
void mark_impure(int reason, U32 node, U32 rname);
int types_comparable(U32 t);
U32 fold_cast(U32 to, U32 from, U32 v, U32 node);

/* place checking: returns the place's type */
typedef struct Place {
    U32 root;           /* root local variable symbol, or 0 */
    int local_rooted;   /* reached without dereferencing */
} Place;
U32 check_place(U32 n, Place *pl, int reading, const char *what);
int place_of_checked(U32 n, Place *pl);
U32 place_name(U32 n);

/* ---- check_call.c ---- */
U32 check_call(U32 n, U32 want);
U32 check_builtin(U32 n, U32 bi, U32 want);
void check_format(U32 msg, U32 args, const char *what);

/* ---- check_stmt.c ---- */
int check_block(U32 n);
int check_stmt_list(U32 list);
U32 check_fn_body(U32 func);            /* checks the body of a Func */
U32 new_func(U32 n, U32 sym, U32 type);
U32 check_fn_literal(U32 n, U32 sym);   /* nested literal inline */

/* ---- check_decl.c ---- */
void run_decl(U32 sym);
void run_test(U32 sym);
void check_local_const(U32 n);

/* ---- purity.c ---- */
void purity_solve(void);
void purity_check_sites(void);

#endif
