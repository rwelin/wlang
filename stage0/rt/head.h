/* ==== W runtime, part 1: configuration, types, the 64-bit macro layer ====
 *
 * This text is copied verbatim into every C file produced by
 * `w build --target=c` (stage0/rt/head.h; the second part, the runtime
 * proper, is stage0/rt/body.c).  It is strict C89.  Compile the output with
 * any C89 compiler that meets spec mem.target.c_requirements, e.g.
 *     cc -std=c89 -pedantic-errors -O2 -o prog prog.c -lm
 * Macros the user may define:
 *   -DW_NATIVE_I64   use the compiler's 64-bit integer type (long long)
 *   -DW_EMULATE_I64  emulate 64-bit integers with two 32-bit halves
 *                    (also turns off the GCC overflow builtins)
 *   -DW_NO_BUILTINS  portable overflow checks instead of GCC builtins
 *   -DW_NO_POSIX     C89 library only (clocks via clock()/time(), directory
 *                    listing unsupported, no stack-limit query)
 * By default 64-bit integers are native when the compiler is C99 or later,
 * GCC/Clang (via __extension__), MSVC (__int64), or when long has 64 bits.
 */
#ifndef W_NO_POSIX
#define _POSIX_C_SOURCE 200112L
#endif
#include <stddef.h>
#include <limits.h>
#include <float.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <math.h>
#include <setjmp.h>
#include <time.h>
#ifndef W_NO_POSIX
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/resource.h>
#include <dirent.h>
#endif

#if defined(__GNUC__)
#define W_NORETURN __attribute__((__noreturn__))
#define W_UNUSED __attribute__((__unused__))
#else
#define W_NORETURN
#define W_UNUSED
#endif

/* ---- exact-width integer types (spec mem.target.c_requirements) ---- */
#if CHAR_BIT != 8
#error "W needs 8-bit bytes"
#endif
typedef unsigned char w_u8;
typedef signed char w_i8;
#if USHRT_MAX == 0xFFFF
typedef unsigned short w_u16;
typedef short w_i16;
#else
#error "W needs a 16-bit short"
#endif
#if UINT_MAX == 0xFFFFFFFFUL
typedef unsigned int w_u32;
typedef int w_i32;
#elif ULONG_MAX == 0xFFFFFFFFUL
typedef unsigned long w_u32;
typedef long w_i32;
#else
#error "W needs a 32-bit integer type"
#endif
typedef unsigned char w_bool;
typedef char w_unit;            /* registers of zero-size types */
typedef void (*w_fnptr)(void);  /* every W function value */
typedef void *w_rawptr;         /* rawptr (C void *) */

/* ---- 64-bit integers: native or emulated ---- */
#if !defined(W_EMULATE_I64) && (defined(W_NATIVE_I64) || defined(__GNUC__) || defined(_MSC_VER) || \
    (defined(__STDC_VERSION__) && __STDC_VERSION__ >= 199901L) || ((ULONG_MAX >> 31 >> 31) == 3))
#define W_NATIVE64 1
#if defined(_MSC_VER)
typedef __int64 w_i64;
typedef unsigned __int64 w_u64;
#elif (ULONG_MAX >> 31 >> 31) == 3
typedef long w_i64;
typedef unsigned long w_u64;
#elif defined(__GNUC__)
__extension__ typedef long long w_i64;
__extension__ typedef unsigned long long w_u64;
#else
typedef long long w_i64;
typedef unsigned long long w_u64;
#endif
#else
#define W_NATIVE64 0
/* two little-endian halves; the union gives 8-byte size and alignment */
typedef union w_u64 {
    struct { w_u32 lo, hi; } h;
    void *align_;
} w_u64;
typedef w_u64 w_i64;
#endif

/* GCC/Clang overflow builtins (native mode only). */
#if W_NATIVE64 && !defined(W_NO_BUILTINS) && defined(__GNUC__) && (__GNUC__ >= 5 || defined(__clang__))
#define W_BUILTINS 1
#else
#define W_BUILTINS 0
#endif
/* Truncating signed division is guaranteed by C99, GCC and MSVC; strict
 * C89 leaves the rounding of negative quotients implementation-defined. */
#if defined(__GNUC__) || defined(_MSC_VER) || (defined(__STDC_VERSION__) && __STDC_VERSION__ >= 199901L)
#define W_TRUNCDIV 1
#else
#define W_TRUNCDIV 0
#endif

#define W_I8_MIN (-128)
#define W_I8_MAX 127
#define W_I16_MIN (-32767 - 1)
#define W_I16_MAX 32767
#define W_I32_MIN (-2147483647L - 1)
#define W_I32_MAX 2147483647L

/* ---- layout assumptions, checked at C compile time ---- */
#define W_CHECK(name, cond) typedef char w_check_##name[(cond) ? 1 : -1]
W_CHECK(ptr8, sizeof(void *) == 8);
W_CHECK(fnptr8, sizeof(w_fnptr) == 8);
W_CHECK(u64, sizeof(w_u64) == 8);
W_CHECK(dbl, sizeof(double) == 8 && DBL_MANT_DIG == 53 && DBL_MAX_EXP == 1024);
W_CHECK(flt, sizeof(float) == 4 && FLT_MANT_DIG == 24 && FLT_MAX_EXP == 128);
W_CHECK(twos, (-1 & 3) == 3);
W_CHECK(sizet, sizeof(size_t) == 8);

