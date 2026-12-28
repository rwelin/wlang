/* runner.c - golden-file test runner for stage0.
 *
 *   runner [--update] <w-binary> <tmpdir> FILE...
 *
 * FILE is either
 *   - a case file (*.txt) holding many small cases, or
 *   - a W source file (*.w) whose `w dump-ast` output must equal the
 *     neighbouring *.ast file; if a *.check file exists too, the output of
 *     `w check --lib` (stderr, then "exit N") must equal it;
 *   - a directory (given with a trailing '/'), a multi-module program: the
 *     directory is the root module and the project root; its file
 *     `check.out` holds the expected output of `w check` (stderr, then
 *     "exit N") and an optional `types.out` that of `w dump-types`.  An
 *     optional file `args` holds extra options (e.g. --lib).  Paths in the
 *     output are relative to the directory.
 *
 * Case file format:
 *
 *   === MODE NAME [nonl] [esc]
 *   <source lines>
 *   ---
 *   <expected output>
 *
 * MODE is one of
 *   ast   `w dump-ast` must succeed and print the expected output
 *   lex   `w lex` must succeed and print the expected output
 *   err   `w parse` must fail; the first line of its diagnostics, without
 *         the leading "path:", must equal the expected line
 *         ("LINE:COL: error: message")
 *   check `w check --lib` must succeed without output (expected: empty)
 *   cerr  `w check --lib` must fail; its error lines ("FILE:LINE:COL:
 *         error[CODE]: message", caret lines dropped, FILE relative to the
 *         case directory) must equal the expected lines
 *   codes `w check --lib --diag-format=codes` must fail; its whole standard
 *         error ("FILE:LINE:COL: CODE" lines, spec 0.4) must equal the
 *         expected lines
 *   types `w dump-types` must succeed and print the expected output
 *   ir    `w dump-ir` (flag `release`: `w dump-ir --release`; flag `instr`:
 *         `w dump-ir --instrument=zones`) must succeed
 *         and print the expected IR of the root module
 * In the check, types and ir modes the case is a program directory: the source is the
 * file a.w, and a line "@@@ PATH" starts another file PATH (relative to
 * the directory, e.g. "@@@ b.w" for the same module or "@@@ util/u.w" for
 * module "util").  Flag `main` checks without --lib (requires main).
 * Flags: `nonl` drops the final newline of the source (to test end of file
 * handling); `esc` expands \xHH, \r, \n, \t and \\ in the source (to embed bytes
 * that cannot appear literally).  Lines before the first case and expected
 * output's trailing blank lines are ignored.  Lines starting with "#" before
 * a case's source are comments.
 *
 * With --update the expected outputs in the given files are rewritten with
 * the actual outputs (review the diff before committing!).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct Text {
    char *p;
    size_t n, cap;
} Text;

static void t_putn(Text *t, const char *s, size_t n)
{
    if (t->n + n + 1 > t->cap) {
        size_t c = t->cap ? t->cap : 256;
        while (c < t->n + n + 1)
            c *= 2;
        t->p = (char *)realloc(t->p, c);
        if (!t->p) {
            fputs("runner: out of memory\n", stderr);
            exit(2);
        }
        t->cap = c;
    }
    memcpy(t->p + t->n, s, n);
    t->n += n;
    t->p[t->n] = 0;
}

static void t_puts(Text *t, const char *s)
{
    t_putn(t, s, strlen(s));
}

static void t_clear(Text *t)
{
    t->n = 0;
    if (t->p)
        t->p[0] = 0;
}

static int read_all(const char *path, Text *t)
{
    FILE *f = fopen(path, "rb");
    char buf[4096];
    size_t n;
    t_clear(t);
    t_putn(t, "", 0);
    if (!f)
        return 0;
    while ((n = fread(buf, 1, sizeof buf, f)) > 0)
        t_putn(t, buf, n);
    fclose(f);
    return 1;
}

static int write_all(const char *path, const char *p, size_t n)
{
    FILE *f = fopen(path, "wb");
    if (!f)
        return 0;
    fwrite(p, 1, n, f);
    fclose(f);
    return 1;
}

static void trim_trailing_newlines(Text *t)
{
    while (t->n > 0 && (t->p[t->n - 1] == '\n' || t->p[t->n - 1] == ' '))
        t->p[--t->n] = 0;
}

static const char *wbin, *tmpdir;
static int update, npass, nfail;

static int hexv(int c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    if (c >= 'A' && c <= 'F')
        return c - 'A' + 10;
    return -1;
}

static void unescape(Text *src)
{
    Text out;
    size_t i;
    out.p = 0;
    out.n = out.cap = 0;
    t_putn(&out, "", 0);
    for (i = 0; i < src->n; i++) {
        char c = src->p[i];
        if (c == '\\' && i + 1 < src->n) {
            char d = src->p[i + 1];
            if (d == 'x' && i + 3 < src->n && hexv(src->p[i + 2]) >= 0 && hexv(src->p[i + 3]) >= 0) {
                char b = (char)(hexv(src->p[i + 2]) * 16 + hexv(src->p[i + 3]));
                t_putn(&out, &b, 1);
                i += 3;
                continue;
            }
            if (d == 'r') { t_putn(&out, "\r", 1); i++; continue; }
            if (d == 'n') { t_putn(&out, "\n", 1); i++; continue; }
            if (d == 't') { t_putn(&out, "\t", 1); i++; continue; }
            if (d == '\\') { t_putn(&out, "\\", 1); i++; continue; }
        }
        t_putn(&out, &c, 1);
    }
    free(src->p);
    *src = out;
}

/* Writes the files of a check-mode case into directory dir. */
static int write_case_dir(const char *dir, Text *src)
{
    char cmd[4400], path[2048];
    char *p = src->p, *end = src->p + src->n, *start;
    const char *cur = "a.w";
    char curbuf[512];
    sprintf(cmd, "rm -rf '%s' && mkdir -p '%s'", dir, dir);
    if (system(cmd) != 0)
        return 0;
    start = p;
    for (;;) {
        char *line = p, *nl;
        int at_end = p >= end;
        if (!at_end) {
            nl = memchr(p, '\n', (size_t)(end - p));
            p = nl ? nl + 1 : end;
        }
        if (at_end || strncmp(line, "@@@ ", 4) == 0) {
            char *slash;
            sprintf(path, "%s/%s", dir, cur);
            slash = strrchr(path, '/');
            if (slash && strchr(cur, '/')) {
                *slash = 0;
                sprintf(cmd, "mkdir -p '%s'", path);
                if (system(cmd) != 0)
                    return 0;
                *slash = '/';
            }
            if (!write_all(path, start, (size_t)(line - start)))
                return 0;
            if (at_end)
                break;
            {
                size_t l = (size_t)(p - line) - 4;
                while (l > 0 && (line[4 + l - 1] == '\n' || line[4 + l - 1] == '\r' || line[4 + l - 1] == ' '))
                    l--;
                if (l >= sizeof curbuf)
                    l = sizeof curbuf - 1;
                memcpy(curbuf, line + 4, l);
                curbuf[l] = 0;
                cur = curbuf;
            }
            start = p;
        }
    }
    return 1;
}

