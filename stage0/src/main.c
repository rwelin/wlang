/* main.c - the `w` driver for stage0.
 *
 *   w lex <file.w>        print the token stream (shows automatic ';')
 *   w parse [--stats] <file.w>
 *                         parse; exit 0 if the file is syntactically valid,
 *                         1 otherwise (diagnostics on stderr).  --stats
 *                         prints sizes and lex/parse throughput.
 *   w dump-ast <file.w>   print the AST as an s-expression
 *   w check [options] <file-or-dir>
 *                         load, parse and typecheck the program whose root
 *                         module is the directory (or the single file)
 *   w dump-types [options] [--all] <file-or-dir>
 *                         check, then print every declaration's type and
 *                         value and the layout of every named type (std
 *                         modules only with --all)
 *   options: --std DIR    the standard library root (default: $W_STD, else
 *                         <dir of w>/../../std)
 *            --root DIR   the project root for imports (default: the
 *                         directory of the root module)
 *            --lib        do not require 'main' (library / test-only)
 *            --stats      print timing (check)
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
#include "check.h"

extern double load_seconds;
extern unsigned long load_lines;

static void usage(void)
{
    fputs("usage: w lex <file.w>\n"
          "       w parse [--stats] <file.w>\n"
          "       w dump-ast <file.w>\n"
          "       w check [--std DIR] [--root DIR] [--lib] [--stats] <file-or-dir>\n"
          "       w dump-types [--std DIR] [--root DIR] [--all] <file-or-dir>\n", stderr);
    exit(2);
}

static void write_buf(Buf *b);
static double secs(clock_t a, clock_t b);

static char *default_std(const char *argv0)
{
    const char *env = getenv("W_STD"), *slash;
    char *r;
    size_t n;
    if (env && env[0]) {
        r = (char *)xmalloc(strlen(env) + 1);
        strcpy(r, env);
        return r;
    }
    slash = strrchr(argv0, '/');
    n = slash ? (size_t)(slash - argv0) : 1;
    r = (char *)xmalloc(n + 16);
    if (slash)
        memcpy(r, argv0, n);
    else
        r[0] = '.';
    strcpy(r + n, "/../../std");
    return r;
}

static int run_check(int argc, char **argv, int dump)
{
    CheckOptions opt;
    const char *std = 0;
    char *defstd = 0;
    int i, all = 0, stats = 0, ok;
    clock_t t0, t1;
    memset(&opt, 0, sizeof opt);
    opt.require_main = !dump;
    for (i = 2; i < argc; i++) {
        if (strcmp(argv[i], "--std") == 0 && i + 1 < argc)
            std = argv[++i];
        else if (strcmp(argv[i], "--root") == 0 && i + 1 < argc)
            opt.proj_root = argv[++i];
        else if (strcmp(argv[i], "--lib") == 0)
            opt.require_main = 0;
        else if (strcmp(argv[i], "--all") == 0 && dump)
            all = 1;
        else if (strcmp(argv[i], "--stats") == 0)
            stats = 1;
        else if (argv[i][0] == '-' && argv[i][1])
            usage();
        else if (!opt.path)
            opt.path = argv[i];
        else
            usage();
    }
    if (!opt.path)
        usage();
    if (!std)
        std = defstd = default_std(argv[0]);
    opt.std_root = std;
    t0 = clock();
    diag_buffer_begin();
    ok = check_program(&opt);
    diag_buffer_flush();
    t1 = clock();
    if (ok && dump) {
        Buf out;
        out.p = 0;
        out.n = out.cap = 0;
        dump_types(&out, all);
        write_buf(&out);
        buf_free(&out);
    }
    if (stats) {
        double tt = secs(t0, t1), tl = load_seconds;
        printf("lines   %lu\n", load_lines);
        printf("files   %lu\n", (unsigned long)prog.nfiles - 1);
        printf("load    %.3f s  (read + lex + parse)\n", tl);
        printf("check   %.3f s\n", tt - tl);
        printf("total   %.3f s  (%.2f Mlines/s)\n", tt, tt > 0 ? load_lines / tt / 1e6 : 0.0);
    }
    check_free();
    free(defstd);
    return ok ? 0 : 1;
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
    if (strcmp(cmd, "check") == 0 || strcmp(cmd, "dump-types") == 0)
        return run_check(argc, argv, strcmp(cmd, "dump-types") == 0);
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