/* ---- references (spec 14.2) ---- */
typedef struct w_ref { unsigned char *addr; w_u32 gen; w_u32 hoff; } w_ref;
typedef struct w_slice { unsigned char *addr; w_u32 gen; w_u32 hoff; w_u64 len; } w_slice;
typedef struct w_any { unsigned char *addr; w_u32 gen; w_u32 hoff; w_u32 tid; w_u32 pad; } w_any;
typedef struct w_block { w_rawptr addr; w_rawptr header; w_i64 size; } w_block;   /* std/raw.Block */
typedef struct w_file { w_u64 handle; } w_file;                                 /* std/core.File */
typedef struct w_al8 { char c; w_u64 x; } w_al8;
typedef struct w_ald { char c; double x; } w_ald;
typedef struct w_alp { char c; void *x; } w_alp;
W_CHECK(al8, offsetof(w_al8, x) == 8 && offsetof(w_ald, x) == 8 && offsetof(w_alp, x) == 8);
W_CHECK(ref, sizeof(w_ref) == 16 && offsetof(w_ref, gen) == 8 && offsetof(w_ref, hoff) == 12);
W_CHECK(slice, sizeof(w_slice) == 24 && offsetof(w_slice, len) == 16);
W_CHECK(any, sizeof(w_any) == 24 && offsetof(w_any, tid) == 16);
W_CHECK(block, sizeof(w_block) == 24 && offsetof(w_block, size) == 16);

#define W_GEN_RETIRED 0xFFFFFFFFUL
#define W_HF_STATIC 1
#define W_HF_FRAME 2
#define W_HF_POISON 4
#define W_TID_HOST 0xFFFFFFF0UL

/* ---- the 64-bit macro layer ----
 * Constants: W_KS(v) / W_KU(v) for values that fit in a long of 32 bits,
 * W_CS(hi, lo) / W_CU(hi, lo) for any other bit pattern.
 * Values: W_ADDW_S/U W_SUBW_S/U W_MULW_S/U (wrapping), W_AND W_OR W_XOR
 * W_NOT, W_SHL_S/U W_SHR_S/U (count already checked), W_EQ W_NE,
 * W_LT_S/U W_LE_S/U, W_ISNEG W_ISZ, conversions.  Checked operations
 * W_CK_ADD_S64(d, a, b) ... store the wrapped result in d and yield
 * nonzero on overflow. */
