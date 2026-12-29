/* cgen.h - the C backend: `w build --target=c` (spec 14.11-14.13,
 * design.md 13.1).
 *
 * Translates the IR of the functions reachable from main (or, for a test
 * build, from the tests) into one self-contained strict-C89 translation
 * unit: the runtime prelude (stage0/rt/head.h), the program's types with
 * compile-time layout checks, its static data, one C function per W
 * function, and the runtime (stage0/rt/body.c, the System on C stdio).
 * The interpreter (interp.c) is the reference: a built program's output,
 * exit status and trap reports are byte for byte those of `w run`.
 */
#ifndef W_CGEN_H
#define W_CGEN_H
#include "base.h"
#include "interp.h"

typedef struct CgenOptions {
    int test;                   /* build the test runner (w test) */
    int all;                    /* with test: every project module */
    InstrOptions instr;         /* --instrument=zones, outputs */
    int audits;
    int lib;                    /* stage0: no main; every checked function
                                   of the root module is translated */
} CgenOptions;

/* Writes the C translation unit of the checked program to out.  Returns 1
 * on success, 0 (after a message on stderr) if the program cannot be
 * translated. */
int cgen_program(const CgenOptions *o, Buf *out);

/* Runtime text, generated from stage0/rt by the Makefile (rt_text.c):
 * arrays of lines, ending in a null pointer. */
extern const char *const cg_rt_head[];
extern const char *const cg_rt_fltfmt[];
extern const char *const cg_rt_body[];
#endif
