/* file.c - File and Ctx lifetime, line table. */
#include <stdlib.h>
#include <string.h>
#include "file.h"

void ctx_init(Ctx *ctx)
{
    int i;
    intern_init(&ctx->names);
    for (i = 0; i < NUM_KEYWORDS; i++) {
        U32 id = intern_cstr(&ctx->names, keyword_names[i]);
        if (id != (U32)(i + 1))
            fatal("keyword interning out of order");
    }
}

void ctx_free(Ctx *ctx)
{
    intern_free(&ctx->names);
}

void file_init(File *f, const char *path, const U8 *src, U32 len)
{
    memset(f, 0, sizeof *f);
    f->path = path;
    f->src = src;
    f->len = len;
}

void file_free(File *f)
{
    free(f->lines);
    free(f->toks);
    free(f->ints);
    free(f->strs);
    arena_free(&f->arena);
    ast_free(&f->ast);
    free(f->ann_type);
    free(f->ann_val);
    free(f->ann_ref);
    free(f->ann_kind);
    free(f->ann_conv);
    f->ann_type = f->ann_val = f->ann_ref = 0;
    f->ann_kind = f->ann_conv = 0;
    f->lines = 0;
    f->toks = 0;
    f->ints = 0;
    f->strs = 0;
}

static void build_lines(File *f)
{
    U32 cap = 0, i;
    f->lines = (U32 *)grow_array(0, &cap, 64, sizeof(U32));
    f->nlines = 0;
    f->lines[f->nlines++] = 0;
    for (i = 0; i < f->len; i++) {
        if (f->src[i] == '\n') {
            if (f->nlines == cap)
                f->lines = (U32 *)grow_array(f->lines, &cap, f->nlines + 1, sizeof(U32));
            f->lines[f->nlines++] = i + 1;
        }
    }
}

void file_linecol(File *f, U32 off, U32 *line, U32 *col)
{
    U32 lo = 0, hi, mid;
    if (!f->lines)
        build_lines(f);
    hi = f->nlines;
    /* find the last line start <= off */
    while (hi - lo > 1) {
        mid = lo + (hi - lo) / 2;
        if (f->lines[mid] <= off)
            lo = mid;
        else
            hi = mid;
    }
    *line = lo + 1;
    *col = off - f->lines[lo] + 1;
}