#if W_NATIVE64
#define W_KS(v) ((w_i64)(v))
#define W_KU(v) ((w_u64)(v))
#define W_CU(hi, lo) ((w_u64)(((w_u64)(hi) << 16 << 16) | (w_u64)(lo)))
#define W_CS(hi, lo) ((w_i64)W_CU(hi, lo))
#define W_ZERO64 0
#define W_ADDW_U(a, b) ((w_u64)((a) + (b)))
#define W_SUBW_U(a, b) ((w_u64)((a) - (b)))
#define W_MULW_U(a, b) ((w_u64)((a) * (b)))
#define W_ADDW_S(a, b) ((w_i64)((w_u64)(a) + (w_u64)(b)))
#define W_SUBW_S(a, b) ((w_i64)((w_u64)(a) - (w_u64)(b)))
#define W_MULW_S(a, b) ((w_i64)((w_u64)(a) * (w_u64)(b)))
#define W_AND(a, b) ((a) & (b))
#define W_OR(a, b) ((a) | (b))
#define W_XOR(a, b) ((a) ^ (b))
#define W_NOT(a) (~(a))
#define W_SHL_U(a, n) ((w_u64)((a) << (n)))
#define W_SHL_S(a, n) ((w_i64)((w_u64)(a) << (n)))
#define W_SHR_U(a, n) ((w_u64)((a) >> (n)))
#define W_SHR_S(a, n) ((a) < 0 ? (w_i64)~(~(a) >> (n)) : (w_i64)((a) >> (n)))
#define W_EQ(a, b) ((a) == (b))
#define W_NE(a, b) ((a) != (b))
#define W_LT_S(a, b) ((a) < (b))
#define W_LE_S(a, b) ((a) <= (b))
#define W_LT_U(a, b) ((a) < (b))
#define W_LE_U(a, b) ((a) <= (b))
#define W_ISNEG(a) ((a) < 0)
#define W_ISZ(a) ((a) == 0)
#define W_S2U(a) ((w_u64)(a))
#define W_U2S(a) ((w_i64)(a))
#define W_SEXT(x) ((w_i64)(x))          /* narrow signed integer -> i64 */
#define W_ZEXT(x) ((w_u64)(x))          /* narrow unsigned integer -> u64 */
#define W_SEXTU(x) ((w_u64)(w_i64)(x))  /* narrow signed integer -> u64 bits */
#define W_LO32(a) ((w_u32)((a) & 0xFFFFFFFFUL))
#define W_HI32(a) ((w_u32)(((w_u64)(a) >> 16 >> 16) & 0xFFFFFFFFUL))
#define W_SIZE(a) ((size_t)(a))
#define W_OFSIZE(n) ((w_u64)(n))
#define W_F64_OF_S(a) ((double)(a))
#define W_F64_OF_U(a) ((double)(a))
#define W_F32_OF_S(a) ((float)(a))
#define W_F32_OF_U(a) ((float)(a))
#define W_S_OF_F(d) ((w_i64)(d))        /* d integral and in range */
#define W_U_OF_F(d) ((w_u64)(d))
#define W_SDIV64(a, b) w_sdiv64(a, b)
#define W_SREM64(a, b) w_srem64(a, b)
#define W_UDIV64(a, b) ((a) / (b))
#define W_UREM64(a, b) ((a) % (b))
#else
#define W_KS(v) w_e_ks((long)(v))
#define W_KU(v) w_e_ks((long)(v))
#define W_CU(hi, lo) w_e_k((w_u32)(hi), (w_u32)(lo))
#define W_CS(hi, lo) w_e_k((w_u32)(hi), (w_u32)(lo))
#define W_ZERO64 {{0, 0}}
#define W_ADDW_U(a, b) w_e_add(a, b)
#define W_SUBW_U(a, b) w_e_sub(a, b)
#define W_MULW_U(a, b) w_e_mul(a, b)
#define W_ADDW_S(a, b) w_e_add(a, b)
#define W_SUBW_S(a, b) w_e_sub(a, b)
#define W_MULW_S(a, b) w_e_mul(a, b)
#define W_AND(a, b) w_e_and(a, b)
#define W_OR(a, b) w_e_or(a, b)
#define W_XOR(a, b) w_e_xor(a, b)
#define W_NOT(a) w_e_not(a)
#define W_SHL_U(a, n) w_e_shl(a, (unsigned)(n))
#define W_SHL_S(a, n) w_e_shl(a, (unsigned)(n))
#define W_SHR_U(a, n) w_e_shr(a, (unsigned)(n))
#define W_SHR_S(a, n) w_e_sar(a, (unsigned)(n))
#define W_EQ(a, b) w_e_eq(a, b)
#define W_NE(a, b) (!w_e_eq(a, b))
#define W_LT_S(a, b) (w_e_cmps(a, b) < 0)
#define W_LE_S(a, b) (w_e_cmps(a, b) <= 0)
#define W_LT_U(a, b) (w_e_cmpu(a, b) < 0)
#define W_LE_U(a, b) (w_e_cmpu(a, b) <= 0)
#define W_ISNEG(a) (((a).h.hi & 0x80000000UL) != 0)
#define W_ISZ(a) ((a).h.lo == 0 && (a).h.hi == 0)
#define W_S2U(a) (a)
#define W_U2S(a) (a)
#define W_SEXT(x) w_e_ks((long)(x))
#define W_ZEXT(x) w_e_k(0, (w_u32)(x))
#define W_SEXTU(x) w_e_ks((long)(x))
#define W_LO32(a) ((a).h.lo)
#define W_HI32(a) ((a).h.hi)
#define W_SIZE(a) w_e_size(a)
#define W_OFSIZE(n) w_e_ofsize(n)
#define W_F64_OF_S(a) w_e_tof(a, 1, 64)
#define W_F64_OF_U(a) w_e_tof(a, 0, 64)
#define W_F32_OF_S(a) ((float)w_e_tof(a, 1, 32))
#define W_F32_OF_U(a) ((float)w_e_tof(a, 0, 32))
#define W_S_OF_F(d) w_e_off(d)
#define W_U_OF_F(d) w_e_off(d)
#define W_SDIV64(a, b) w_e_div(a, b, 1, 0)
#define W_SREM64(a, b) w_e_div(a, b, 1, 1)
#define W_UDIV64(a, b) w_e_div(a, b, 0, 0)
#define W_UREM64(a, b) w_e_div(a, b, 0, 1)
#endif
/* 64-bit integers at a #foreign call boundary (the C type long on LP64) */
#if W_NATIVE64
#define W_TOC64(x) (x)
#define W_OFC_S64(x) ((w_i64)(x))
#define W_OFC_U64(x) ((w_u64)(x))
typedef w_i64 w_cs64;
typedef w_u64 w_cu64;
#else
#define W_TOC64(x) ((long)W_SIZE(x))
#define W_OFC_S64(x) W_OFSIZE((size_t)(x))
#define W_OFC_U64(x) W_OFSIZE((size_t)(x))
typedef long w_cs64;
typedef unsigned long w_cu64;
#endif
#define W_GT_S(a, b) W_LT_S(b, a)
#define W_GE_S(a, b) W_LE_S(b, a)
#define W_GT_U(a, b) W_LT_U(b, a)
#define W_GE_U(a, b) W_LE_U(b, a)

