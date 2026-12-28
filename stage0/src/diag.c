/* diag.c - error reporting. */
#include <stdarg.h>
#include "diag.h"

FILE *diag_out;
unsigned long diag_errors;
int diag_show_source = 1;

static void show_line(FILE *out, File *f, U32 off, U32 col)
{
    U32 start = off - (col - 1), end = start, i;
    while (end < f->len && f->src[end] != '\n' && end - start < 300)
        end++;
    if (end > start && f->src[end - 1] == '\r')
        end--;
    fputs("    ", out);
    for (i = start; i < end; i++) {
        int c = f->src[i];
        fputc((c == '\t' || c >= 0x20) ? c : '?', out);
    }
    fputs("\n    ", out);
    for (i = start; i < off && i < end; i++)
        fputc(f->src[i] == '\t' ? '\t' : ' ', out);
    fputs("^\n", out);
}

void diag_error(File *f, U32 off, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    diag_verror(f, off, fmt, ap);
    va_end(ap);
}

void diag_verror(File *f, U32 off, const char *fmt, va_list ap)
{
    U32 line, col;
    FILE *out = diag_out ? diag_out : stderr;
    if (off > f->len)
        off = f->len;
    file_linecol(f, off, &line, &col);
    fprintf(out, "%s:%lu:%lu: error: ", f->path, (unsigned long)line, (unsigned long)col);
    vfprintf(out, fmt, ap);
    fputc('\n', out);
    if (diag_show_source)
        show_line(out, f, off, col);
    diag_errors++;
}
