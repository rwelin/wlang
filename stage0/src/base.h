/* base.h - fundamental types and helpers shared by every stage0 module.
 *
 * stage0 is strict C89: no long long, no stdint.h, no inline, no //
 * comments.  Integer widths are derived from <limits.h>.
 */
#ifndef W_BASE_H
#define W_BASE_H

#include <stddef.h>
#include <limits.h>

typedef unsigned char U8;
typedef unsigned short U16;   /* at least 16 bits */

/* U32/I32: an integer type of at least 32 bits, as small as possible so that
 * flat arrays of indices stay compact. */
#if UINT_MAX >= 0xFFFFFFFFUL
typedef unsigned int U32;
typedef int I32;
#else
typedef unsigned long U32;
typedef long I32;
#endif

#define U32_MAX ((U32)0xFFFFFFFFUL)

/* A byte string that is not necessarily NUL-terminated. */
typedef struct Str {
    const char *p;
    U32 len;
} Str;

void fatal(const char *msg);
void *xmalloc(size_t n);
void *xrealloc(void *p, size_t n);

/* Ensures that the array p (with capacity *cap elements of size elem) can
 * hold at least `need` elements; returns the possibly moved array and
 * updates *cap.  Growth is geometric. */
void *grow_array(void *p, U32 *cap, U32 need, size_t elem);

/* Reads a whole file.  On success returns 1, sets *data to a malloc'd buffer
 * of *len bytes followed by one extra NUL byte (a sentinel the lexer relies
 * on).  Files of 2^32-16 bytes or more are rejected. */
int read_file(const char *path, U8 **data, U32 *len);

/* A growable character buffer (used by dumps and diagnostics). */
typedef struct Buf {
    char *p;
    U32 n, cap;
} Buf;

void buf_putc(Buf *b, int c);
void buf_putn(Buf *b, const char *s, U32 n);
void buf_puts(Buf *b, const char *s);
void buf_putul(Buf *b, unsigned long v);
void buf_free(Buf *b);

#endif
