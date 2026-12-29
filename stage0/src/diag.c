/* diag.c - error reporting (spec 0.4). */
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include "diag.h"

FILE *diag_out;
unsigned long diag_errors, diag_syntax_errors, diag_later_errors;
static int later_next;   /* the next diag_verror is a syntactic [later] E0001 */
int diag_show_source = 1;
int diag_codes;
void (*diag_trailer)(FILE *out);

typedef struct DiagRec {
    U32 fid, off, seq, line, col;
    int code;
    const char *dpath;
    long start, end;        /* human text in buf_file */
    int later;              /* E0001 for a syntactic [later] construct */
} DiagRec;

static int buffering;
static FILE *buf_file;
static DiagRec *recs;
static U32 nrecs, caprecs;

static FILE *out_stream(void)
{
    return diag_out ? diag_out : stderr;
}

void diag_buffer_begin(void)
{
    buffering = 1;
    buf_file = diag_codes ? 0 : tmpfile();
    nrecs = 0;
    diag_syntax_errors = 0;
    diag_later_errors = 0;
}

static int is_syntax(int code)
{
    return code >= 100 && code < 300;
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

/* diag.format.order: display path (byte-wise), line, column, code. */
static int code_cmp(const void *a, const void *b)
{
    const DiagRec *x = (const DiagRec *)a, *y = (const DiagRec *)b;
    int c = strcmp(x->dpath, y->dpath);
    if (c)
        return c;
    if (x->line != y->line)
        return x->line < y->line ? -1 : 1;
    if (x->col != y->col)
        return x->col < y->col ? -1 : 1;
    return x->code < y->code ? -1 : x->code > y->code;
}

static void put_code_line(FILE *out, const char *dpath, U32 line, U32 col, int code)
{
    fprintf(out, "%s:%lu:%lu: E%04d\n", dpath, (unsigned long)line, (unsigned long)col, code);
}

void diag_buffer_flush(void)
{
    FILE *out = out_stream(), *bf = buf_file;
    U32 i, n = 0;
    char chunk[4096];
    if (!buffering)
        return;
    buffering = 0;
    buf_file = 0;
    if (nrecs > 1)
        qsort(recs, nrecs, sizeof(DiagRec), rec_cmp);
    /* diag.report.syntax_first: keep the first lexical or syntax error of
     * each broken file and nothing else */
    if (diag_syntax_errors) {
        U32 last_fid = U32_MAX;
        for (i = 0; i < nrecs; i++)
            if (is_syntax(recs[i].code) && recs[i].fid != last_fid) {
                last_fid = recs[i].fid;
                recs[n++] = recs[i];
            }
        nrecs = n;
    } else if (diag_later_errors) {
        /* v0.later.syntactic: E0001 at every syntactic [later] construct
         * and nothing else */
        for (i = 0; i < nrecs; i++)
            if (recs[i].later)
                recs[n++] = recs[i];
        nrecs = n;
    }
    if (diag_codes) {
        if (nrecs > 1)
            qsort(recs, nrecs, sizeof(DiagRec), code_cmp);
        for (i = 0; i < nrecs; i++)
            if (i == 0 || code_cmp(&recs[i - 1], &recs[i]) != 0)
                put_code_line(out, recs[i].dpath, recs[i].line, recs[i].col, recs[i].code);
    } else if (bf) {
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
    }
    if (bf)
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

void diag_error(File *f, U32 off, int code, const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    diag_verror(f, off, code, fmt, ap);
    va_end(ap);
}

void diag_plain(const char *fmt, ...)
{
    va_list ap;
    FILE *out = out_stream();
    va_start(ap, fmt);
    fputs("w: error: ", out);
    vfprintf(out, fmt, ap);
    fputc('\n', out);
    va_end(ap);
    diag_errors++;
}

void diag_verror(File *f, U32 off, int code, const char *fmt, va_list ap)
{
    U32 line, col;
    const char *dpath = FILE_DPATH(f);
    FILE *out = buf_file ? buf_file : out_stream();
    long start = buf_file ? ftell(buf_file) : 0;
    if (off > f->len)
        off = f->len;
    file_linecol(f, off, &line, &col);
    diag_errors++;
    if (is_syntax(code))
        diag_syntax_errors++;
    if (later_next)
        diag_later_errors++;
    if (diag_codes) {
        if (!buffering) {
            if (code)
                put_code_line(out, dpath, line, col, code);
            return;
        }
    } else {
        if (code)
            fprintf(out, "%s:%lu:%lu: error[E%04d]: ", dpath, (unsigned long)line, (unsigned long)col, code);
        else
            fprintf(out, "%s:%lu:%lu: error: ", dpath, (unsigned long)line, (unsigned long)col);
        vfprintf(out, fmt, ap);
        fputc('\n', out);
        if (diag_show_source)
            show_line(out, f, off, col);
        if (diag_trailer)
            diag_trailer(out);
    }
    if (buffering) {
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
        recs[nrecs].line = line;
        recs[nrecs].col = col;
        recs[nrecs].code = code;
        recs[nrecs].dpath = dpath;
        recs[nrecs].start = start;
        recs[nrecs].end = buf_file ? ftell(buf_file) : start;
        recs[nrecs].later = later_next;
        nrecs++;
    }
}

void diag_later(File *f, U32 off, const char *msg)
{
    later_next = 1;
    diag_error(f, off, 1, "%s", msg);
    later_next = 0;
}