/* Appends text to out with every occurrence of prefix removed. */
static void strip_prefix_all(Text *out, const char *text, const char *prefix)
{
    size_t pl = strlen(prefix);
    const char *s = text, *q;
    while ((q = strstr(s, prefix)) != 0) {
        t_putn(out, s, (size_t)(q - s));
        s = q + pl;
    }
    t_puts(out, s);
}

/* Runs `w <cmd> <path>`; captures stdout and stderr; returns 1 if the
 * command exited with status 0. */
static int run_w(const char *cmd, const char *path, Text *out, Text *err)
{
    char line[8192], outp[1024], errp[1024];
    int rc;
    if (strlen(wbin) + strlen(path) + 2 * strlen(tmpdir) > 3000) {
        fputs("runner: paths too long\n", stderr);
        exit(2);
    }
    sprintf(outp, "%s/out.txt", tmpdir);
    sprintf(errp, "%s/err.txt", tmpdir);
    sprintf(line, "%s %s '%s' > '%s' 2> '%s'", wbin, cmd, path, outp, errp);
    rc = system(line);
    read_all(outp, out);
    read_all(errp, err);
    return rc == 0;
}

static void report_fail(const char *where, const char *name, const char *why,
                        const char *expected, const char *actual)
{
    nfail++;
    printf("FAIL %s: %s: %s\n", where, name, why);
    if (expected) {
        printf("  --- expected\n%s\n  --- actual\n%s\n  ---\n", expected, actual);
    }
}

