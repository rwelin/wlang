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
 *   w build [options] [--target=c] [-o PATH] [--test [--all] | --lib] [--cc=CC] <file-or-dir>
 *                         check, then write the program as one C89 file
 *                         (--target=c; default PATH: NAME.c) or, without
 *                         --target, compile that file with CC (default
 *                         $CC, else cc) into the executable PATH (default
 *                         NAME).  --test builds the test runner (w test)
 *                         instead of main, --lib translates every
 *                         function of the root module and no entry point
 *                         (with --target=c; for the codegen benchmark)
 *                         (stage0 extensions).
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
 *            --ct-steps N the step limit of each compile-time evaluation
 *            --run-steps N (stage0 only) step limit of w run, for fuzzing
 *                         (default 10^9, spec 13.5)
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
#include "ir.h"
#include "interp.h"
#include "cgen.h"

extern double load_seconds;
extern unsigned long load_lines;

static void usage(void)
{
    fputs("usage: w lex <file.w>\n"
          "       w parse [--stats] <file.w>\n"
          "       w dump-ast <file.w>\n"
          "       w check [FLAGS] [--lib] [--stats] <file-or-dir>\n"
          "       w dump-types [FLAGS] [--all] <file-or-dir>\n"
          "       w build [FLAGS] [--target=c] [-o PATH] [--test [--all] | --lib] [--cc=CC] <file-or-dir>\n", stderr);
    fputs("       w dump-ir [FLAGS] [--all] [--stats] <file-or-dir>\n"
          "       w run [FLAGS] <file-or-dir> [args...]\n"
          "       w test [FLAGS] [--all] <file-or-dir>\n"
          "       w eval-consts [FLAGS] <file-or-dir>\n", stderr);
    fputs("FLAGS (each --name=value or --name value):\n"
          "  --std DIR  --root DIR  --diag-format codes|human  --release  --audit on|off\n"
          "  --ct-steps N  --instrument off|zones  --trace-out PATH  --profile-summary PATH|-\n"
          "  --run-steps N (stage0 only: step limit of run/test, for fuzzing)\n", stderr);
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

enum { M_CHECK, M_DUMP_TYPES, M_DUMP_IR, M_RUN, M_TEST, M_EVAL_CONSTS, M_BUILD };

/* build.driver.flag_order: "--name=value" or "--name value".  If argv[*i]
 * is flag `name`, returns its value (consuming the next argument for the
 * second form; a missing value is a usage error) and 0 otherwise. */
static const char *flag_value(int argc, char **argv, int *i, const char *name)
{
    const char *a = argv[*i];
    size_t n = strlen(name);
    if (strncmp(a, name, n) != 0)
        return 0;
    if (a[n] == '=')
        return a + n + 1;
    if (a[n] != 0)
        return 0;
    if (*i + 1 >= argc)
        usage();
    return argv[++*i];
}

/* A driver error (not a diagnostic of the program): exit status 1. */
static int driver_error(int code, const char *fmt, const char *arg)
{
    if (code)
        fprintf(stderr, "w: error[E%04d]: ", code);
    else
        fputs("w: error: ", stderr);
    fprintf(stderr, fmt, arg);
    fputc('\n', stderr);
    return 1;
}

/* default output name: the program's base name without .w */
static char *default_out(const char *path, const char *ext)
{
    const char *b = path, *p;
    size_t n;
    char *r;
    for (p = path; *p; p++)
        if (*p == '/' && p[1])
            b = p + 1;
    n = strlen(b);
    while (n && b[n - 1] == '/')
        n--;
    if (n > 2 && strncmp(b + n - 2, ".w", 2) == 0)
        n -= 2;
    r = (char *)xmalloc(n + strlen(ext) + 2);
    memcpy(r, b, n);
    strcpy(r + n, ext);
    return r;
}

/* w build: the C target (spec 14.11), optionally compiled by a C compiler */
static int build_c(const char *path, const char *out_path, int target_c, const char *cc, int test, int all,
                   int lib, InstrOptions io)
{
    CgenOptions co;
    Buf out;
    FILE *f;
    char *cpath = 0, *def = 0, *cmd;
    int rc = 0;
    memset(&co, 0, sizeof co);
    co.test = test;
    co.all = all;
    co.lib = lib;
    co.instr = io;
    out.p = 0;
    out.n = out.cap = 0;
    if (!cgen_program(&co, &out)) {
        buf_free(&out);
        return 1;
    }
    if (target_c && !cc) {
        if (!out_path)
            out_path = def = default_out(path, ".c");
        cpath = (char *)xmalloc(strlen(out_path) + 1);
        strcpy(cpath, out_path);
    } else {
        if (!out_path)
            out_path = def = default_out(path, "");
        cpath = (char *)xmalloc(strlen(out_path) + 3);
        sprintf(cpath, "%s.c", out_path);
    }
    f = strcmp(cpath, "-") == 0 ? stdout : fopen(cpath, "wb");
    if (!f || (out.n && fwrite(out.p, 1, out.n, f) != out.n) || (f != stdout && fclose(f) != 0)) {
        rc = driver_error(0, "cannot write %s", cpath);
    } else if (!target_c || cc) {
        const char *c = cc ? cc : getenv("CC");
        if (!c || !*c)
            c = "cc";
        cmd = (char *)xmalloc(strlen(c) + strlen(cpath) + strlen(out_path) + 64);
        sprintf(cmd, "%s -std=c89 -O2 -o '%s' '%s' -lm", c, out_path, cpath);
        if (system(cmd) != 0)
            rc = driver_error(0, "the C compiler failed: %s", cmd);
        free(cmd);
    }
    free(cpath);
    free(def);
    buf_free(&out);
    return rc;
}

/* The value of a flag that takes a count N: decimal digits only, else a
 * usage error (spec build.driver.usage). */
static unsigned long count_value(const char *v)
{
    const char *q = v;
    if (!*q)
        usage();
    for (; *q; q++)
        if (*q < '0' || *q > '9')
            usage();
    return strtoul(v, 0, 10);
}

static int run_check(int argc, char **argv, int mode)
{
    CheckOptions opt;
    const char *std = 0, *v;
    char *defstd = 0;
    int i, all = 0, stats = 0, ok, audits = 1, dump = mode == M_DUMP_TYPES, rc = 0;
    int prog_argc = 0, target_c = 0, build_test = 0, build_lib = 0;
    const char *out_path = 0, *cc = 0;
    char **prog_argv = 0;
    clock_t t0, t1;
    InstrOptions io;
    memset(&opt, 0, sizeof opt);
    memset(&io, 0, sizeof io);
    opt.require_main = mode == M_CHECK || mode == M_RUN || mode == M_BUILD;
    for (i = 2; i < argc; i++) {
        if (mode == M_BUILD) {
            if ((v = flag_value(argc, argv, &i, "--target")) != 0) {
                if (strcmp(v, "c") == 0)
                    target_c = 1;
                else if (strcmp(v, "linux-aarch64") == 0 || strcmp(v, "linux-x86_64") == 0)
                    return driver_error(1, "--target=%s is not supported in v0 (use --target=c)", v);
                else
                    usage();
                continue;
            }
            if ((v = flag_value(argc, argv, &i, "-o")) != 0) {
                out_path = v;
                continue;
            }
            if ((v = flag_value(argc, argv, &i, "--cc")) != 0) {
                cc = v;
                continue;
            }
            if (strcmp(argv[i], "--test") == 0) {
                build_test = 1;
                opt.require_main = 0;
                continue;
            }
            if (strcmp(argv[i], "--all") == 0) {
                all = 1;
                continue;
            }
            if (strcmp(argv[i], "--lib") == 0) {
                build_lib = 1;
                opt.require_main = 0;
                continue;
            }
        }
        if ((v = flag_value(argc, argv, &i, "--std")) != 0)
            std = v;
        else if ((v = flag_value(argc, argv, &i, "--root")) != 0)
            opt.proj_root = v;
        else if (strcmp(argv[i], "--lib") == 0)
            opt.require_main = 0;
        else if (strcmp(argv[i], "--all") == 0 && (dump || mode == M_DUMP_IR || mode == M_TEST))
            all = 1;
        else if (strcmp(argv[i], "--stats") == 0)
            stats = 1;
        else if ((v = flag_value(argc, argv, &i, "--ct-steps")) != 0)
            opt.ct_steps = count_value(v);
        else if ((v = flag_value(argc, argv, &i, "--run-steps")) != 0)
            interp_run_steps = count_value(v);
        else if (strcmp(argv[i], "--release") == 0)
            audits = 0;
        else if ((v = flag_value(argc, argv, &i, "--audit")) != 0) {
            if (strcmp(v, "on") == 0)
                audits = 2;
            else if (strcmp(v, "off") == 0)
                audits = -1;
            else
                usage();
        } else if ((v = flag_value(argc, argv, &i, "--diag-format")) != 0) {
            if (strcmp(v, "codes") == 0)
                diag_codes = 1;
            else if (strcmp(v, "human") == 0)
                diag_codes = 0;
            else
                usage();
        } else if ((v = flag_value(argc, argv, &i, "--instrument")) != 0) {
            if (strcmp(v, "zones") == 0)
                io.enabled = 1;
            else if (strcmp(v, "off") == 0)
                io.enabled = 0;
            else if (strcmp(v, "functions") == 0)
                return driver_error(1, "%s is not supported in v0", "--instrument=functions");
            else
                usage();
        } else if ((v = flag_value(argc, argv, &i, "--trace-out")) != 0)
            io.trace_out = v;
        else if ((v = flag_value(argc, argv, &i, "--profile-summary")) != 0)
            io.summary_out = v;
        else if ((v = flag_value(argc, argv, &i, "--profile-compiler")) != 0) {
            (void)v;
            return driver_error(1, "%s is not supported in v0", "--profile-compiler");
        } else if ((v = flag_value(argc, argv, &i, "--profile")) != 0) {
            (void)v;
            return driver_error(1, "%s is not supported in v0", "--profile");
        } else if (argv[i][0] == '-' && argv[i][1] && !opt.path)
            usage();
        else if (!opt.path) {
            opt.path = argv[i];
            if (mode == M_RUN) {
                prog_argc = argc - i;
                prog_argv = argv + i;
                break;
            }
        } else
            usage();
    }
    instr_opts = io;
    opt.all_tests = (mode == M_TEST || (mode == M_BUILD && build_test)) && all;
    audits = audits == 2 ? 1 : audits == -1 ? 0 : audits;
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
    if (ok && mode == M_DUMP_IR) {
        Buf out;
        clock_t l0, l1;
        out.p = 0;
        out.n = out.cap = 0;
        ir_init(audits);
        l0 = clock();
        if (stats) {
            ir_lower_all(1);
        } else {
            ir_dump(&out, all);
            write_buf(&out);
        }
        l1 = clock();
        if (stats)
            printf("lower   %.3f s  (%lu functions, %lu instructions)\n", secs(l0, l1),
                   (unsigned long)irm.nfuncs - 1, (unsigned long)irm.nins);
        buf_free(&out);
        ir_free();
    }
    if (ok && mode == M_RUN) {
        ir_init(audits);
        rc = interp_main(prog_argc, prog_argv);
        ir_free();
    }
    if (ok && mode == M_EVAL_CONSTS) {
        ir_init(audits);
        rc = interp_eval_consts();
        ir_free();
    }
    if (ok && mode == M_TEST) {
        ir_init(audits);
        rc = interp_tests(all);
        ir_free();
    }
    if (ok && mode == M_BUILD) {
        ir_init(audits);
        rc = build_c(opt.path, out_path, target_c, cc, build_test, all, build_lib, io);
        ir_free();
    }
    if (stats) {
        double tt = secs(t0, t1), tl = load_seconds;
        printf("lines   %lu\n", load_lines);
        printf("files   %lu\n", (unsigned long)prog.nfiles - 1);
        printf("load    %.3f s  (read + lex + parse)\n", tl);
        printf("check   %.3f s\n", tt - tl);
        if (prog.ninsts > 1)
            printf("insts   %lu instantiations, %lu functions\n", (unsigned long)prog.ninsts - 1,
                   (unsigned long)prog.nfuncs - 1);
        printf("total   %.3f s  (%.2f Mlines/s)\n", tt, tt > 0 ? load_lines / tt / 1e6 : 0.0);
    }
    check_free();
    free(defstd);
    return ok ? rc : 1;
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
    if (strcmp(cmd, "check") == 0)
        return run_check(argc, argv, M_CHECK);
    if (strcmp(cmd, "dump-types") == 0)
        return run_check(argc, argv, M_DUMP_TYPES);
    if (strcmp(cmd, "dump-ir") == 0)
        return run_check(argc, argv, M_DUMP_IR);
    if (strcmp(cmd, "run") == 0)
        return run_check(argc, argv, M_RUN);
    if (strcmp(cmd, "test") == 0)
        return run_check(argc, argv, M_TEST);
    if (strcmp(cmd, "eval-consts") == 0)
        return run_check(argc, argv, M_EVAL_CONSTS);
    if (strcmp(cmd, "build") == 0)
        return run_check(argc, argv, M_BUILD);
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
