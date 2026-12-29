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
 *   JOB_INST  checks the body of one instantiation (Inst) and, for a type
 *             function, computes its result
 * Waits are on jobs (Job.wait), so a job can also wait for a function body
 * (compile-time execution needs the callee checked) or an instantiation.
 *
 * Compile-time execution (spec 13, check_ct.c): constant positions (constant
 * initialisers, array lengths, enum values, `$` arguments, case values,
 * #run operands) are checked in constant context; an expression there that
 * did not fold to a value is lowered into a thunk (ir_thunk) and run by the
 * interpreter (ct_value).  If the interpreter needs a function whose body is
 * not checked yet it stops (interp_eval returns 2) and the job suspends on
 * that function's job; it is re-run from the start when that job is done.
 * Traps are compile errors with the trap report and the compile-time call
 * stack.  The interpreter's IR module during checking is a separate
 * compile-time module (irm.ct = 1, audits on), discarded after checking.
 *
 * Generics (spec 12, check_generic.c): at a call of a generic function the
 * caller binds the `$` variables (explicit arguments and pattern matching,
 * evaluating the generic's parameter types in *generic context*: the
 * generic's file and module, with only the bound `$` names visible, see
 * Checker.gmode), computes the instance's signature and looks up the cache
 * (prog.insts, keyed by the generic's N_FN and the argument values).  A new
 * instantiation gets a Func, an annotation set and a JOB_INST, all
 * *persistent*: they survive an abort of the job that created them (see
 * keep_* below).  A call of a type function waits for its JOB_INST.
 */
#ifndef W_CHECKINT_H
#define W_CHECKINT_H

#include <setjmp.h>
#include "check.h"
#include "diag.h"
#include "parser.h"

enum JobKind { JOB_DECL, JOB_BODY, JOB_TEST, JOB_INST };
enum JobState { JS_QUEUED, JS_RUNNING, JS_WAITING, JS_DONE, JS_ERROR };

typedef struct Job {
    U8 kind, state;
    U32 sym;            /* JOB_DECL, JOB_TEST */
    U32 func;           /* JOB_BODY, JOB_TEST */
    U32 file, node;
    U32 inst;           /* JOB_INST */
    U32 wait;           /* job waited for */
    U32 waiters;        /* first job waiting for this one */
    U32 next_waiter;
    U32 evwait;         /* ct.cycle: the function job a compile-time
                         * evaluation of this job waits for, or 0 */
    U32 evfile, evoff;  /* that evaluation's expression (ct_need_func) */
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
    U32 wait_job;       /* JR_SUSPEND: the job waited for */
    int const_ctx;      /* evaluating a constant initialiser / type position:
                         * the node of that position (1: none known) */

    /* the current annotation set (see check.h) */
    U32 ann, alo;
    U32 *at, *av, *ar;
    U8 *ak, *ac;
    U32 inst;           /* Inst being checked (JOB_INST), or 0 */
    /* checking a requires clause: which parameters it uses (spec 9.5,
     * see REQ_* in check_ct.c) */
    int req_track;
    U32 req_mask, req_var_refs, req_var_len;

    /* generic context: names visible are gsyms[gbase .. ngs), then the
     * module scope and the universe (no locals) */
    int gmode;
    U32 gcall_file, gcall_off;  /* gmode: the call being instantiated */
    U32 gfile, gnode;           /* gmode: the generic N_FN whose signature
                                   is evaluated */
    U32 *gsyms;
    U32 ngs, capgs, gbase, gtop;

    /* persistent records created by the running job: on abort, functions
     * and values below these marks are kept */
    U32 keep_funcs, keep_vals, keep_vlist, keep_strs;

    struct Interp *interp;  /* compile-time interpreter */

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

    /* err.detail.where: the type expression node (current file) where
     * Error(D) is permitted, and the detail type found there */
    U32 detail_node, detail_type;
    U32 names_main, names_blank, names_system, names_allocator, names_nodetail;
    U32 errors_before;
} Checker;

extern Checker ck;

/* ---- check.c: jobs, symbols, diagnostics ---- */
void cerr_tok(U32 tok, int code, const char *fmt, ...);
void suspend_job(U32 j);
void ann_enter(U32 ann);
U32 ann_new(U32 file, U32 lo, U32 n);
U32 fn_first_node(U32 fnode);           /* first node of an N_FN subtree */
void cerr_node(U32 n, int code, const char *fmt, ...);
void cerr_at(U32 file, U32 off, int code, const char *fmt, ...);
void silent_abort(void);
void suspend_on(U32 sym);
void need_sym(U32 s, U32 use_node);
U32 sym_new(int kind, U32 name, U32 tok, U32 node, U32 type);
const char *nm(U32 name);               /* interned name as a C string */
#define TOKNAME(t) (ck.toks[(t)].aux)
U32 lookup(U32 name);                   /* local, module, universe */
/* lookup of the identifier node n (N_IDENT or a name token's node):
 * reports E0811 for a reference from a local generic to a block-scope
 * name of its enclosing function (generic.local.scope). */
U32 lookup_ident(U32 n, U32 name);
/* Records the block-scope names visible at the declaration of the local
 * generic (or type function) N_FN fnode of the current file. */
void local_generic_note(U32 fnode);
void local_generic_free(void);
void scope_push_sym(U32 s);             /* binds the symbol's name */
U32 scope_mark(void);
void scope_pop(U32 mark);
void declare_local(U32 s);              /* shadowing check + bind */
void push_scratch(U32 v);
void ann_set(U32 n, U32 type, U32 val);
#define ANN_TYPE(n) (ck.at[(n) - ck.alo])
#define ANN_VAL(n) (ck.av[(n) - ck.alo])
#define ANN_REF(n) (ck.ar[(n) - ck.alo])
#define ANN_KIND(n) (ck.ak[(n) - ck.alo])
#define ANN_CONV(n) (ck.ac[(n) - ck.alo])
#define ND(n) (ck.nodes[(n)])
#define XL(l) (ck.f->ast.extra[(l)])
#define LLEN(l) (ck.f->ast.extra[(l)])
#define LAT(l, i) (ck.f->ast.extra[(l) + 1 + (i)])
U32 node_off(U32 n);                    /* byte offset of n's first token */
U32 job_add(int kind, U32 sym, U32 func, U32 file, U32 node);

/* ---- spec 10.5 error details (check_call.c) ---- */
U32 nodetail_type(U32 node);            /* std/core.NoDetail */
/* the detail type of function type ft if it is an error function (its
 * last result is Error), else 0 */
U32 fn_detail(U32 ft);
/* the function type of the checked call e (parentheses stripped), or 0 */
U32 call_fn_type(U32 e);

/* ---- check_ct.c: compile-time execution ---- */
/* The comptime value of the checked expression n of type t: its folded
 * value, or the result of running it.  Never 0 (errors / suspends). */
U32 ct_value(U32 n, U32 t);
/* Runs IR thunk irf (result type t) at node n; returns the value. */
U32 ct_run(U32 irf, U32 t, U32 n, const char *what);
void ct_need_func(U32 func, U32 node);  /* suspends (or reports) */
void ct_requires_pass(void);            /* spec 9.5 constant-argument clauses */
void req_note_param(U32 s);             /* a parameter use in a requires clause */
#define REQ_VAR_OTHER 0x40000000UL      /* the variadic is used other than len() */
#define REQ_UNKNOWN   0x80000000UL      /* cannot be evaluated from arguments */
void ct_init(void);
extern unsigned long ct_steps;          /* step limit per evaluation */
void ct_free(void);
int val_equal(U32 a, U32 b);
U32 val_hash(U32 v);

/* ---- check_generic.c ---- */
U32 check_generic_call(U32 n, U32 s, U32 want);
void run_inst(U32 inst);
U32 gscope_find(U32 name);
void inst_trailer(FILE *out);

/* ---- check_type.c: type expressions, nominal types, layout ---- */
U32 eval_type(U32 n);                   /* n must denote a type */
U32 eval_last_result(U32 tnode, U32 *detail);   /* spec 10.5 */
U32 type_expr(U32 n, U32 sym);          /* type syntax node -> type */
void require_complete(U32 t, U32 node);
void require_layout(U32 t, U32 node);
int zeroable(U32 t, U32 node);
U32 fn_signature(U32 n, int for_literal);
int fn_is_generic(U32 n);
void check_generic_patterns(U32 fn);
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
int in_unsafe(void);
int const_type_bad(U32 t, int depth);   /* not materialisable (spec 13.3) */
void generic_free(void);
void generic_reset(void);           /* after an aborted job */
U32 callee_name(U32 callee);
void arg_ctx(char *buf, U32 i, U32 callee);
void check_any_arg(U32 a);
U32 call_result_type(U32 ft);
U32 finish_direct_call(U32 n, U32 func, U32 ft);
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
void inst_bind_args(U32 inst);          /* $ names of an instantiation */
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