/* Runs one case; returns the actual output (for --update) in `actual`. */
static void run_case(const char *where, const char *mode, const char *name, const char *flags,
                     Text *src, const char *expected, Text *actual)
{
    char path[1024];
    Text out, err;
    int ok;
    out.p = err.p = 0;
    out.n = out.cap = err.n = err.cap = 0;
    if (strcmp(mode, "check") == 0 || strcmp(mode, "cerr") == 0 || strcmp(mode, "types") == 0 ||
        strcmp(mode, "ir") == 0 || strcmp(mode, "codes") == 0) {
        char dir[1024], pre[1100];
        const char *cmd = strcmp(mode, "types") == 0 ? "dump-types"
                        : strcmp(mode, "ir") == 0 ? (strstr(flags, "release") ? "dump-ir --release"
                                                     : strstr(flags, "instr") ? "dump-ir --instrument=zones" : "dump-ir")
                        : strcmp(mode, "codes") == 0 ? (strstr(flags, "main") ? "check --diag-format=codes"
                                                                              : "check --lib --diag-format=codes")
                        : strstr(flags, "main") ? "check" : "check --lib";
        Text tmp;
        tmp.p = 0;
        tmp.n = tmp.cap = 0;
        t_putn(&tmp, "", 0);
        sprintf(dir, "%s/%s", tmpdir, name);
        sprintf(pre, "%s/", dir);
        t_clear(actual);
        t_putn(actual, "", 0);
        if (!write_case_dir(dir, src)) {
            report_fail(where, name, "cannot write temporary files", 0, 0);
            return;
        }
        ok = run_w(cmd, dir, &out, &err);
        if (strcmp(mode, "codes") == 0) {
            strip_prefix_all(actual, err.p, pre);
            trim_trailing_newlines(actual);
            if (ok)
                report_fail(where, name, "expected a check error, but checking succeeded", 0, 0);
            else if (!update && strcmp(actual->p, expected) != 0)
                report_fail(where, name, "wrong diagnostics", expected, actual->p);
            else
                npass++;
        } else if (strcmp(mode, "cerr") == 0) {
            /* keep the error lines only */
            char *s = err.p, *e;
            strip_prefix_all(&tmp, err.p, pre);
            s = tmp.p;
            while (*s) {
                char *k;
                e = strchr(s, '\n');
                if (!e)
                    e = s + strlen(s);
                k = strstr(s, ": error");
                if (k && k < e && (k[7] == ':' || k[7] == '[')) {
                    t_putn(actual, s, (size_t)(e - s));
                    t_puts(actual, "\n");
                }
                s = *e ? e + 1 : e;
            }
            trim_trailing_newlines(actual);
            if (ok)
                report_fail(where, name, "expected a check error, but checking succeeded", 0, 0);
            else if (!update && strcmp(actual->p, expected) != 0)
                report_fail(where, name, "wrong diagnostics", expected, actual->p);
            else
                npass++;
        } else {
            strip_prefix_all(actual, out.p, pre);
            trim_trailing_newlines(actual);
            if (!ok || err.n)
                report_fail(where, name, "unexpected failure", "(success)", err.p);
            else if (!update && strcmp(actual->p, expected) != 0)
                report_fail(where, name, "wrong output", expected, actual->p);
            else
                npass++;
        }
        free(tmp.p);
        free(out.p);
        free(err.p);
        return;
    }
    sprintf(path, "%s/%s.w", tmpdir, name);
    if (!write_all(path, src->p, src->n)) {
        report_fail(where, name, "cannot write temporary file", 0, 0);
        return;
    }
    t_clear(actual);
    t_putn(actual, "", 0);
    if (strcmp(mode, "err") == 0) {
        size_t plen = strlen(path), e;
        ok = run_w("parse", path, &out, &err);
        e = 0;
        while (e < err.n && err.p[e] != '\n')
            e++;
        if (err.n > plen && strncmp(err.p, path, plen) == 0 && err.p[plen] == ':')
            t_putn(actual, err.p + plen + 1, e - plen - 1);
        else
            t_putn(actual, err.p, e);
        if (update) {
            if (ok)
                report_fail(where, name, "expected a syntax error, but parsing succeeded", 0, 0);
        } else if (ok) {
            report_fail(where, name, "expected a syntax error, but parsing succeeded", 0, 0);
        } else if (strcmp(actual->p, expected) != 0) {
            report_fail(where, name, "wrong diagnostic", expected, actual->p);
        } else {
            npass++;
        }
    } else {
        ok = run_w(strcmp(mode, "lex") == 0 ? "lex" : "dump-ast", path, &out, &err);
        t_puts(actual, out.p);
        trim_trailing_newlines(actual);
        if (!ok || err.n) {
            report_fail(where, name, "unexpected failure", "(success)", err.p);
        } else if (!update && strcmp(actual->p, expected) != 0) {
            report_fail(where, name, "wrong output", expected, actual->p);
        } else {
            npass++;
        }
    }
    free(out.p);
    free(err.p);
}