/* Checked arithmetic: store the wrapped result, yield 1 on overflow. */
#if W_BUILTINS
#define W_CK_ADD(d, a, b) __builtin_add_overflow((a), (b), &(d))
#define W_CK_SUB(d, a, b) __builtin_sub_overflow((a), (b), &(d))
#define W_CK_MUL(d, a, b) __builtin_mul_overflow((a), (b), &(d))
#define W_CK_ADD_I8 W_CK_ADD
#define W_CK_ADD_I16 W_CK_ADD
#define W_CK_ADD_I32 W_CK_ADD
#define W_CK_ADD_I64 W_CK_ADD
#define W_CK_ADD_U8 W_CK_ADD
#define W_CK_ADD_U16 W_CK_ADD
#define W_CK_ADD_U32 W_CK_ADD
#define W_CK_ADD_U64 W_CK_ADD
#define W_CK_SUB_I8 W_CK_SUB
#define W_CK_SUB_I16 W_CK_SUB
#define W_CK_SUB_I32 W_CK_SUB
#define W_CK_SUB_I64 W_CK_SUB
#define W_CK_SUB_U8 W_CK_SUB
#define W_CK_SUB_U16 W_CK_SUB
#define W_CK_SUB_U32 W_CK_SUB
#define W_CK_SUB_U64 W_CK_SUB
#define W_CK_MUL_I8 W_CK_MUL
#define W_CK_MUL_I16 W_CK_MUL
#define W_CK_MUL_I32 W_CK_MUL
#define W_CK_MUL_I64 W_CK_MUL
#define W_CK_MUL_U8 W_CK_MUL
#define W_CK_MUL_U16 W_CK_MUL
#define W_CK_MUL_U32 W_CK_MUL
#define W_CK_MUL_U64 W_CK_MUL
#else
#define W_CK_ADD_I8(d, a, b) w_ck_add_s8(&(d), a, b)
#define W_CK_ADD_I16(d, a, b) w_ck_add_s16(&(d), a, b)
#define W_CK_ADD_I32(d, a, b) w_ck_add_s32(&(d), a, b)
#define W_CK_ADD_I64(d, a, b) w_ck_add_s64(&(d), a, b)
#define W_CK_ADD_U8(d, a, b) w_ck_add_u8(&(d), a, b)
#define W_CK_ADD_U16(d, a, b) w_ck_add_u16(&(d), a, b)
#define W_CK_ADD_U32(d, a, b) w_ck_add_u32(&(d), a, b)
#define W_CK_ADD_U64(d, a, b) w_ck_add_u64(&(d), a, b)
#define W_CK_SUB_I8(d, a, b) w_ck_sub_s8(&(d), a, b)
#define W_CK_SUB_I16(d, a, b) w_ck_sub_s16(&(d), a, b)
#define W_CK_SUB_I32(d, a, b) w_ck_sub_s32(&(d), a, b)
#define W_CK_SUB_I64(d, a, b) w_ck_sub_s64(&(d), a, b)
#define W_CK_SUB_U8(d, a, b) w_ck_sub_u8(&(d), a, b)
#define W_CK_SUB_U16(d, a, b) w_ck_sub_u16(&(d), a, b)
#define W_CK_SUB_U32(d, a, b) w_ck_sub_u32(&(d), a, b)
#define W_CK_SUB_U64(d, a, b) w_ck_sub_u64(&(d), a, b)
#define W_CK_MUL_I8(d, a, b) w_ck_mul_s8(&(d), a, b)
#define W_CK_MUL_I16(d, a, b) w_ck_mul_s16(&(d), a, b)
#define W_CK_MUL_I32(d, a, b) w_ck_mul_s32(&(d), a, b)
#define W_CK_MUL_I64(d, a, b) w_ck_mul_s64(&(d), a, b)
#define W_CK_MUL_U8(d, a, b) w_ck_mul_u8(&(d), a, b)
#define W_CK_MUL_U16(d, a, b) w_ck_mul_u16(&(d), a, b)
#define W_CK_MUL_U32(d, a, b) w_ck_mul_u32(&(d), a, b)
#define W_CK_MUL_U64(d, a, b) w_ck_mul_u64(&(d), a, b)
#endif
/* Truncating signed division and remainder of 8/16/32-bit values. */
#if W_TRUNCDIV
#define W_SDIV32(a, b) ((a) / (b))
#define W_SREM32(a, b) ((a) % (b))
#else
#define W_SDIV32(a, b) w_sdiv32(a, b, 0)
#define W_SREM32(a, b) w_sdiv32(a, b, 1)
#endif

/* ---- raw memory (always through memcpy: strict-aliasing clean) ---- */
#define W_LD(d, r, off) memcpy(&(d), (r).addr + (off), sizeof(d))
#define W_ST(r, off, v) memcpy((r).addr + (off), &(v), sizeof(v))
#define W_STZ(r, off, n) memset((r).addr + (off), 0, n)
/* pointer + offset that never forms null + 0 */
#define W_PADD(p, n) ((n) ? (p) + (n) : (p))

/* ---- runtime interface used by the generated code ---- */
typedef struct w_site {
    w_u32 file, line, col;      /* file: index into w_files */
    w_u32 func;                 /* display name: offset into static data */
    w_u32 func_len;
    w_u32 cond, cond_len;       /* condition text (assert/audit/requires/ensures) */
    w_u8 kind;                  /* 0 other, 1 has condition, 2 requires */
} w_site;

static W_UNUSED w_u32 w_cs;     /* call site of the call in progress (requires, frame) */
static W_UNUSED w_u32 w_us;     /* test builds: innermost call site in user code */
static size_t w_stack_lo;       /* stack probes below this address trap */
static void w_poison(void);     /* the poison function value (spec 5.21) */

typedef struct w_test { w_u32 name, name_len; w_fnptr fn; int sys; } w_test;

#define W_RT static W_UNUSED
/* storage class of the translated W functions: external in a library
 * build (W_LIB), else static */
