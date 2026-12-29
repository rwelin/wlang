/* ---- W C target runtime, part 1: prelude (compiler/rt/head.h) ----------
 *
 * Strict C89.  Configuration macros (defined by the generated file before
 * this part): W_TEST (test runner instead of main), W_INSTR
 * (instrumentation), W_LIB (no entry point).  User options: W_EMULATE_I64
 * (64-bit integers as two 32-bit halves), W_NATIVE_I64 (force a native
 * 64-bit type), W_NO_POSIX (C89 fallbacks instead of the POSIX hook).
 *
 * Every identifier defined here and in part 2 begins with w_ or W_ (the
 * generated program's functions begin with "wf" and an underscore, its types with t).
 */
#ifndef W_NO_POSIX
#define _POSIX_C_SOURCE 200112L
#endif
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <float.h>
#include <math.h>
#include <setjmp.h>
#include <time.h>
#include <errno.h>
#ifndef W_NO_POSIX
#include <sys/types.h>
#include <sys/stat.h>
#include <dirent.h>
#include <sys/resource.h>
#endif

#if defined(__GNUC__) || defined(__clang__)
#define W_NORET __attribute__((noreturn))
#define W_COLD __attribute__((cold, noinline))
#define W_LIKELY(x) __builtin_expect(!!(x), 1)
#define W_UNLIKELY(x) __builtin_expect(!!(x), 0)
#if !defined(__clang__)
#pragma GCC diagnostic ignored "-Wmaybe-uninitialized"
#pragma GCC diagnostic ignored "-Wunused-but-set-variable"
#pragma GCC diagnostic ignored "-Wunused-variable"
#endif
#pragma GCC diagnostic ignored "-Wbuiltin-declaration-mismatch"
#else
#define W_NORET
#define W_COLD
#define W_LIKELY(x) (x)
#define W_UNLIKELY(x) (x)
#endif

/* ---- assumptions (mem.target.c_requirements) ---- */
#if UCHAR_MAX != 255
#error "the W c target needs 8-bit bytes"
#endif
#if (-1 & 3) != 3
#error "the W c target needs two's complement integers"
#endif
#if FLT_RADIX != 2 || FLT_MANT_DIG != 24 || DBL_MANT_DIG != 53 || FLT_MAX_EXP != 128 || DBL_MAX_EXP != 1024
#error "the W c target needs IEEE 754 float and double"
#endif

typedef signed char w_i8;
typedef unsigned char w_u8;
typedef unsigned char w_bool;
#if SHRT_MAX == 32767 && USHRT_MAX == 65535
typedef short w_i16;
typedef unsigned short w_u16;
#else
#error "the W c target needs a 16-bit short"
#endif
#if INT_MAX == 2147483647 && UINT_MAX == 4294967295U
typedef int w_i32;
typedef unsigned int w_u32;
#elif LONG_MAX == 2147483647 && ULONG_MAX == 4294967295UL
typedef long w_i32;
typedef unsigned long w_u32;
#else
#error "the W c target needs a 32-bit integer type"
#endif
typedef unsigned char *w_rawptr;
typedef void (*w_fnptr)(void);

/* ---- 64-bit integers ----
 * native: long (when it has 64 bits) or __extension__ long long;
 * emulated (W_EMULATE_I64, or no native type): two 32-bit halves. */
