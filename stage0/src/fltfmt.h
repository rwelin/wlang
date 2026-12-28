/* fltfmt.h - exact shortest-round-trip float formatting (spec §17.3
 * trap.format.float).  Strict C89; the algorithm is exact (bignum arithmetic
 * on the binary value) and does not depend on the host's printf/strtod. */
#ifndef FLTFMT_H
#define FLTFMT_H

/* Longest possible result is 24 chars ("-1.2345678901234567e-308",
 * "-0.000012345678901234567"); FLT_FMT_MAX leaves room for the NUL. */
#define FLT_FMT_MAX 32

/* Writes the spec §17.3 trap.format.float text of d into out (NUL-terminated,
 * at most 31 chars + NUL) and returns the length. bits is 64 (d is an f64) or
 * 32 (d holds an exactly-representable f32 value; shortest is w.r.t. f32). */
unsigned flt_format(char *out, double d, int bits);

#endif
