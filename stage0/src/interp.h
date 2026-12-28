/* interp.h - the IR interpreter (docs/ir.md 7). */
#ifndef W_INTERP_H
#define W_INTERP_H
#include "base.h"
/* w run: runs main with a host System; returns the exit status (134 after
 * a trap, whose report went to stderr). */
int interp_main(int argc, char **argv);
/* w test: runs the root module's tests (all: of every project module, in
 * canonical-path order); returns 0 if all passed. */
int interp_tests(int all);

/* Instrumentation (spec 23): --instrument, --trace-out, --profile-summary. */
typedef struct InstrOptions {
    int enabled;                /* --instrument=zones */
    const char *trace_out;      /* --trace-out=PATH or 0 */
    const char *summary_out;    /* --profile-summary=PATH|- or 0 */
} InstrOptions;
extern InstrOptions instr_opts;
/* w eval-consts: interpreter vs constant folder on every root constant. */
int interp_eval_consts(void);

/* Compile-time execution (stage 3b).  An Interp keeps its memory between
 * calls, so one instance serves a whole compilation. */
typedef struct Interp Interp;
Interp *interp_new(void);
void interp_free(Interp *I);
/* Runs the nullary IR function irf (an ir_thunk) and converts its result of
 * type `type` into a checker value (*val; 0 for void).  Returns
 *   1  success
 *   0  trap: interp_report() holds the report
 *   2  a function that is not checked yet was needed: interp_need() is
 *      its Func id; suspend and retry after it is checked
 *  -1  the result cannot be materialised (pointers, slices, any, rawptr,
 *      host functions); interp_report() explains */
int interp_eval(Interp *I, U32 irf, U32 type, U32 *val);
const char *interp_report(Interp *I, U32 *len);
U32 interp_need(Interp *I);
/* After interp_eval returned 0 (a trap): its kind, message and IR site. */
const char *interp_trap_kind(Interp *I);
const char *interp_trap_msg(Interp *I);
U32 interp_trap_site(Interp *I);
/* Optional step limit for compile-time execution (0 = none). */
void interp_set_step_limit(Interp *I, unsigned long steps);
/* w run --run-steps N (stage0 only, for fuzzing): step limit of the run
   (0 = none); exceeding it traps with kind "step limit". */
extern unsigned long interp_run_steps;
/* Marks I as the compiler's interpreter: trap reports show the
 * compile-time call stack. */
void interp_set_ct(Interp *I);
#endif
