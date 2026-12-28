/* u64.h - portable 64-bit integer arithmetic for strict C89.
 *
 * A U64 holds a 64-bit value as two 32-bit halves stored in unsigned long
 * (which C89 guarantees is at least 32 bits; it may be wider, so every
 * operation masks to 32 bits).  The same representation serves signed
 * (two's complement) i64 values: the i64_* functions interpret the bits as
 * signed.  Nothing here assumes the width of long.
 *
 * Invariant: hi and lo are always in [0, 0xFFFFFFFF].
 */
#ifndef W_U64_H
#define W_U64_H

typedef struct U64 {
    unsigned long hi, lo;
} U64;

#define U64_M32 0xFFFFFFFFUL

U64 u64_make(unsigned long hi, unsigned long lo);
U64 u64_from_ul(unsigned long v);   /* full value of v, even if long > 32 bits */
U64 i64_from_l(long v);             /* sign-extended */
unsigned long u64_to_ul(U64 a);     /* truncates to the width of unsigned long */
int u64_fits_ul(U64 a);             /* value representable in unsigned long */

extern const U64 U64_ZERO, U64_ONE, U64_MAX, I64_MIN, I64_MAX;

int u64_is_zero(U64 a);
int u64_eq(U64 a, U64 b);
int u64_cmp(U64 a, U64 b);          /* unsigned: -1, 0, 1 */
int i64_cmp(U64 a, U64 b);          /* signed:   -1, 0, 1 */
int i64_is_neg(U64 a);

/* Wrapping arithmetic (mod 2^64). */
U64 u64_add(U64 a, U64 b);
U64 u64_sub(U64 a, U64 b);
U64 u64_mul(U64 a, U64 b);
U64 i64_neg(U64 a);

/* Overflow-detecting arithmetic: store the wrapped result in *r and return
 * 1 if the mathematical result does not fit (unsigned resp. signed). */
int u64_add_ovf(U64 a, U64 b, U64 *r);
int u64_sub_ovf(U64 a, U64 b, U64 *r);
int u64_mul_ovf(U64 a, U64 b, U64 *r);
int i64_add_ovf(U64 a, U64 b, U64 *r);
int i64_sub_ovf(U64 a, U64 b, U64 *r);
int i64_mul_ovf(U64 a, U64 b, U64 *r);
int i64_neg_ovf(U64 a, U64 *r);

/* Unsigned division.  Returns 0 (and leaves *q, *r untouched) if b == 0,
 * else 1.  q or r may be null. */
int u64_divmod(U64 a, U64 b, U64 *q, U64 *r);
/* Signed division truncating toward zero; remainder has the sign of a.
 * Returns 0 if b == 0, -1 if the quotient overflows (MIN / -1; then
 * *q = MIN, *r = 0), else 1. */
int i64_divmod(U64 a, U64 b, U64 *q, U64 *r);

U64 u64_and(U64 a, U64 b);
U64 u64_or(U64 a, U64 b);
U64 u64_xor(U64 a, U64 b);
U64 u64_not(U64 a);
U64 u64_shl(U64 a, unsigned n);     /* n >= 64 gives 0 */
U64 u64_shr(U64 a, unsigned n);     /* logical; n >= 64 gives 0 */
U64 i64_sar(U64 a, unsigned n);     /* arithmetic; n >= 64 gives 0 or -1 */

/* Truncate to the low `bits` bits (1..64), zero- or sign-extending back. */
U64 u64_trunc(U64 a, unsigned bits);
U64 i64_trunc(U64 a, unsigned bits);
/* Does a fit in an unsigned / signed integer of `bits` bits (1..64)? */
int u64_fits_bits(U64 a, unsigned bits);
int i64_fits_bits(U64 a, unsigned bits);

/* Multiply by a small factor (<= 0xFFFF) and add a small addend (<= 0xFFFF);
 * returns 1 on unsigned overflow.  Used to accumulate literal digits. */
int u64_mul_add_small(U64 *a, unsigned mul, unsigned add);

/* Parses digits in base 2, 8, 10 or 16 (underscores are skipped; no prefix,
 * no sign).  Returns 0 on success, 1 on overflow, 2 on an invalid or missing
 * digit. */
int u64_parse(const char *s, unsigned long len, unsigned base, U64 *out);

/* Formatting into buf, NUL-terminated; returns the length.  buf must hold at
 * least 24 bytes (u64/i64 decimal) or 17 bytes (hex). */
int u64_to_dec(U64 a, char *buf);
int i64_to_dec(U64 a, char *buf);
int u64_to_hex(U64 a, char *buf);   /* lowercase, no prefix, no leading zeros */

#endif
