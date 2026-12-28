/* main.c - the `w` driver for stage0.
 *
 *   w lex <file.w>        print the token stream (shows automatic ';')
 *   w parse [--stats] <file.w>
 *                         parse; exit 0 if the file is syntactically valid,
 *                         1 otherwise (diagnostics on stderr).  --stats
 *                         prints sizes and lex/parse throughput.
 *   w dump-ast <file.w>   print the AST as an s-expression
 *
 * Exit status: 0 success, 1 compile error, 2 usage or I/O error.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "file.h"
#include "lexer.h"
#include "parser.h"
#include "diag.h"

static void usage(void)
{
    fputs("usage: w lex <file.w>\n"
          "       w parse [--stats] <file.w>\n"
          "       w dump-ast <file.w>\n", stderr);
    exit(2);
}

static void put_token(Ctx *ctx, File *f, U32 i, Buf *out)
{
    const Token *t = &f->toks[i];
    U32 line, col;
    char num[32];
    file_linecol(f, t->off, &line, &col);
    buf_putul(out, (unsigned long)line);
    buf_putc(out, ':');
    buf_putul(out, (unsigned long)col);
    buf_putc(out, ' ');
    switch (t->kind) {
    case T_IDENT: {
        Str s = intern_str(&ctx->names, t->aux);
        buf_puts(out, "ident ");
        buf_putn(out, s.p, s.len);
        break;
    }
    case T_INT:
        u64_to_dec(f->ints[t->aux], num);
        buf_puts(out, "int ");
        buf_puts(out, num);
        break;
    case T_FLOAT:
        buf_puts(out, "float ");
        buf_putn(out, (const char *)f->src + t->off, t->len);
        break;
    case T_CHAR:
        buf_puts(out, "char ");
        buf_putul(out, (unsigned long)t->aux);
        break;
    case T_STRING: {
        Str s = f->strs[t->aux];
        U32 k;
        buf_puts(out, "string \"");
        for (k = 0; k < s.len; k++) {
            U8 c = (U8)s.p[k];
            if (c == '"' || c == '\\') {
                buf_putc(out, '\\');
                buf_putc(out, c);
            } else if (c == '\n') {
                buf_puts(out, "\\n");
            } else if (c == '\t') {
                buf_puts(out, "\\t");
            } else if (c < 0x20 || c >= 0x7F) {
                static const char hex[] = "0123456789abcdef";
                buf_puts(out, "\\x");
                buf_putc(out, hex[c >> 4]);
                buf_putc(out, hex[c & 15]);
            } else {
                buf_putc(out, c);
            }
        }
        buf_putc(out, '"');
        break;
    }
    case T_SEMI:
        buf_puts(out, (t->flags & TF_AUTO) ? "; auto" : ";");
        break;
    case T_EOF:
        buf_puts(out, "eof");
        break;
    default:
        buf_puts(out, tok_names[t->kind]);
    }
    buf_putc(out, '\n');
}

static void write_buf(Buf *b)
{
    if (b->n)
        fwrite(b->p, 1, b->n, stdout);
}

static double secs(clock_t a, clock_t b)
{
    return (double)(b - a) / (double)CLOCKS_PER_SEC;
}

int main(int argc, char **argv)
{
    const char *cmd, *path = 0;
    int stats = 0, i, rc = 0;
    U8 *data;
    U32 len;
    Ctx ctx;
    File f;
    Buf out;
    clock_t t0, t1, t2;

    if (argc < 3)
        usage();
    cmd = argv[1];
    for (i = 2; i < argc; i++) {
        if (strcmp(argv[i], "--stats") == 0)
            stats = 1;
        else if (argv[i][0] == '-' && argv[i][1])
            usage();
        else if (!path)
            path = argv[i];
        else
            usage();
    }
    if (!path)
        usage();
    if (strcmp(cmd, "lex") && strcmp(cmd, "parse") && strcmp(cmd, "dump-ast"))
        usage();

    if (!read_file(path, &data, &len)) {
        fprintf(stderr, "w: cannot read %s\n", path);
        return 2;
    }
    ctx_init(&ctx);
    file_init(&f, path, data, len);
    out.p = 0;
    out.n = out.cap = 0;

    t0 = clock();
    if (!lex_file(&ctx, &f)) {
        rc = 1;
        goto done;
    }
    t1 = clock();
    if (strcmp(cmd, "lex") == 0) {
        U32 k;
        for (k = 1; k < f.ntoks; k++)
            put_token(&ctx, &f, k, &out);
        write_buf(&out);
        goto done;
    }
    if (!parse_file(&ctx, &f)) {
        rc = 1;
        goto done;
    }
    t2 = clock();
    if (strcmp(cmd, "dump-ast") == 0) {
        ast_dump(&ctx, &f, &out);
        write_buf(&out);
    }
    if (stats) {
        double tl = secs(t0, t1), tp = secs(t1, t2), tt = tl + tp;
        U32 line, col;
        file_linecol(&f, f.len, &line, &col);
        printf("bytes   %lu\nlines   %lu\ntokens  %lu\nnodes   %lu\nnames   %lu\n",
               (unsigned long)f.len, (unsigned long)line, (unsigned long)f.ntoks,
               (unsigned long)f.ast.nnodes, (unsigned long)ctx.names.n - 1);
        printf("lex     %.3f s  (%.1f Mtok/s, %.1f MB/s)\n", tl,
               tl > 0 ? f.ntoks / tl / 1e6 : 0.0, tl > 0 ? f.len / tl / 1e6 : 0.0);
        printf("parse   %.3f s  (%.1f Mtok/s)\n", tp, tp > 0 ? f.ntoks / tp / 1e6 : 0.0);
        printf("total   %.3f s  (%.1f Mtok/s, %.2f Mlines/s, %.1f MB/s)\n", tt,
               tt > 0 ? f.ntoks / tt / 1e6 : 0.0, tt > 0 ? line / tt / 1e6 : 0.0,
               tt > 0 ? f.len / tt / 1e6 : 0.0);
    }

done:
    buf_free(&out);
    file_free(&f);
    ctx_free(&ctx);
    free(data);
    return rc;
}
