/* interpint.h - interpreter internals shared by interp.c (memory, prepared
 * code, execution, traps) and host.c (the System of `w run` / `w test`).
 * docs/ir.md 7 describes the design.
 *
 * Memory model.  A W address is a 64-bit *virtual* address
 * (segment << 32 | offset).  A segment is one host buffer of at most 4 GiB
 * that only the interpreter points into, so it can be reallocated:
 *   1 code     no memory; a function value is (1 << 32 | IR function id);
 *              id 0 is the poison function, HOSTBIT | k host function k
 *   2 static   poison header + its 64 zero bytes, the static header, then
 *              irm.data (string bytes)
 *   3 frame    the frame region: header pool, then the box stack
 *   4 host     objects made by the host (System, capabilities, args, env
 *              strings) under one static header at offset 0
 *   5..        one segment per heap allocation (header at offset 0); free
 *              bumps the generation and releases the payload but keeps the
 *              header (allocator contract I1-I5)
 * Every access translates (segment, offset) and checks it against the
 * segment size, so even wrong unsafe code cannot reach host memory.
 *
 * Registers live in frames on a fixed value stack: integer-class registers
 * as W64 (normalised: sign- or zero-extended to 64 bits), float-class as
 * double, aggregates as bytes in target layout (little-endian).
 */
#ifndef W_INTERPINT_H
#define W_INTERPINT_H

#include <limits.h>
#include <setjmp.h>
#include "base.h"
#include "u64.h"
#include "ir.h"
#include "interp.h"

#if !defined(W_EMULATE_I64) && ULONG_MAX > 0xFFFFFFFFUL && ((ULONG_MAX >> 31) >> 31) == 3
#define W_NATIVE64 1
typedef unsigned long W64;
#else
#define W_NATIVE64 0
typedef U64 W64;
#endif

/* bytes of an integer- or float-class register */
#define SLOT ((U32)((sizeof(W64) + 7) / 8 * 8))

enum { SEG_NONE, SEG_CODE, SEG_STATIC, SEG_FRAME, SEG_HOST, SEG_FIRST_HEAP };
enum { SGK_NONE, SGK_CODE, SGK_STATIC, SGK_FRAME, SGK_HOST, SGK_HEAP };

#define HOSTBIT 0x80000000UL
#define GEN_RETIRED 0xFFFFFFFFUL
#define HF_STATIC 1
#define HF_FRAME 2
#define HF_POISON 4

/* static segment layout */
#define ST_POISON_HDR 0
#define ST_HDR 80
#define ST_DATA 96

/* type id of the data of host capabilities (any_type_name: "host") */
#define TID_HOST 0xFFFFFFF0UL

typedef struct Seg {
    U8 *mem;
    U32 size;       /* accessible bytes */
    U32 cap;
    U8 kind;
    U8 freed;
    U32 owner;      /* heap: allocator instance */
    U32 site;       /* heap: IR site of the allocating call */
    U32 start;      /* heap: offset of the payload */
} Seg;

typedef struct XIns {
    U16 op;
    U16 x;
    U32 d, a, b, c, e;
} XIns;

typedef struct XFunc {
    U32 irf;
    XIns *code;
    U32 ncode;
    U32 frame;          /* frame bytes */
    U32 nparams, nres;
    U32 *poff, *psize;  /* parameter registers */
    U32 *x;             /* operand lists */
    U32 nx, capx;
    W64 *k;             /* integer constants */
    U32 nk, capk;
    double *kf;         /* float constants */
    U32 nkf, capkf;
    U8 *bytes;          /* aggregate constants (relocated) */
    U32 nbytes, capbytes;
} XFunc;

typedef struct Frame {
    XFunc *f;
    U32 pc;             /* resume pc (callers) */
    U32 base;           /* frame base in the value stack */
    U32 res;            /* x index of the caller's result offsets */
    U8 **hres;          /* results for a host caller, or 0 */
    U32 call_site;      /* IR site of the call that made this frame */
    U32 box, hdr;       /* frame region: box base and header offset */
    U32 dslot;          /* spec 10.5: the caller's detail register (stack
                         * offset), or U32_MAX when no detail was requested */
} Frame;