#ifdef W_LIB
#define W_FN
#else
#define W_FN static
#endif
W_RT void w_trap(w_u32 site, w_u32 msg) W_NORETURN;
W_RT void w_trap_cs(w_u32 site, w_u32 msg, w_u32 cs) W_NORETURN;
W_RT void w_trap1(w_u32 site, w_u32 msg, w_u64 v, int sgn) W_NORETURN;
W_RT void w_trap2(w_u32 site, w_u32 msg, w_i64 a, w_i64 b) W_NORETURN;
W_RT void w_trap3(w_u32 site, w_u32 msg, w_i64 a, w_i64 b, w_i64 c) W_NORETURN;
W_RT void w_trap_stale(w_u32 site, const unsigned char *hdr, w_u32 gen) W_NORETURN;
W_RT void w_trap_tid(w_u32 site, w_u32 have, w_u32 want) W_NORETURN;
W_RT void w_trap_strb(w_u32 site, w_u64 i) W_NORETURN;
W_RT void w_trap_stack(w_u32 site) W_NORETURN;
W_RT void w_trap_internal(const char *what) W_NORETURN;
W_RT void w_trap_k(w_u32 site, const char *kind, const char *msg) W_NORETURN;
W_RT void w_trap_mb(w_u32 site, const char *kind, w_u32 cs) W_NORETURN;
W_RT double w_fcast(double d, double lo, double hi, w_u32 site, int fbits, const char *tname);
W_RT float w_f32(double d);
W_RT double w_fdiv(double a, double b);
W_RT int w_fself(double a, double b, int op);
W_RT double w_fmin(double a, double b);
W_RT double w_fmax(double a, double b);
W_RT double w_fbits(w_u32 hi, w_u32 lo);
W_RT w_u64 w_ptrbits(const void *p);
W_RT void *w_bitsptr(w_u64 v);
W_RT unsigned char *w_frame_enter(w_u32 size, unsigned char **hdr, w_u32 *gen, w_u32 cs);
W_RT void w_frame_exit(unsigned char *box, unsigned char *hdr);
W_RT w_u32 w_rd32(const unsigned char *p);
W_RT w_u64 w_rd64(const unsigned char *p);
W_RT void w_wr32(unsigned char *p, w_u32 v);
W_RT void w_wr64(unsigned char *p, w_u64 v);
W_RT void w_mb_begin(void);
W_RT void w_mb_data(w_u32 off, w_u32 len);
W_RT void w_mb_s(w_i64 v);
W_RT void w_mb_u(w_u64 v);
W_RT void w_mb_f(double d, int bits);
W_RT void w_mb_bool(int b);
W_RT void w_mb_rune(w_u32 r);
W_RT void w_mb_err(w_u32 e);
W_RT void w_mb_cstr(const char *s);
W_RT void w_mb_str(w_slice s, w_u32 site);
W_RT int w_streq(w_slice a, w_slice b, w_u32 site);
W_RT w_slice w_type_name(w_u32 tid);
W_RT w_slice w_error_name(w_u32 e, int msg);
W_RT void w_utf8_decode(w_slice s, w_i64 i, w_u32 site, w_u32 *r, w_i64 *size);
W_RT w_i64 w_fmt_f64(w_slice buf, double x, w_u32 site);
W_RT void w_raw_copy(w_rawptr d, w_rawptr s, w_i64 n, w_u32 site);
W_RT void w_raw_fill(w_rawptr d, w_u8 c, w_i64 n, w_u32 site);
W_RT w_bool w_bump_gen(w_rawptr h);
W_RT w_ref w_make_ref(w_block b, w_u32 site);
W_RT w_rawptr w_raw_header(unsigned char *addr, w_u32 hoff);
W_RT w_u64 w_bits_of_f64(double d);
W_RT double w_f64_of_bits(w_u64 u);
W_RT w_u32 w_bits_of_f32(float f);
W_RT float w_f32_of_bits(w_u32 u);
W_RT void w_init_data(void);
#if W_INSTR
W_RT void w_zone_begin(w_u32 off, w_u32 len);
W_RT void w_zone_end(void);
W_RT void w_count(w_u32 off, w_u32 len, w_i64 amount);
#endif

/* Generation check of reference r (any reference-shaped value). */
#define W_HDR(r) ((r).addr - (r).hoff)
#define W_CHKGEN(r, site) \
    do { if (w_rd32(W_HDR(r)) != (r).gen) w_trap_stale(site, W_HDR(r), (r).gen); } while (0)
/* Stack probe: functions that call compare the address of a local with
 * the stack budget once, at entry. */
#define W_PROBE(v) ((size_t)(v) < w_stack_lo)
/* f64 -> f32 (in range: a plain conversion; else w_f32, no C UB) */
#define W_F32(d) ((d) <= FLT_MAX && (d) >= -FLT_MAX ? (float)(d) : w_f32(d))
/* a static string reference (spec 14.4): data offset, length */
#define W_STR(r, off, n) ((r).addr = W_SD + 96 + (off), (r).gen = 0, (r).hoff = 16 + (off), (r).len = W_KU(n))
/* signed shift right of a 32-bit or narrower value (no implementation-defined >>) */
#define W_SAR32(a, n) ((a) < 0 ? ~(~(a) >> (n)) : (a) >> (n))