#if !defined(W_EMULATE_I64) && (defined(W_NATIVE_I64) || defined(__GNUC__) || (LONG_MAX >> 31 >> 31) == 1)
#define W_NATIVE 1
#if (LONG_MAX >> 31 >> 31) == 1
typedef long w_i64;
typedef unsigned long w_u64;
#else
__extension__ typedef long long w_i64;
__extension__ typedef unsigned long long w_u64;
#endif
#define W_IS(x) ((w_i64)(x))
#define W_IU(x) ((w_u64)(x))
#define W_KS(hi, lo) ((w_i64)(((w_u64)(hi) << 32) | (w_u64)(lo)))
#define W_KU(hi, lo) (((w_u64)(hi) << 32) | (w_u64)(lo))
#define W_INIT_U64(hi, lo) (((w_u64)(hi) << 32) | (w_u64)(lo))
#define W_LO(x) ((w_u32)(x))
#define W_HI(x) ((w_u32)((w_u64)(x) >> 32))
#define W_S2U(x) ((w_u64)(x))
#define W_U2S(x) ((w_i64)(x))
#define W_ADDW_U(a, b) ((a) + (b))
#define W_SUBW_U(a, b) ((a) - (b))
#define W_MULW_U(a, b) ((a) * (b))
#define W_ADDW_S(a, b) ((w_i64)((w_u64)(a) + (w_u64)(b)))
#define W_SUBW_S(a, b) ((w_i64)((w_u64)(a) - (w_u64)(b)))
#define W_MULW_S(a, b) ((w_i64)((w_u64)(a) * (w_u64)(b)))
#define W_NEGW_S(a) ((w_i64)(0 - (w_u64)(a)))
#define W_AND(a, b) ((a) & (b))
#define W_OR(a, b) ((a) | (b))
#define W_XOR(a, b) ((a) ^ (b))
#define W_NOT(a) (~(a))
#define W_SHL_U(a, n) ((a) << (n))
#define W_SHL_S(a, n) ((w_i64)((w_u64)(a) << (n)))
#define W_SHR_U(a, n) ((a) >> (n))
#define W_SHR_S(a, n) ((a) < 0 ? ~(~(a) >> (n)) : (a) >> (n))
#define W_EQ(a, b) ((a) == (b))
#define W_NE(a, b) ((a) != (b))
#define W_LT_S(a, b) ((a) < (b))
#define W_LE_S(a, b) ((a) <= (b))
#define W_GT_S(a, b) ((a) > (b))
#define W_GE_S(a, b) ((a) >= (b))
#define W_LT_U(a, b) ((a) < (b))
#define W_LE_U(a, b) ((a) <= (b))
#define W_GT_U(a, b) ((a) > (b))
#define W_GE_U(a, b) ((a) >= (b))
#define W_DIV_S(a, b) ((a) / (b))
#define W_REM_S(a, b) ((a) % (b))
#define W_DIV_U(a, b) ((a) / (b))
#define W_REM_U(a, b) ((a) % (b))
#define W_ISZ(a) ((a) == 0)
#define W_ISNEG(a) ((a) < 0)
#define W_TOF64_S(a) ((double)(a))
#define W_TOF64_U(a) ((double)(a))
#define W_TOF32_S(a) ((float)(a))
#define W_TOF32_U(a) ((float)(a))
#define W_F2S(d) ((w_i64)(d))
#define W_F2U(d) ((w_u64)(d))
#define W_IDX(a) ((size_t)(a))
#define W_PD(a) ((ptrdiff_t)(a))
#define W_SZ(z) ((w_u64)(z))
#define W_PDS(z) ((w_i64)(z))
#define W_P2U(p) ((w_u64)(size_t)(p))
#define W_U2P(a) ((w_rawptr)(size_t)(a))
#if (defined(__GNUC__) && __GNUC__ >= 5) || defined(__clang__)
#define W_BUILTIN_CK 1
#define W_CK_ADD_S(d, a, b) __builtin_add_overflow((a), (b), &(d))
#define W_CK_SUB_S(d, a, b) __builtin_sub_overflow((a), (b), &(d))
#define W_CK_MUL_S(d, a, b) __builtin_mul_overflow((a), (b), &(d))
#define W_CK_ADD_U(d, a, b) __builtin_add_overflow((a), (b), &(d))
#define W_CK_SUB_U(d, a, b) __builtin_sub_overflow((a), (b), &(d))
#define W_CK_MUL_U(d, a, b) __builtin_mul_overflow((a), (b), &(d))
#else
int w_ck64s(w_i64 *d, int op, w_i64 a, w_i64 b);
int w_ck64u(w_u64 *d, int op, w_u64 a, w_u64 b);
#define W_CK_ADD_S(d, a, b) w_ck64s(&(d), 0, (a), (b))
#define W_CK_SUB_S(d, a, b) w_ck64s(&(d), 1, (a), (b))
#define W_CK_MUL_S(d, a, b) w_ck64s(&(d), 2, (a), (b))
#define W_CK_ADD_U(d, a, b) w_ck64u(&(d), 0, (a), (b))
#define W_CK_SUB_U(d, a, b) w_ck64u(&(d), 1, (a), (b))
#define W_CK_MUL_U(d, a, b) w_ck64u(&(d), 2, (a), (b))
#endif
#else
#define W_EMULATE 1
typedef union { struct { w_u32 lo, hi; } h; void *p; } w_e64;
typedef w_e64 w_i64;
typedef w_e64 w_u64;
w_e64 w_e_k(w_u32 lo, w_u32 hi);
w_e64 w_e_s(w_i32 x);
w_e64 w_e_add(w_e64 a, w_e64 b);
w_e64 w_e_sub(w_e64 a, w_e64 b);
w_e64 w_e_mul(w_e64 a, w_e64 b);
w_e64 w_e_and(w_e64 a, w_e64 b);
w_e64 w_e_or(w_e64 a, w_e64 b);
w_e64 w_e_xor(w_e64 a, w_e64 b);
w_e64 w_e_not(w_e64 a);
w_e64 w_e_shl(w_e64 a, int n);
w_e64 w_e_shr(w_e64 a, int n, int sgn);
int w_e_cmp(w_e64 a, w_e64 b, int sgn);
w_e64 w_e_divrem(w_e64 a, w_e64 b, int sgn, int rem);
int w_e_ck(w_e64 *d, int op, w_e64 a, w_e64 b, int sgn);
double w_e_tof64(w_e64 a, int sgn);
float w_e_tof32(w_e64 a, int sgn);
w_e64 w_e_f2i(double d, int sgn);
size_t w_e_idx(w_e64 a);
ptrdiff_t w_e_pd(w_e64 a);
w_e64 w_e_sz(size_t z);
w_e64 w_e_pds(ptrdiff_t z);
w_e64 w_e_p2u(w_rawptr p);
w_rawptr w_e_u2p(w_e64 a);
#define W_IS(x) w_e_s((w_i32)(x))
#define W_IU(x) w_e_k((w_u32)(x), 0)
#define W_KS(hi, lo) w_e_k((lo), (hi))
#define W_KU(hi, lo) w_e_k((lo), (hi))
#define W_INIT_U64(hi, lo) {{ (lo), (hi) }}
#define W_LO(x) ((x).h.lo)
#define W_HI(x) ((x).h.hi)
#define W_S2U(x) (x)
#define W_U2S(x) (x)
#define W_ADDW_U(a, b) w_e_add((a), (b))
#define W_SUBW_U(a, b) w_e_sub((a), (b))
#define W_MULW_U(a, b) w_e_mul((a), (b))
#define W_ADDW_S(a, b) w_e_add((a), (b))
#define W_SUBW_S(a, b) w_e_sub((a), (b))
#define W_MULW_S(a, b) w_e_mul((a), (b))
#define W_NEGW_S(a) w_e_sub(w_e_k(0, 0), (a))
#define W_AND(a, b) w_e_and((a), (b))
#define W_OR(a, b) w_e_or((a), (b))
#define W_XOR(a, b) w_e_xor((a), (b))
#define W_NOT(a) w_e_not(a)
#define W_SHL_U(a, n) w_e_shl((a), (int)(n))
#define W_SHL_S(a, n) w_e_shl((a), (int)(n))
#define W_SHR_U(a, n) w_e_shr((a), (int)(n), 0)
#define W_SHR_S(a, n) w_e_shr((a), (int)(n), 1)
#define W_EQ(a, b) ((a).h.lo == (b).h.lo && (a).h.hi == (b).h.hi)
#define W_NE(a, b) (!W_EQ(a, b))
#define W_LT_S(a, b) (w_e_cmp((a), (b), 1) < 0)
#define W_LE_S(a, b) (w_e_cmp((a), (b), 1) <= 0)
#define W_GT_S(a, b) (w_e_cmp((a), (b), 1) > 0)
#define W_GE_S(a, b) (w_e_cmp((a), (b), 1) >= 0)
#define W_LT_U(a, b) (w_e_cmp((a), (b), 0) < 0)
#define W_LE_U(a, b) (w_e_cmp((a), (b), 0) <= 0)
#define W_GT_U(a, b) (w_e_cmp((a), (b), 0) > 0)
#define W_GE_U(a, b) (w_e_cmp((a), (b), 0) >= 0)
#define W_DIV_S(a, b) w_e_divrem((a), (b), 1, 0)
#define W_REM_S(a, b) w_e_divrem((a), (b), 1, 1)
#define W_DIV_U(a, b) w_e_divrem((a), (b), 0, 0)
#define W_REM_U(a, b) w_e_divrem((a), (b), 0, 1)
#define W_ISZ(a) ((a).h.lo == 0 && (a).h.hi == 0)
#define W_ISNEG(a) (((a).h.hi & 0x80000000U) != 0)
#define W_TOF64_S(a) w_e_tof64((a), 1)
#define W_TOF64_U(a) w_e_tof64((a), 0)
#define W_TOF32_S(a) w_e_tof32((a), 1)
#define W_TOF32_U(a) w_e_tof32((a), 0)
#define W_F2S(d) w_e_f2i((d), 1)
#define W_F2U(d) w_e_f2i((d), 0)
#define W_IDX(a) w_e_idx(a)
#define W_PD(a) w_e_pd(a)
#define W_SZ(z) w_e_sz(z)
#define W_PDS(z) w_e_pds(z)
#define W_P2U(p) w_e_p2u(p)
#define W_U2P(a) w_e_u2p(a)
#define W_CK_ADD_S(d, a, b) w_e_ck(&(d), 0, (a), (b), 1)
#define W_CK_SUB_S(d, a, b) w_e_ck(&(d), 1, (a), (b), 1)
#define W_CK_MUL_S(d, a, b) w_e_ck(&(d), 2, (a), (b), 1)
#define W_CK_ADD_U(d, a, b) w_e_ck(&(d), 0, (a), (b), 0)
#define W_CK_SUB_U(d, a, b) w_e_ck(&(d), 1, (a), (b), 0)
#define W_CK_MUL_U(d, a, b) w_e_ck(&(d), 2, (a), (b), 0)
#endif
/* #foreign calls: C sees long / unsigned long in both modes */
#ifdef W_NATIVE
#define W_TOC_S(x) ((long)(x))
#define W_TOC_U(x) ((unsigned long)(x))
#define W_OFC_S(x) ((w_i64)(x))
#define W_OFC_U(x) ((w_u64)(x))
#else
long w_e_tol(w_e64 a);
w_e64 w_e_ofl(unsigned long x);
#define W_TOC_S(x) w_e_tol(x)
#define W_TOC_U(x) ((unsigned long)w_e_tol(x))
#define W_OFC_S(x) w_e_ofl((unsigned long)(x))
#define W_OFC_U(x) w_e_ofl(x)
#endif
#define W_MIN_S(a, b) (W_LT_S(a, b) ? (a) : (b))
#define W_MAX_S(a, b) (W_GT_S(a, b) ? (a) : (b))
#define W_MIN_U(a, b) (W_LT_U(a, b) ? (a) : (b))
#define W_MAX_U(a, b) (W_GT_U(a, b) ? (a) : (b))

