/* fltparse.h - correctly rounded decimal-to-binary conversion of W float
 * literals (spec lex.float.round, expr.untyped.float_value).  Strict C89;
 * exact bignum arithmetic, independent of the host's strtod. */
#ifndef FLTPARSE_H
#define FLTPARSE_H

/* Converts the well-formed FLOAT literal s[0..n) (digits, '_', one '.',
 * an optional exponent; spec 2.9) to the nearest value of the float type
 * with `bits` 32 or 64, ties to even, rounding once from the exact decimal
 * value.  Stores it in *out (for bits 32, a double holding that f32 value)
 * and returns 1, or returns 0 if the rounded value is infinite. */
int flt_parse(const char *s, unsigned long n, int bits, double *out);

#endif
