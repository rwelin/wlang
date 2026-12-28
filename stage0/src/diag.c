/* diag.c - error reporting. */
#include <stdarg.h>
#include <stdlib.h>
#include "diag.h"

FILE *diag_out;
unsigned long diag_errors;
int diag_show_source = 1;
void (*diag_trailer)(FILE *out);

typedef struct DiagRec {
    U32 fid, off, seq;
    long start, end;
} DiagRec;

static FILE *buf_file;
static DiagRec *recs;
static U32 nrecs, caprecs;

void diag_buffer_begin(void)
{
    buf_file = tmpfile();
    nrecs = 0;
}

static int rec_cmp(const void *a, const void *b)
{
    const DiagRec *x = (const DiagRec *)a, *y = (const DiagRec *)b;
    if (x->fid != y->fid)
        return x->fid < y->fid ? -1 : 1;
    if (x->off != y->off)
        return x->off < y->off ? -1 : 1;
    return x->seq < y->seq ? -1 : x->seq > y->seq;
}

void diag_buffer_flush(void)
{
    FILE *out = diag_out ? diag_out : stderr, *bf = buf_file;
    U32 i;
    char chunk[4096];
    if (!bf)
        return;
    buf_file = 0;
    if (nrecs > 1)
        qsort(recs, nrecs, sizeof(DiagRec), rec_cmp);
    for (i = 0; i < nrecs; i++) {
        long left = recs[i].end - recs[i].start;
        if (fseek(bf, recs[i].start, SEEK_SET) != 0)
            break;
        while (left > 0) {
            size_t want = left > (long)sizeof chunk ? sizeof chunk : (size_t)left;
            size_t got = fread(chunk, 1, want, bf);
            if (got == 0)
                break;
            fwrite(chunk, 1, got, out);
            left -= (long)got;
        }
    }
    fclose(bf);
    free(recs);
    recs = 0;
    nrecs = caprecs = 0;
}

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
    FILE *out = buf_file ? buf_file : diag_out ? diag_out : stderr;
    long start = buf_file ? ftell(buf_file) : 0;
    if (off > f->len)
        off = f->len;
    file_linecol(f, off, &line, &col);
    fprintf(out, "%s:%lu:%lu: error: ", f->path, (unsigned long)line, (unsigned long)col);
    vfprintf(out, fmt, ap);
    fputc('\n', out);
    if (diag_show_source)
        show_line(out, f, off, col);
    if (diag_trailer)
        diag_trailer(out);
    diag_errors++;
    if (buf_file) {
        if (nrecs == caprecs) {
            caprecs = caprecs ? caprecs * 2 : 64;
            recs = (DiagRec *)realloc(recs, caprecs * sizeof(DiagRec));
            if (!recs) {
                fputs("out of memory\n", stderr);
                exit(1);
            }
        }
        recs[nrecs].fid = f->id;
        recs[nrecs].off = off;
        recs[nrecs].seq = nrecs;
        recs[nrecs].start = start;
        recs[nrecs].end = ftell(buf_file);
        nrecs++;
    }
}