/* checked arithmetic on the narrower integer types: nonzero on overflow,
 * d gets the wrapped result */
#if (defined(__GNUC__) && __GNUC__ >= 5) || defined(__clang__)
#define W_CK_ADD_N(T, d, a, b) __builtin_add_overflow((a), (b), &(d))
#define W_CK_SUB_N(T, d, a, b) __builtin_sub_overflow((a), (b), &(d))
#define W_CK_MUL_N(T, d, a, b) __builtin_mul_overflow((a), (b), &(d))
#else
int w_ck_n(void *d, int t, int op, long a, long b);
#define W_CK_ADD_N(T, d, a, b) w_ck_n(&(d), W_T_##T, 0, (long)(a), (long)(b))
#define W_CK_SUB_N(T, d, a, b) w_ck_n(&(d), W_T_##T, 1, (long)(a), (long)(b))
#define W_CK_MUL_N(T, d, a, b) w_ck_n(&(d), W_T_##T, 2, (long)(a), (long)(b))
#define W_T_I8 0
#define W_T_I16 1
#define W_T_I32 2
#define W_T_U8 3
#define W_T_U16 4
#define W_T_U32 5
#endif

/* ---- references (mem.ref.layout) ---- */
typedef struct { w_rawptr addr; w_u32 gen; w_u32 hoff; } w_ref;
typedef struct { w_rawptr addr; w_u32 gen; w_u32 hoff; w_u64 len; } w_slice;
typedef struct { w_rawptr addr; w_u32 gen; w_u32 hoff; w_u32 tid; w_u32 pad; } w_any;
typedef struct { w_rawptr addr; w_rawptr header; w_i64 size; } w_Block;     /* std/raw.Block */
typedef struct { w_u64 handle; } w_File;                                    /* std/core.File */
typedef struct { unsigned char w_z; } w_zst;                                /* zero-size types */
typedef char w_check_ptr[sizeof(void *) == 8 && sizeof(w_ref) == 16 && sizeof(w_slice) == 24 &&
    sizeof(w_any) == 24 && sizeof(w_i64) == 8 && sizeof(w_fnptr) == 8 ? 1 : -1];