struct Interp {
    Seg *segs;
    U32 nsegs, capsegs;
    U8 *stack;
    U32 capstack;
    Frame *frames;
    U32 nframes, maxframes;
    XFunc **xf;
    U32 capxf;
    /* frame region */
    U32 *fslot;
    U32 capfslot, fdepth;
    U32 pool_next, box_top;
    U32 static_synced;
    /* traps */
    jmp_buf *jb;
    const char *trap_kind;
    char trap_msg[600];
    U32 trap_site, trap_call_site;
    U32 need_func;      /* checker Func an "unsupported" trap waited for */
    Buf report;
    U32 cur_site;       /* site of the host call in progress */
    /* steps (compile time) */
    unsigned long steps, max_steps;
    int ct;             /* compile-time interpreter: reports the call stack */
    /* host */
    U32 host_next;      /* bump pointer in the host segment */
    U32 owner;          /* allocator instance for leak checks */
    int capture;
    Buf cap_out;
    void *files[64];
};

/* ---- interp.c ---- */
Interp *interp_new(void);
void interp_free(Interp *I);
/* Calls W function value fn (IR function or host) with argument and
 * result registers given as byte pointers; nested calls from host code are
 * allowed.  Traps longjmp to the innermost interp_protect. */
void interp_invoke(Interp *I, W64 fn, U8 **args, U8 **res);
/* Runs IR function irf with the given arguments under trap protection.
 * Returns 1, or 0 after a trap (report in I->report; the interpreter is
 * reset to an empty call stack). */
int interp_protect(Interp *I, U32 irf, U8 **args, U8 **res);
void itrap(Interp *I, const char *kind, U32 site, const char *fmt, ...);

W64 vaddr(U32 seg, U32 off);
U8 *vptr(Interp *I, W64 addr, U32 n);       /* traps on an invalid access */
U32 seg_new(Interp *I, int kind, U32 size);
void seg_resize(Interp *I, U32 s, U32 size);

W64 w_k(unsigned long v);
unsigned long w_ul(W64 v);
U32 w_lo(W64 v);
U32 w_hi(W64 v);
W64 w_make(U32 hi, U32 lo);
int w_is_neg(W64 v);
W64 w_add(W64 a, W64 b);
W64 w_sub(W64 a, W64 b);
W64 rd64(const U8 *p);
U32 rd32(const U8 *p);
void wr64(U8 *p, W64 v);
void wr32(U8 *p, U32 v);
W64 reg_w(const U8 *p);         /* integer register */
void set_reg_w(U8 *p, W64 v);
U64 w_to_u64(W64 v);
W64 w_from_u64(U64 v);

/* Checked reference bytes -> memory of n bytes (generation-checked). */
U8 *ref_mem(Interp *I, const U8 *ref, U32 n, U32 site);
void make_ref(U8 *dst, W64 addr, U32 gen, U32 hoff);
/* Heap allocation for host allocators (raw.Block result). */
int heap_alloc(Interp *I, U32 owner, W64 size, W64 align, U8 *block);
void heap_free(Interp *I, U32 owner, const U8 *block);
/* Host segment allocation: returns the offset (8-aligned, zeroed). */
U32 host_alloc(Interp *I, U32 n);
/* A checked reference to host offset off (gen 0). */
void host_ref(U8 *dst, U32 off);
void format_site(Buf *b, U32 site);
/* first IR site of user (root module) code on the call stack, or cur */
U32 user_site(Interp *I, U32 cur);

/* ---- host.c ---- */
typedef void (*HostFn)(Interp *I, U8 **args, U8 **res);
extern const HostFn host_fns[];
extern const U32 host_nfns;
int host_foreign_index(const char *name, U32 len);
void host_foreign_call(Interp *I, int idx, U8 **args, U8 *res);
/* Builds the System for main or a test (test: captured output, empty
 * args, leak-checked allocator owned by I->owner); writes *System. */
void host_system(Interp *I, int argc, char **argv, int test, U8 *sysref);
void host_close_files(Interp *I);

#endif
