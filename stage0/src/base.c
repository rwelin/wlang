/* base.c - allocation, file reading and small buffer helpers. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "base.h"

void fatal(const char *msg)
{
    fprintf(stderr, "w: fatal: %s\n", msg);
    exit(2);
}

void *xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p)
        fatal("out of memory");
    return p;
}

void *xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        fatal("out of memory");
    return p;
}

void *grow_array(void *p, U32 *cap, U32 need, size_t elem)
{
    U32 c = *cap;
    if (need <= c)
        return p;
    if (c < 16)
        c = 16;
    while (c < need) {
        if (c > U32_MAX / 2)
            fatal("array too large");
        c *= 2;
    }
    if ((size_t)c > ((size_t)-1) / elem)
        fatal("array too large");
    *cap = c;
    return xrealloc(p, (size_t)c * elem);
}

int read_file(const char *path, U8 **data, U32 *len)
{
    FILE *fp;
    U8 *buf;
    size_t cap = 65536, n = 0, got;

    fp = fopen(path, "rb");
    if (!fp)
        return 0;
    buf = (U8 *)xmalloc(cap + 1);
    for (;;) {
        got = fread(buf + n, 1, cap - n, fp);
        n += got;
        if (n < cap) {
            if (ferror(fp)) {
                fclose(fp);
                free(buf);
                return 0;
            }
            break;
        }
        if (cap >= (size_t)0xFFFFFFF0UL / 2 + 1) {
            /* would exceed what 32-bit offsets can address */
            fclose(fp);
            free(buf);
            return 0;
        }
        cap *= 2;
        buf = (U8 *)xrealloc(buf, cap + 1);
    }
    fclose(fp);
    if (n >= (size_t)0xFFFFFFF0UL) {
        free(buf);
        return 0;
    }
    buf[n] = 0;
    *data = buf;
    *len = (U32)n;
    return 1;
}

void buf_putn(Buf *b, const char *s, U32 n)
{
    if (b->n + n + 1 > b->cap)
        b->p = (char *)grow_array(b->p, &b->cap, b->n + n + 1, 1);
    if (n > 0)                          /* s may be null when n is 0 */
        memcpy(b->p + b->n, s, n);
    b->n += n;
    b->p[b->n] = 0;
}

void buf_putc(Buf *b, int c)
{
    char ch = (char)c;
    buf_putn(b, &ch, 1);
}

void buf_puts(Buf *b, const char *s)
{
    buf_putn(b, s, (U32)strlen(s));
}

void buf_putul(Buf *b, unsigned long v)
{
    char tmp[32];
    int i = 0;
    do {
        tmp[i++] = (char)('0' + v % 10);
        v /= 10;
    } while (v);
    while (i > 0)
        buf_putc(b, tmp[--i]);
}

void buf_free(Buf *b)
{
    free(b->p);
    b->p = 0;
    b->n = b->cap = 0;
}