/* ---- portable helpers for the checked operations ---- */
#if !W_NATIVE64
static W_UNUSED w_u64 w_e_k(w_u32 hi, w_u32 lo)
{
    w_u64 r;
    r.h.hi = hi & 0xFFFFFFFFUL;
    r.h.lo = lo & 0xFFFFFFFFUL;
    return r;
}
static W_UNUSED w_u64 w_e_ks(long v)
{
    w_u64 r;
    /* |v| < 2^31 */
    if (v < 0) {
        r.h.lo = (w_u32)((0UL - (0UL - (unsigned long)v)) & 0xFFFFFFFFUL);
        r.h.hi = 0xFFFFFFFFUL;
    } else {
        r.h.lo = (w_u32)((unsigned long)v & 0xFFFFFFFFUL);
        r.h.hi = (w_u32)(((unsigned long)v >> 16 >> 16) & 0xFFFFFFFFUL);
    }
    return r;
}
static W_UNUSED w_u64 w_e_add(w_u64 a, w_u64 b)
{
    w_u64 r;
    r.h.lo = (a.h.lo + b.h.lo) & 0xFFFFFFFFUL;
    r.h.hi = (a.h.hi + b.h.hi + (r.h.lo < a.h.lo)) & 0xFFFFFFFFUL;
    return r;
}
static W_UNUSED w_u64 w_e_not(w_u64 a)
{
    a.h.lo = ~a.h.lo & 0xFFFFFFFFUL;
    a.h.hi = ~a.h.hi & 0xFFFFFFFFUL;
    return a;
}
static W_UNUSED w_u64 w_e_sub(w_u64 a, w_u64 b)
{
    return w_e_add(a, w_e_add(w_e_not(b), w_e_k(0, 1)));
}
static W_UNUSED w_u64 w_e_mul(w_u64 a, w_u64 b)
{
    /* 16-bit limbs: every partial product fits in 32 bits */
    w_u32 x[4], y[4], z[4];
    int i, j;
    w_u64 r;
    x[0] = a.h.lo & 0xFFFF; x[1] = a.h.lo >> 16; x[2] = a.h.hi & 0xFFFF; x[3] = a.h.hi >> 16;
    y[0] = b.h.lo & 0xFFFF; y[1] = b.h.lo >> 16; y[2] = b.h.hi & 0xFFFF; y[3] = b.h.hi >> 16;
    z[0] = z[1] = z[2] = z[3] = 0;
    for (i = 0; i < 4; i++) {
        w_u32 carry = 0;
        for (j = 0; i + j < 4; j++) {
            w_u32 t = x[i] * y[j];
            w_u32 s = z[i + j] + (t & 0xFFFF) + carry;
            z[i + j] = s & 0xFFFF;
            carry = (s >> 16) + (t >> 16);
        }
    }
    r.h.lo = (z[0] | (z[1] << 16)) & 0xFFFFFFFFUL;
    r.h.hi = (z[2] | (z[3] << 16)) & 0xFFFFFFFFUL;
    return r;
}
static W_UNUSED w_u64 w_e_and(w_u64 a, w_u64 b) { a.h.lo &= b.h.lo; a.h.hi &= b.h.hi; return a; }
static W_UNUSED w_u64 w_e_or(w_u64 a, w_u64 b) { a.h.lo |= b.h.lo; a.h.hi |= b.h.hi; return a; }
static W_UNUSED w_u64 w_e_xor(w_u64 a, w_u64 b) { a.h.lo ^= b.h.lo; a.h.hi ^= b.h.hi; return a; }
static W_UNUSED w_u64 w_e_shl(w_u64 a, unsigned n)
{
    if (n == 0)
        return a;
    if (n >= 64)
        return w_e_k(0, 0);
    if (n >= 32)
        return w_e_k(a.h.lo << (n - 32), 0);
    return w_e_k((a.h.hi << n) | (a.h.lo >> (32 - n)), a.h.lo << n);
}
static W_UNUSED w_u64 w_e_shr(w_u64 a, unsigned n)
{
    if (n == 0)
        return a;
    if (n >= 64)
        return w_e_k(0, 0);
    if (n >= 32)
        return w_e_k(0, a.h.hi >> (n - 32));
    return w_e_k(a.h.hi >> n, (a.h.lo >> n) | (a.h.hi << (32 - n)));
}
static W_UNUSED w_u64 w_e_sar(w_u64 a, unsigned n)
{
    if (!(a.h.hi & 0x80000000UL))
        return w_e_shr(a, n);
    return w_e_not(w_e_shr(w_e_not(a), n));
}
static W_UNUSED int w_e_eq(w_u64 a, w_u64 b) { return a.h.lo == b.h.lo && a.h.hi == b.h.hi; }
static W_UNUSED int w_e_cmpu(w_u64 a, w_u64 b)
{
    if (a.h.hi != b.h.hi)
        return a.h.hi < b.h.hi ? -1 : 1;
    if (a.h.lo != b.h.lo)
        return a.h.lo < b.h.lo ? -1 : 1;
    return 0;
}
static W_UNUSED int w_e_cmps(w_u64 a, w_u64 b)
{
    a.h.hi ^= 0x80000000UL;
    b.h.hi ^= 0x80000000UL;
    return w_e_cmpu(a, b);
}
static W_UNUSED size_t w_e_size(w_u64 a)
{
    return (size_t)a.h.lo | ((size_t)a.h.hi << 16 << 16);
}
static W_UNUSED w_u64 w_e_ofsize(size_t n)
{
    return w_e_k((w_u32)((n >> 16 >> 16) & 0xFFFFFFFFUL), (w_u32)(n & 0xFFFFFFFFUL));
}
static W_UNUSED w_u64 w_e_neg(w_u64 a) { return w_e_sub(w_e_k(0, 0), a); }
/* unsigned 64-bit division by repeated shifting (b != 0) */
static W_UNUSED void w_e_udivmod(w_u64 a, w_u64 b, w_u64 *q, w_u64 *r)
{
    w_u64 qq = w_e_k(0, 0), rr = w_e_k(0, 0);
    int i;
    for (i = 63; i >= 0; i--) {
        rr = w_e_shl(rr, 1);
        if ((i >= 32 ? a.h.hi >> (i - 32) : a.h.lo >> i) & 1)
            rr.h.lo |= 1;
        if (w_e_cmpu(rr, b) >= 0) {
            rr = w_e_sub(rr, b);
            if (i >= 32)
                qq.h.hi |= 1UL << (i - 32);
            else
                qq.h.lo |= 1UL << i;
        }
    }
    *q = qq;
    *r = rr;
}
static W_UNUSED w_u64 w_e_div(w_u64 a, w_u64 b, int sgn, int rem)
{
    w_u64 q, r;
    int na = sgn && W_ISNEG(a), nb = sgn && W_ISNEG(b);
    w_e_udivmod(na ? w_e_neg(a) : a, nb ? w_e_neg(b) : b, &q, &r);
    if (rem)
        return na ? w_e_neg(r) : r;
    return na != nb ? w_e_neg(q) : q;
}
/* i64/u64 -> double with one rounding (to f64 or, bits 32, to f32) */
static W_UNUSED double w_e_tof(w_u64 v, int sgn, int bits)
{
    int neg = sgn && W_ISNEG(v);
    w_u64 m = neg ? w_e_neg(v) : v;
    double d;
    if (bits == 32 && (m.h.hi >> 21) != 0) {
        unsigned sh = 0;
        w_u64 t = m;
        while (t.h.hi >> 21) {
            t = w_e_shr(t, 1);
            sh++;
        }
        if (!w_e_eq(w_e_shl(t, sh), m))
            t.h.lo |= 1;
        d = (double)t.h.hi * 4294967296.0 + (double)t.h.lo;
        d = (double)(float)d;
        d = ldexp(d, (int)sh);
        d = (double)(float)d;
    } else {
        /* hi * 2^32 and lo are exact: the sum rounds once */
        d = (double)m.h.hi * 4294967296.0 + (double)m.h.lo;
        if (bits == 32)
            d = (double)(float)d;
    }
    return neg ? -d : d;
}
/* integral double in range -> bits */
static W_UNUSED w_u64 w_e_off(double t)
{
    int neg = t < 0;
    w_u64 m;
    if (neg)
        t = -t;
    m = w_e_k((w_u32)floor(t / 4294967296.0), (w_u32)fmod(t, 4294967296.0));
    return neg ? w_e_neg(m) : m;
}
#else
/* native: truncating signed division (C99 semantics on every compiler) */
static W_UNUSED w_i64 w_sdiv64(w_i64 a, w_i64 b)
{
#if W_TRUNCDIV
    return a / b;
#else
    w_u64 ua = a < 0 ? 0 - (w_u64)a : (w_u64)a, ub = b < 0 ? 0 - (w_u64)b : (w_u64)b, q = ua / ub;
    return (a < 0) != (b < 0) ? (w_i64)(0 - q) : (w_i64)q;
#endif
}
static W_UNUSED w_i64 w_srem64(w_i64 a, w_i64 b)
{
#if W_TRUNCDIV
    return a % b;
#else
    w_u64 ua = a < 0 ? 0 - (w_u64)a : (w_u64)a, ub = b < 0 ? 0 - (w_u64)b : (w_u64)b, r = ua % ub;
    return a < 0 ? (w_i64)(0 - r) : (w_i64)r;
#endif
}
#endif
#if !W_TRUNCDIV
static W_UNUSED w_i32 w_sdiv32(w_i32 a, w_i32 b, int rem)
{
    w_u32 ua = a < 0 ? 0 - (w_u32)a : (w_u32)a, ub = b < 0 ? 0 - (w_u32)b : (w_u32)b;
    w_u32 q = ua / ub, r = ua % ub;
    if (rem)
        return a < 0 ? (w_i32)(0 - r) : (w_i32)r;
    return (a < 0) != (b < 0) ? (w_i32)(0 - q) : (w_i32)q;
}
#endif