/* the generation in the header at h */
#define W_CHKGEN(k, r) do { w_u32 w_g_; memcpy(&w_g_, (r).addr - (r).hoff, 4); \
    if (W_UNLIKELY(w_g_ != (r).gen)) w_trap_stale((k), (r).addr - (r).hoff, (r).gen); } while (0)
#define W_RETIRED 0xFFFFFFFFU
#define W_HOST_TID 0xFFFFFFF0U

typedef struct { w_u32 kind, kindn, loc, locn, fn, fnn, cond, condn; } w_site_t;   /* texts in w_tx */

/* runtime entry points used by the generated code (part 2) */
extern w_u32 w_cs;              /* call site of the current call (requires, frame region, runtime capabilities) */
extern w_u32 w_us;              /* innermost user call site (test builds: leak reports) */
extern size_t w_stack_lim;      /* stack budget (address below which calls trap) */
extern w_u32 w_fr_g, w_fr_h;    /* frame_enter results: generation, hoff of the boxes */
w_u32 w_hgen(const unsigned char *h);
W_NORET void w_trap(w_u32 k, w_u32 moff, w_u32 mlen) W_COLD;
W_NORET void w_trap_cs(w_u32 k, w_u32 moff, w_u32 mlen, w_u32 cs) W_COLD;
W_NORET void w_trap_bounds(w_u32 k, w_u64 i, int sgn, w_u64 n) W_COLD;
W_NORET void w_trap_slice(w_u32 k, w_u64 lo, w_u64 hi, w_u64 n) W_COLD;
W_NORET void w_trap_strb(w_u32 k, w_u64 i) W_COLD;
W_NORET void w_trap_stale(w_u32 k, const unsigned char *h, w_u32 gen) W_COLD;
W_NORET void w_trap_shift(w_u32 k, w_u64 n, int sgn, w_u32 toff, w_u32 tlen) W_COLD;
W_NORET void w_trap_cast(w_u32 k, w_u64 v, int sgn, int why, w_u32 toff, w_u32 tlen) W_COLD;
W_NORET void w_trap_fcast(w_u32 k, double v, int bits, int nan, w_u32 toff, w_u32 tlen) W_COLD;
W_NORET void w_trap_any(w_u32 k, w_u32 have, w_u32 want) W_COLD;
W_NORET void w_trap_msg(w_u32 k) W_COLD;
W_NORET void w_trap_res(w_u32 k, int frame) W_COLD;
W_NORET void w_trap_invalid(w_u32 k) W_COLD;
W_NORET void w_unreachable(w_u32 k) W_COLD;
W_NORET void w_poison_fn(void) W_COLD;
void w_mb_t(w_u32 off, w_u32 len);
void w_mb_s(w_slice s);
void w_mb_i(w_i64 x);
void w_mb_u(w_u64 x);
void w_mb_f(double x, int bits);
void w_mb_b(int b);
void w_mb_r(w_u32 r);
void w_mb_e(w_u32 e);
int w_streq(w_slice a, w_slice b, w_u32 k);
w_rawptr w_frame_enter(size_t n, w_u32 cs);
void w_frame_exit(void);
w_u32 w_utf8_dec(w_slice s, w_u64 i, w_i64 *size);
w_i64 w_fmt_f64(w_slice buf, double x, w_u32 k);
w_slice w_type_name(w_u32 tid);
w_slice w_error_name(w_u32 e, int message);
float w_f64_to_f32(double d);
double w_fmin(double a, double b);
double w_fmax(double a, double b);
double w_f64_of(w_u32 hi, w_u32 lo);
float w_f32_of(w_u32 bits);
void w_rel_str(void *p, w_u32 at, w_u32 off, w_u32 len);
void w_rel_fn(void *p, w_u32 at, w_fnptr f);
void w_rel_poison(void *p, w_u32 at);
void w_zb(w_u32 off, w_u32 len);
void w_ze(void);
void w_count(w_u32 off, w_u32 len, w_i64 v);
/* stack budget probe at calls that may recurse (W_SPDECL at the start of the function) */
#if defined(__GNUC__) || defined(__clang__)
#define W_SPDECL
#define W_DEEP() ((size_t)__builtin_frame_address(0) < w_stack_lim)
#else
#define W_SPDECL char w_sp;
#define W_DEEP() ((size_t)&w_sp < w_stack_lim)
#endif

/* ---- end of part 1 ---- */