static int starts(const char *s, const char *pre)
{
    return strncmp(s, pre, strlen(pre)) == 0;
}

/* Processes a case file; with --update, rewrites it. */
static void run_case_file(const char *path)
{
    Text file, newf, src, exp, actual;
    char *p, *end;
    char mode[64], name[256], flags[256];
    int in_case = 0, in_src = 0;

    file.p = newf.p = src.p = exp.p = actual.p = 0;
    file.n = file.cap = newf.n = newf.cap = src.n = src.cap = 0;
    exp.n = exp.cap = actual.n = actual.cap = 0;
    if (!read_all(path, &file)) {
        report_fail(path, "-", "cannot read case file", 0, 0);
        return;
    }
    t_putn(&newf, "", 0);
    t_putn(&src, "", 0);
    t_putn(&exp, "", 0);
    p = file.p;
    end = file.p + file.n;
    for (;;) {
        char *nl, *line;
        size_t len;
        int at_end = p >= end;
        line = p;
        if (!at_end) {
            nl = memchr(p, '\n', (size_t)(end - p));
            len = nl ? (size_t)(nl - p) : (size_t)(end - p);
            p = nl ? nl + 1 : end;
        } else {
            len = 0;
        }
        if (at_end || (len >= 4 && starts(line, "=== "))) {
            if (in_case) {
                /* finish previous case */
                trim_trailing_newlines(&exp);
                if (strstr(flags, "nonl") && src.n && src.p[src.n - 1] == '\n')
                    src.p[--src.n] = 0;
                if (strstr(flags, "esc"))
                    unescape(&src);
                run_case(path, mode, name, flags, &src, exp.p, &actual);
                t_puts(&newf, "---\n");
                if (update)
                    t_puts(&newf, actual.p);
                else
                    t_puts(&newf, exp.p);
                t_puts(&newf, "\n\n");
            }
            if (at_end)
                break;
            {
                char hdr[512];
                size_t hl = len < sizeof hdr - 1 ? len : sizeof hdr - 1;
                memcpy(hdr, line, hl);
                hdr[hl] = 0;
                mode[0] = name[0] = flags[0] = 0;
                if (sscanf(hdr, "=== %63s %255s %255[^\n]", mode, name, flags) < 2) {
                    report_fail(path, hdr, "malformed case header", 0, 0);
                    in_case = 0;
                    continue;
                }
                t_putn(&newf, line, len);
                t_puts(&newf, "\n");
            }
            in_case = 1;
            in_src = 1;
            t_clear(&src);
            t_putn(&src, "", 0);
            t_clear(&exp);
            t_putn(&exp, "", 0);
            continue;
        }
        if (!in_case) {
            t_putn(&newf, line, len);
            t_puts(&newf, "\n");
            continue;
        }
        if (in_src) {
            if (len == 3 && starts(line, "---")) {
                in_src = 0;
                continue;
            }
            t_putn(&newf, line, len);
            t_puts(&newf, "\n");
            t_putn(&src, line, len);
            t_puts(&src, "\n");
        } else {
            t_putn(&exp, line, len);
            t_puts(&exp, "\n");
        }
    }
    if (update) {
        trim_trailing_newlines(&newf);
        t_puts(&newf, "\n");
        if (newf.n != file.n || memcmp(newf.p, file.p, file.n) != 0)
            write_all(path, newf.p, newf.n);
    }
    free(file.p);
    free(newf.p);
    free(src.p);
    free(exp.p);
    free(actual.p);
}