#if !W_BUILTINS
/* portable overflow-checked arithmetic; *d gets the wrapped result */
#define W_CKN_S(name, T, U, LO, HI, OP, CHK) \
    static W_UNUSED int name(T *d, T a, T b) \
    { \
        int o = CHK; \
        *d = (T)(U)((w_u32)(U)a OP (w_u32)(U)b); \
        return o; \
    }
W_CKN_S(w_ck_add_s8, w_i8, w_u8, W_I8_MIN, W_I8_MAX, +, (int)a + b < W_I8_MIN || (int)a + b > W_I8_MAX)
W_CKN_S(w_ck_add_s16, w_i16, w_u16, W_I16_MIN, W_I16_MAX, +, (w_i32)a + b < W_I16_MIN || (w_i32)a + b > W_I16_MAX)
W_CKN_S(w_ck_add_s32, w_i32, w_u32, W_I32_MIN, W_I32_MAX, +, b > 0 ? a > W_I32_MAX - b : a < W_I32_MIN - b)
W_CKN_S(w_ck_sub_s8, w_i8, w_u8, W_I8_MIN, W_I8_MAX, -, (int)a - b < W_I8_MIN || (int)a - b > W_I8_MAX)
W_CKN_S(w_ck_sub_s16, w_i16, w_u16, W_I16_MIN, W_I16_MAX, -, (w_i32)a - b < W_I16_MIN || (w_i32)a - b > W_I16_MAX)
W_CKN_S(w_ck_sub_s32, w_i32, w_u32, W_I32_MIN, W_I32_MAX, -, b < 0 ? a > W_I32_MAX + b : a < W_I32_MIN + b)
W_CKN_S(w_ck_mul_s8, w_i8, w_u8, W_I8_MIN, W_I8_MAX, *, (int)a * b < W_I8_MIN || (int)a * b > W_I8_MAX)
W_CKN_S(w_ck_mul_s16, w_i16, w_u16, W_I16_MIN, W_I16_MAX, *, (w_i32)a * b < W_I16_MIN || (w_i32)a * b > W_I16_MAX)
W_CKN_S(w_ck_add_u8, w_u8, w_u8, 0, 255, +, (int)a + b > 255)
W_CKN_S(w_ck_add_u16, w_u16, w_u16, 0, 65535, +, (w_u32)a + b > 65535UL)
W_CKN_S(w_ck_add_u32, w_u32, w_u32, 0, 0, +, a > 0xFFFFFFFFUL - b)
W_CKN_S(w_ck_sub_u8, w_u8, w_u8, 0, 255, -, a < b)
W_CKN_S(w_ck_sub_u16, w_u16, w_u16, 0, 65535, -, a < b)
W_CKN_S(w_ck_sub_u32, w_u32, w_u32, 0, 0, -, a < b)
W_CKN_S(w_ck_mul_u8, w_u8, w_u8, 0, 255, *, (int)a * b > 255)
W_CKN_S(w_ck_mul_u16, w_u16, w_u16, 0, 65535, *, (w_u32)a * b > 65535UL)
W_CKN_S(w_ck_mul_u32, w_u32, w_u32, 0, 0, *, a != 0 && b > 0xFFFFFFFFUL / a)
static W_UNUSED int w_ck_mul_s32(w_i32 *d, w_i32 a, w_i32 b)
{
    w_u32 ua = a < 0 ? 0 - (w_u32)a : (w_u32)a, ub = b < 0 ? 0 - (w_u32)b : (w_u32)b;
    w_u32 lim = (a < 0) != (b < 0) ? 0x80000000UL : 0x7FFFFFFFUL;
    *d = (w_i32)(w_u32)((w_u32)a * (w_u32)b);
    return ua != 0 && ub > lim / ua;
}
#if W_NATIVE64
static W_UNUSED int w_ck_add_s64(w_i64 *d, w_i64 a, w_i64 b)
{
    *d = (w_i64)((w_u64)a + (w_u64)b);
    return b > 0 ? a > W_CS(0x7FFFFFFFUL, 0xFFFFFFFFUL) - b : a < W_CS(0x80000000UL, 0) - b;
}
static W_UNUSED int w_ck_sub_s64(w_i64 *d, w_i64 a, w_i64 b)
{
    *d = (w_i64)((w_u64)a - (w_u64)b);
    return b < 0 ? a > W_CS(0x7FFFFFFFUL, 0xFFFFFFFFUL) + b : a < W_CS(0x80000000UL, 0) + b;
}
static W_UNUSED int w_ck_mul_s64(w_i64 *d, w_i64 a, w_i64 b)
{
    w_u64 ua = a < 0 ? 0 - (w_u64)a : (w_u64)a, ub = b < 0 ? 0 - (w_u64)b : (w_u64)b;
    w_u64 lim = (a < 0) != (b < 0) ? W_CU(0x80000000UL, 0) : W_CU(0x7FFFFFFFUL, 0xFFFFFFFFUL);
    *d = (w_i64)((w_u64)a * (w_u64)b);
    return ua != 0 && ub > lim / ua;
}
static W_UNUSED int w_ck_add_u64(w_u64 *d, w_u64 a, w_u64 b) { *d = a + b; return *d < a; }
static W_UNUSED int w_ck_sub_u64(w_u64 *d, w_u64 a, w_u64 b) { *d = a - b; return a < b; }
static W_UNUSED int w_ck_mul_u64(w_u64 *d, w_u64 a, w_u64 b) { *d = a * b; return a != 0 && *d / a != b; }
#else
static W_UNUSED int w_ck_add_u64(w_u64 *d, w_u64 a, w_u64 b) { *d = w_e_add(a, b); return w_e_cmpu(*d, a) < 0; }
static W_UNUSED int w_ck_sub_u64(w_u64 *d, w_u64 a, w_u64 b) { *d = w_e_sub(a, b); return w_e_cmpu(a, b) < 0; }
static W_UNUSED int w_ck_add_s64(w_i64 *d, w_i64 a, w_i64 b)
{
    *d = w_e_add(a, b);
    return W_ISNEG(a) == W_ISNEG(b) && W_ISNEG(*d) != W_ISNEG(a);
}
static W_UNUSED int w_ck_sub_s64(w_i64 *d, w_i64 a, w_i64 b)
{
    *d = w_e_sub(a, b);
    return W_ISNEG(a) != W_ISNEG(b) && W_ISNEG(*d) != W_ISNEG(a);
}
static W_UNUSED int w_ck_mul_u64(w_u64 *d, w_u64 a, w_u64 b)
{
    w_u64 q, r;
    *d = w_e_mul(a, b);
    if (W_ISZ(a))
        return 0;
    w_e_udivmod(*d, a, &q, &r);
    return !w_e_eq(q, b) || !W_ISZ(r);
}
static W_UNUSED int w_ck_mul_s64(w_i64 *d, w_i64 a, w_i64 b)
{
    int na = W_ISNEG(a), nb = W_ISNEG(b);
    w_u64 ua = na ? w_e_neg(a) : a, ub = nb ? w_e_neg(b) : b, p, lim;
    int o = w_ck_mul_u64(&p, ua, ub);
    lim = na != nb ? w_e_k(0x80000000UL, 0) : w_e_k(0x7FFFFFFFUL, 0xFFFFFFFFUL);
    *d = w_e_mul(a, b);
    return o || w_e_cmpu(p, lim) > 0;
}
#endif
#endif
/* ==== end of runtime part 1 ==== */