/* A .w file with a golden .ast next to it. */
static void run_golden(const char *path)
{
    char golden[1024];
    Text out, err, exp;
    size_t n = strlen(path);
    int ok;
    out.p = err.p = exp.p = 0;
    out.n = out.cap = err.n = err.cap = exp.n = exp.cap = 0;
    if (n < 2 || n + 4 >= sizeof golden) {
        report_fail(path, "-", "bad file name", 0, 0);
        return;
    }
    memcpy(golden, path, n - 2);
    strcpy(golden + n - 2, ".ast");
    ok = run_w("dump-ast", path, &out, &err);
    if (!ok || err.n) {
        report_fail(path, "dump-ast", "unexpected failure", "(success)", err.p);
    } else if (update) {
        write_all(golden, out.p, out.n);
        npass++;
    } else if (!read_all(golden, &exp)) {
        report_fail(path, "dump-ast", "missing golden .ast file", 0, 0);
    } else if (strcmp(exp.p, out.p) != 0) {
        report_fail(path, "dump-ast", "wrong output", exp.p, out.p);
    } else {
        npass++;
    }
    strcpy(golden + n - 2, ".check");
    if (read_all(golden, &exp)) {
        Text act;
        char st[32];
        act.p = 0;
        act.n = act.cap = 0;
        t_putn(&act, "", 0);
        ok = run_w("check --lib", path, &out, &err);
        t_puts(&act, err.p);
        sprintf(st, "exit %d\n", ok ? 0 : 1);
        t_puts(&act, st);
        if (update) {
            write_all(golden, act.p, act.n);
            npass++;
        } else if (strcmp(exp.p, act.p) != 0) {
            report_fail(path, "check", "wrong output", exp.p, act.p);
        } else {
            npass++;
        }
        free(act.p);
    }
    free(out.p);
    free(err.p);
    free(exp.p);
}

/* A program directory with check.out (and optionally types.out, args). */
static void run_dir(const char *dir)
{
    char path[1024], cmd[1400], pre[1024], st[32];
    Text out, err, exp, act, args;
    int ok, k;
    size_t n = strlen(dir);
    out.p = err.p = exp.p = act.p = args.p = 0;
    out.n = out.cap = err.n = err.cap = exp.n = exp.cap = act.n = act.cap = args.n = args.cap = 0;
    if (n + 32 >= sizeof path) {
        report_fail(dir, "-", "bad directory name", 0, 0);
        return;
    }
    memcpy(pre, dir, n + 1);
    if (n && pre[n - 1] != '/')
        strcat(pre, "/");
    sprintf(path, "%sargs", pre);
    read_all(path, &args);
    trim_trailing_newlines(&args);
    for (k = 0; k < 2; k++) {
        const char *golden = k == 0 ? "check.out" : "types.out";
        sprintf(path, "%s%s", pre, golden);
        if (!read_all(path, &exp)) {
            if (k == 0)
                report_fail(dir, golden, "missing golden file", 0, 0);
            continue;
        }
        sprintf(cmd, "%s %s", k == 0 ? "check" : "dump-types", args.p);
        ok = run_w(cmd, pre, &out, &err);
        t_clear(&act);
        t_putn(&act, "", 0);
        if (k == 1)
            strip_prefix_all(&act, out.p, pre);
        strip_prefix_all(&act, err.p, pre);
        sprintf(st, "exit %d\n", ok ? 0 : 1);
        t_puts(&act, st);
        if (update) {
            write_all(path, act.p, act.n);
            npass++;
        } else if (strcmp(exp.p, act.p) != 0) {
            report_fail(dir, golden, "wrong output", exp.p, act.p);
        } else {
            npass++;
        }
    }
    free(out.p);
    free(err.p);
    free(exp.p);
    free(act.p);
    free(args.p);
}

int main(int argc, char **argv)
{
    int i = 1;
    if (i < argc && strcmp(argv[i], "--update") == 0) {
        update = 1;
        i++;
    }
    if (argc - i < 2) {
        fputs("usage: runner [--update] <w> <tmpdir> FILE...\n", stderr);
        return 2;
    }
    wbin = argv[i++];
    tmpdir = argv[i++];
    for (; i < argc; i++) {
        size_t n = strlen(argv[i]);
        if (n > 4 && strcmp(argv[i] + n - 4, ".txt") == 0)
            run_case_file(argv[i]);
        else if (n > 0 && argv[i][n - 1] == '/')
            run_dir(argv[i]);
        else
            run_golden(argv[i]);
    }
    printf("%d passed, %d failed%s\n", npass, nfail, update ? " (updated)" : "");
    return nfail ? 1 : 0;
}
