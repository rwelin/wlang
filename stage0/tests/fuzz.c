/* fuzz.c -- robustness fuzzer for the W compiler (stage0).
 *
 * usage: fuzz [-s SEED] [-n ITERATIONS] [-t SECONDS] [-k STEPS] [-d WORKDIR]
 *             [-o FINDINGS] [-v] W CORPUS-LIST
 *
 * W            the compiler to test (normally the sanitizer build)
 * CORPUS-LIST  a file listing W source files, one path per line
 *
 * Each iteration produces one program, either by mutating a corpus file
 * (token deletion, duplication, swaps, insertion of tokens taken from
 * elsewhere in the corpus, line swaps and shuffles, byte noise) or by
 * generating a random program from a small grammar (functions over
 * integers, arrays, structs, optionals, loops, switches; mostly valid,
 * so that execution is exercised too).  It then runs
 *
 *     timeout T  W check --lib --diag-format=codes --ct-steps 10^7 PROG
 *     timeout T  W run --diag-format=codes --ct-steps 10^7 --run-steps K PROG
 *                                         (if PROG has a main and checks cleanly)
 *
 * and reports a finding when
 *   - a command crashes, is killed, or times out (a hang);
 *   - standard error shows a sanitizer report ("AddressSanitizer",
 *     "LeakSanitizer", "runtime error:") or an internal error
 *     ("internal error", "w: fatal", the pseudo-code E0000);
 *   - `check` exits with a status other than 0 (and empty stderr) or 1
 *     (with at least one PATH:LINE:COL: Exxxx line, spec 0.4);
 *   - `run` exits with 134 without a report starting "trap: " (spec 17.2),
 *     is killed by another signal, or reports a compile error other than
 *     a missing or malformed main (E0002, E0003) that `check --lib` did not.
 * Every finding is copied to FINDINGS/ (default fuzz-findings) as
 * SEED-ITERATION.w together with the command output.
 *
 * Deterministic: the programs depend only on SEED, the iteration number
 * and the corpus.  Exit status: 0 if there were no findings, 1 otherwise.
 *
 * Strict C89; uses system() and the POSIX shell and timeout(1).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned long U32;

/* ---- random numbers (xorshift32, masked for 64-bit longs) ---- */

static U32 rs = 1;

static U32 rnd(void)
{
    rs ^= (rs << 13) & 0xFFFFFFFFUL;
    rs ^= rs >> 17;
    rs ^= (rs << 5) & 0xFFFFFFFFUL;
    rs &= 0xFFFFFFFFUL;
    return rs;
}

static U32 below(U32 n)
{
    return n ? rnd() % n : 0;
}

static int chance(int percent)
{
    return (int)below(100) < percent;
}

static void seed_for(U32 seed, U32 iter)
{
    int i;
    rs = (seed * 2654435761UL + iter * 40503UL + 0x9E3779B9UL) & 0xFFFFFFFFUL;
    if (!rs)
        rs = 1;
    for (i = 0; i < 8; i++)
        rnd();
}

/* ---- growable text buffer ---- */

typedef struct {
    char *p;
    size_t n, cap;
} Buf;

static void die(const char *msg)
{
    fprintf(stderr, "fuzz: %s\n", msg);
    exit(2);
}

static void put(Buf *b, const char *s, size_t n)
{
    if (b->n + n + 1 > b->cap) {
        size_t c = b->cap ? b->cap : 256;
        while (c < b->n + n + 1)
            c *= 2;
        b->p = (char *)realloc(b->p, c);
        if (!b->p)
            die("out of memory");
        b->cap = c;
    }
    memcpy(b->p + b->n, s, n);
    b->n += n;
    b->p[b->n] = 0;
}

static void puts_(Buf *b, const char *s)
{
    put(b, s, strlen(s));
}

static void putf(Buf *b, const char *fmt, long v)
{
    char tmp[64];
    sprintf(tmp, fmt, v);
    puts_(b, tmp);
}

/* ---- files ---- */

static char *read_file(const char *path, size_t *len)
{
    FILE *f = fopen(path, "rb");
    Buf b;
    char tmp[4096];
    size_t n;
    b.p = 0;
    b.n = b.cap = 0;
    if (!f)
        return 0;
    while ((n = fread(tmp, 1, sizeof tmp, f)) > 0)
        put(&b, tmp, n);
    fclose(f);
    if (!b.p)
        put(&b, "", 0);
    *len = b.n;
    return b.p;
}

static void write_file(const char *path, const char *p, size_t n)
{
    FILE *f = fopen(path, "wb");
    if (!f)
        die("cannot write a work file");
    fwrite(p, 1, n, f);
    fclose(f);
}

/* ---- corpus ---- */

typedef struct {
    char *text;
    size_t len;
} Src;

static Src *corpus;
static U32 ncorpus;

static void load_corpus(const char *list)
{
    size_t len, i, start = 0;
    char *l = read_file(list, &len);
    U32 cap = 0;
    if (!l)
        die("cannot read the corpus list");
    for (i = 0; i <= len; i++) {
        if (i == len || l[i] == '\n') {
            if (i > start) {
                Src s;
                l[i] = 0;
                s.text = read_file(l + start, &s.len);
                if (s.text) {
                    if (ncorpus == cap) {
                        cap = cap ? cap * 2 : 256;
                        corpus = (Src *)realloc(corpus, cap * sizeof(Src));
                        if (!corpus)
                            die("out of memory");
                    }
                    corpus[ncorpus++] = s;
                }
            }
            start = i + 1;
        }
    }
    free(l);
    if (!ncorpus)
        die("empty corpus");
}

/* ---- tokens: a rough split that is good enough for mutation ---- */

typedef struct {
    size_t off, len;
} Tok;

static int is_word(int c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || (c & 0x80);
}

static U32 tokenize(const char *s, size_t n, Tok **out)
{
    static Tok *t;
    static U32 cap;
    U32 k = 0;
    size_t i = 0;
    while (i < n) {
        size_t j = i;
        int c = (unsigned char)s[i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
            i++;
            continue;
        }
        if (is_word(c)) {
            while (j < n && is_word((unsigned char)s[j]))
                j++;
        } else if (c == '"') {
            j++;
            while (j < n && s[j] != '"' && s[j] != '\n') {
                if (s[j] == '\\' && j + 1 < n)
                    j++;
                j++;
            }
            if (j < n && s[j] == '"')
                j++;
        } else if (c == '/' && i + 1 < n && s[i + 1] == '/') {
            while (j < n && s[j] != '\n')
                j++;
        } else {
            static const char *ops[] = { "::", ":=", "->", "..", "==", "!=", "<=", ">=", "<<", ">>", "+%", "-%",
                                         "*%", "&&", "||", "+=", "-=", ".{", ".*", 0 };
            int m;
            j = i + 1;
            for (m = 0; ops[m]; m++)
                if (i + 1 < n && s[i] == ops[m][0] && s[i + 1] == ops[m][1]) {
                    j = i + 2;
                    break;
                }
        }
        if (k == cap) {
            cap = cap ? cap * 2 : 1024;
            t = (Tok *)realloc(t, cap * sizeof(Tok));
            if (!t)
                die("out of memory");
        }
        t[k].off = i;
        t[k].len = j - i;
        k++;
        i = j;
    }
    *out = t;
    return k;
}

/* one random token's text from a random corpus file */
static void random_token(Buf *b)
{
    Src *s = &corpus[below(ncorpus)];
    Tok *t;
    U32 n = tokenize(s->text, s->len, &t);
    if (n) {
        U32 k = below(n);
        put(b, s->text + t[k].off, t[k].len);
    } else {
        puts_(b, "x");
    }
}

static const char *noise[] = {
    "{", "}", "(", ")", "[", "]", ";", ",", "\n", "$", "#", "..", "?", "*", "&", ".", "fn", "struct", "union",
    "enum", "return", "defer", "switch", "case", "else", "for", "in", "while", "break", "if", "unsafe",
    "none", "_", "\"", "'", "0", "1", "18446744073709551616", "-", "/", "%", "\xC3\xA9", "\xFF", "\x00",
    "#run", "#zone", "#count", "#foreign", "import", "pub", "type", "any", "distinct", "error", "\\", "\r", 0
};

static void noise_token(Buf *b)
{
    U32 n = 0;
    while (noise[n])
        n++;
    n = below(n);
    if (noise[n][0] == 0)
        put(b, "\0", 1);
    else
        puts_(b, noise[n]);
}

/* Applies one token-level mutation of src (n bytes) into out. */
static void mutate_tokens(const char *src, size_t n, Buf *out)
{
    Tok *t;
    U32 k = tokenize(src, n, &t), i, a, op;
    Tok *copy;
    if (k < 2) {
        put(out, src, n);
        noise_token(out);
        return;
    }
    copy = (Tok *)malloc(k * sizeof(Tok));
    if (!copy)
        die("out of memory");
    memcpy(copy, t, k * sizeof(Tok));
    a = below(k);
    op = below(5);
    /* copy text before token a, then the mutated region, then the rest */
    put(out, src, copy[a].off);
    switch (op) {
    case 0: /* delete */
        break;
    case 1: /* duplicate */
        put(out, src + copy[a].off, copy[a].len);
        puts_(out, " ");
        put(out, src + copy[a].off, copy[a].len);
        break;
    case 2: /* swap with the next token */
        if (a + 1 < k) {
            put(out, src + copy[a + 1].off, copy[a + 1].len);
            put(out, src + copy[a].off + copy[a].len, copy[a + 1].off - (copy[a].off + copy[a].len));
            put(out, src + copy[a].off, copy[a].len);
            a++;
        } else {
            put(out, src + copy[a].off, copy[a].len);
        }
        break;
    case 3: /* insert a corpus token before */
        random_token(out);
        puts_(out, " ");
        put(out, src + copy[a].off, copy[a].len);
        break;
    default: /* replace by a noise token */
        noise_token(out);
        break;
    }
    i = a;
    put(out, src + copy[i].off + copy[i].len, n - (copy[i].off + copy[i].len));
    free(copy);
}

/* Swaps two lines, or moves a block of lines. */
static void mutate_lines(const char *src, size_t n, Buf *out)
{
    size_t *ls = (size_t *)malloc((n + 2) * sizeof(size_t)), i;
    U32 nl = 0, a, b, j;
    if (!ls)
        die("out of memory");
    ls[nl++] = 0;
    for (i = 0; i < n; i++)
        if (src[i] == '\n')
            ls[nl++] = i + 1;
    if (ls[nl - 1] != n)
        ls[nl++] = n;
    /* lines are [ls[j], ls[j+1]) for j < nl-1 */
    if (nl < 3) {
        put(out, src, n);
        free(ls);
        return;
    }
    a = below(nl - 1);
    b = below(nl - 1);
    for (j = 0; j + 1 < nl; j++) {
        U32 x = j == a ? b : j == b ? a : j;
        put(out, src + ls[x], ls[x + 1] - ls[x]);
        if (ls[x + 1] - ls[x] && src[ls[x + 1] - 1] != '\n')
            puts_(out, "\n");
    }
    free(ls);
}

static void mutate_bytes(const char *src, size_t n, Buf *out)
{
    size_t at = n ? below((U32)n) : 0;
    char c = (char)below(256);
    size_t skip = (at < n && chance(50)) ? 1 : 0;    /* replace or insert */
    put(out, src, at);
    put(out, &c, 1);
    put(out, src + at + skip, n - at - skip);
}

static void make_mutant(Buf *out)
{
    Src *s = &corpus[below(ncorpus)];
    Buf cur, next;
    int rounds = 1 + (int)below(4), r;
    cur.p = 0;
    cur.n = cur.cap = 0;
    put(&cur, s->text, s->len);
    for (r = 0; r < rounds; r++) {
        int m = (int)below(10);
        next.p = 0;
        next.n = next.cap = 0;
        if (m < 7)
            mutate_tokens(cur.p, cur.n, &next);
        else if (m < 9)
            mutate_lines(cur.p, cur.n, &next);
        else
            mutate_bytes(cur.p, cur.n, &next);
        free(cur.p);
        cur = next;
    }
    put(out, cur.p, cur.n);
    free(cur.p);
}

/* ---- program generator ---- */

#define NFUNCS 4
#define MAXVARS 8

typedef struct {
    Buf *b;
    int depth;
    int nvars;          /* int variables v0..v(n-1) in scope */
    int fn;             /* current function index: may call only lower ones */
    int loopdepth;
} Gen;

static const char *int_types[] = { "int", "i8", "u8", "i16", "u16", "i32", "u32", "u64" };

static void indent(Gen *g)
{
    int i;
    for (i = 0; i < g->depth; i++)
        puts_(g->b, "    ");
}

static void gen_expr(Gen *g, int depth);

static void gen_atom(Gen *g)
{
    U32 k = below(10);
    if (k < 3 || g->nvars == 0) {
        static const long lits[] = { 0, 1, 2, 3, 7, 10, 100, -1, 255, 1000, 65535, 2147483647L, -128 };
        /* big literals rarely, so that constant subexpressions seldom
           overflow at compile time (E0441) */
        long v = lits[chance(10) ? below(sizeof lits / sizeof lits[0]) : below(8)];
        if (v < 0)
            putf(g->b, "(%ld)", v);
        else
            putf(g->b, "%ld", v);
    } else if (k < 8) {
        putf(g->b, "v%ld", (long)below((U32)g->nvars));
    } else if (k < 9) {
        putf(g->b, "arr[%ld]", (long)below(6));     /* may be out of bounds */
    } else {
        puts_(g->b, "p.a");
    }
}

static void gen_expr(Gen *g, int depth)
{
    U32 k = below(14);
    if (depth > 3 || k < 4) {
        gen_atom(g);
        return;
    }
    if (k < 9) {
        static const char *ops[] = { "+", "-", "*", "/", "%", "&", "|", "^", "+%", "-%", "*%", "<<", ">>" };
        puts_(g->b, "(");
        gen_expr(g, depth + 1);
        puts_(g->b, " ");
        puts_(g->b, ops[below(sizeof ops / sizeof ops[0])]);
        puts_(g->b, " ");
        if (g->b->p[g->b->n - 2] == '<' || g->b->p[g->b->n - 2] == '>')
            putf(g->b, "%ld", (long)below(64));
        else
            gen_expr(g, depth + 1);
        puts_(g->b, ")");
    } else if (k < 10) {
        puts_(g->b, "-");
        gen_expr(g, depth + 1);
    } else if (k < 11 && g->fn > 0) {
        putf(g->b, "f%ld(", (long)below((U32)g->fn));
        gen_expr(g, depth + 1);
        puts_(g->b, ", ");
        gen_expr(g, depth + 1);
        puts_(g->b, ")");
    } else if (k < 12) {
        /* the operand mentions a variable, so it is not folded (E0443) */
        puts_(g->b, "cast(int, cast(");
        puts_(g->b, int_types[below(8)]);
        if (g->nvars)
            putf(g->b, ", (v%ld ^ ", (long)below((U32)g->nvars));
        else
            puts_(g->b, ", (acc ^ ");
        gen_expr(g, depth + 1);
        puts_(g->b, ")))");
    } else if (k < 13) {
        puts_(g->b, "abs(");
        gen_expr(g, depth + 1);
        puts_(g->b, ")");
    } else {
        puts_(g->b, "unwrap(o)");
    }
}

static void gen_cond(Gen *g)
{
    static const char *cmp[] = { "<", "<=", ">", ">=", "==", "!=" };
    gen_expr(g, 2);
    puts_(g->b, " ");
    puts_(g->b, cmp[below(6)]);
    puts_(g->b, " ");
    gen_expr(g, 2);
}

static void gen_block(Gen *g, int nstmts);

static void gen_stmt(Gen *g)
{
    U32 k = below(16);
    indent(g);
    if (k < 3 && g->nvars < MAXVARS) {
        putf(g->b, "v%ld := ", (long)g->nvars);
        gen_expr(g, 0);
        puts_(g->b, "\n");
        g->nvars++;
        return;
    }
    if (k < 6 && g->nvars > 0) {
        static const char *as[] = { "=", "+=", "-=", "*=", "+%=", "^=" };
        putf(g->b, "v%ld ", (long)below((U32)g->nvars));
        puts_(g->b, as[below(6)]);
        puts_(g->b, " ");
        gen_expr(g, 0);
        puts_(g->b, "\n");
        return;
    }
    if (k < 7) {
        putf(g->b, "arr[%ld] = ", (long)below(6));
        gen_expr(g, 0);
        puts_(g->b, "\n");
        return;
    }
    if (k < 9 && g->depth < 4) {
        int saved = g->nvars;
        puts_(g->b, "if ");
        gen_cond(g);
        puts_(g->b, " {\n");
        gen_block(g, 1 + (int)below(3));
        g->nvars = saved;
        if (chance(50)) {
            indent(g);
            puts_(g->b, "} else {\n");
            gen_block(g, 1 + (int)below(2));
            g->nvars = saved;
        }
        indent(g);
        puts_(g->b, "}\n");
        return;
    }
    if (k < 11 && g->depth < 4) {
        int saved = g->nvars;
        putf(g->b, "for i%ld in 0..", (long)g->depth);
        putf(g->b, "%ld {\n", (long)below(6));
        g->loopdepth++;
        gen_block(g, 1 + (int)below(3));
        g->loopdepth--;
        g->nvars = saved;
        indent(g);
        puts_(g->b, "}\n");
        return;
    }
    if (k < 12 && g->depth < 4) {
        int saved = g->nvars;
        puts_(g->b, "switch ");
        gen_expr(g, 2);
        puts_(g->b, " {\n");
        indent(g);
        putf(g->b, "case %ld:\n", (long)below(4));
        g->depth++;
        gen_stmt(g);
        g->depth--;
        g->nvars = saved;
        indent(g);
        puts_(g->b, "else:\n");
        g->depth++;
        gen_stmt(g);
        g->depth--;
        g->nvars = saved;
        indent(g);
        puts_(g->b, "}\n");
        return;
    }
    if (k < 13 && g->loopdepth > 0) {
        puts_(g->b, chance(50) ? "break\n" : "continue\n");
        return;
    }
    if (k < 14) {
        puts_(g->b, "assert(");
        gen_cond(g);
        puts_(g->b, ", \"v = %\", ");
        gen_expr(g, 2);
        puts_(g->b, ")\n");
        return;
    }
    if (k < 15) {
        puts_(g->b, "o = ");
        if (chance(30))
            puts_(g->b, "none");
        else
            gen_expr(g, 1);
        puts_(g->b, "\n");
        return;
    }
    puts_(g->b, "acc +%= ");
    gen_expr(g, 0);
    puts_(g->b, "\n");
}

static void gen_block(Gen *g, int nstmts)
{
    int i;
    g->depth++;
    for (i = 0; i < nstmts; i++)
        gen_stmt(g);
    g->depth--;
}

static void gen_locals(Gen *g)
{
    indent(g);
    puts_(g->b, "arr := [6]int.{ 1, 2, 3, 4, 5, 6 }\n");
    indent(g);
    puts_(g->b, "p := P.{ a = 3, b = true }\n");
    indent(g);
    puts_(g->b, "o : ?int = 5\n");
    indent(g);
    puts_(g->b, "acc := 0\n");
    indent(g);
    puts_(g->b, "_ = p.b\n");
}

static void make_program(Buf *out)
{
    Gen g;
    int f;
    g.b = out;
    puts_(out, "// generated by stage0/tests/fuzz.c\nfmt :: import \"std/fmt\"\n");
    puts_(out, "P :: struct { a: int; b: bool }\n");
    for (f = 0; f < NFUNCS; f++) {
        g.depth = 0;
        g.nvars = 2;
        g.fn = f;
        g.loopdepth = 0;
        putf(out, "f%ld :: fn(a0: int, a1: int) -> int {\n", (long)f);
        g.depth = 1;
        puts_(out, "    v0 := a0\n    v1 := a1\n");
        gen_locals(&g);
        g.depth = 0;
        gen_block(&g, 2 + (int)below(6));
        puts_(out, "    return acc +% ");
        g.depth = 1;
        gen_expr(&g, 1);
        puts_(out, "\n}\n");
    }
    puts_(out, "main :: fn(sys: *System) -> int {\n");
    for (f = 0; f < NFUNCS; f++) {
        putf(out, "    _ = fmt.print(sys.stdout, \"%%\\n\", f%ld(", (long)f);
        putf(out, "%ld, ", (long)below(20));
        putf(out, "%ld))\n", (long)below(20));
    }
    puts_(out, "    return 0\n}\n");
    /* occasionally break the program */
    if (chance(15)) {
        Buf m;
        m.p = 0;
        m.n = m.cap = 0;
        mutate_tokens(out->p, out->n, &m);
        out->n = 0;
        put(out, m.p, m.n);
        free(m.p);
    }
}

/* ---- running the compiler ---- */

static const char *W, *workdir, *findings = "fuzz-findings";
static int timeout_s = 10, verbose;
static U32 run_steps = 2000000UL;

static int run(const char *args, const char *tag)
{
    char cmd[2048], path[600];
    size_t n;
    char *st;
    int code;
    sprintf(cmd, "cd '%s' && { timeout %d '%s' %s prog.w > %s.out 2> %s.err; echo $? > %s.status; }",
            workdir, timeout_s, W, args, tag, tag, tag);
    if (system(cmd) == -1)
        die("system() failed");
    sprintf(path, "%s/%s.status", workdir, tag);
    st = read_file(path, &n);
    if (!st)
        die("no status file");
    code = atoi(st);
    free(st);
    return code;
}

static char *slurp(const char *tag, const char *ext)
{
    char path[600];
    size_t n;
    char *s;
    sprintf(path, "%s/%s.%s", workdir, tag, ext);
    s = read_file(path, &n);
    return s ? s : (char *)calloc(1, 1);
}

static const char *bad_output(const char *err)
{
    if (strstr(err, "AddressSanitizer"))
        return "AddressSanitizer report";
    if (strstr(err, "LeakSanitizer"))
        return "LeakSanitizer report";
    if (strstr(err, "runtime error:"))
        return "UndefinedBehaviorSanitizer report";
    if (strstr(err, "internal error"))
        return "internal error";
    if (strstr(err, "w: fatal"))
        return "fatal error";
    if (strstr(err, ": E0000"))
        return "diagnostic without a code (E0000)";
    return 0;
}

/* stderr of a failed check must consist of PATH:LINE:COL: Exxxx lines */
static int diag_lines_ok(const char *err)
{
    const char *p = err;
    int lines = 0;
    while (*p) {
        const char *e = strchr(p, '\n'), *c;
        size_t len = e ? (size_t)(e - p) : strlen(p);
        if (len < 7)
            return 0;
        c = p + len - 6;
        if (c[0] != ' ' || c[1] != 'E' || c[2] < '0' || c[2] > '9' || c[-1] != ':')
            return 0;
        lines++;
        p += len + (e ? 1 : 0);
    }
    return lines > 0;
}

static U32 nfindings;

static void report(U32 seed, U32 iter, const Buf *prog, const char *why, const char *tag)
{
    char path[700], cmd[2048];
    sprintf(path, "%s/%lu-%lu.w", findings, seed, iter);
    write_file(path, prog->p, prog->n);
    sprintf(cmd, "cp '%s/%s.err' '%s/%lu-%lu.%s.err' 2>/dev/null; cp '%s/%s.out' '%s/%lu-%lu.%s.out' 2>/dev/null",
            workdir, tag, findings, seed, iter, tag, workdir, tag, findings, seed, iter, tag);
    if (system(cmd) == -1)
        die("system() failed");
    printf("FINDING seed %lu iteration %lu (%s): %s -> %s\n", seed, iter, tag, why, path);
    fflush(stdout);
    nfindings++;
}

int main(int argc, char **argv)
{
    U32 seed = 1, iters = 500, iter, nruns = 0, ngen = 0;
    const char *list = 0;
    char path[600], cmd[700], stepsarg[64];
    int i;
    for (i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-s") == 0 && i + 1 < argc)
            seed = strtoul(argv[++i], 0, 10);
        else if (strcmp(argv[i], "-n") == 0 && i + 1 < argc)
            iters = strtoul(argv[++i], 0, 10);
        else if (strcmp(argv[i], "-t") == 0 && i + 1 < argc)
            timeout_s = atoi(argv[++i]);
        else if (strcmp(argv[i], "-k") == 0 && i + 1 < argc)
            run_steps = strtoul(argv[++i], 0, 10);
        else if (strcmp(argv[i], "-d") == 0 && i + 1 < argc)
            workdir = argv[++i];
        else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
            findings = argv[++i];
        else if (strcmp(argv[i], "-v") == 0)
            verbose = 1;
        else if (!W)
            W = argv[i];
        else if (!list)
            list = argv[i];
        else
            die("usage: fuzz [-s SEED] [-n N] [-t SECS] [-k STEPS] [-d DIR] [-o DIR] [-v] W CORPUS-LIST");
    }
    if (!W || !list)
        die("usage: fuzz [-s SEED] [-n N] [-t SECS] [-k STEPS] [-d DIR] [-o DIR] [-v] W CORPUS-LIST");
    if (!workdir)
        workdir = "fuzz-work";
    sprintf(cmd, "mkdir -p '%s' '%s'", workdir, findings);
    if (system(cmd) != 0)
        die("cannot create the work directories");
    load_corpus(list);
    sprintf(path, "%s/prog.w", workdir);
    sprintf(stepsarg, "run --diag-format=codes --ct-steps 10000000 --run-steps %lu", run_steps);
    for (iter = 0; iter < iters; iter++) {
        Buf prog;
        int code, generated;
        char *err, *out;
        const char *why;
        prog.p = 0;
        prog.n = prog.cap = 0;
        seed_for(seed, iter);
        generated = chance(30);
        if (generated) {
            make_program(&prog);
            ngen++;
        } else {
            make_mutant(&prog);
        }
        write_file(path, prog.p, prog.n);
        code = run("check --lib --diag-format=codes --ct-steps 10000000", "check");
        err = slurp("check", "err");
        why = bad_output(err);
        if (!why && code == 124)
            why = "hang (timeout)";
        if (!why && code != 0 && code != 1)
            why = "check exited with a status other than 0 or 1";
        if (!why && code == 0 && err[0])
            why = "check succeeded but wrote to stderr";
        if (!why && code == 1 && !diag_lines_ok(err))
            why = "check failed without a well-formed diagnostic line";
        if (why)
            report(seed, iter, &prog, why, "check");
        free(err);
        if (!why && code == 0 && strstr(prog.p, "main :: fn")) {
            code = run(stepsarg, "run");
            nruns++;
            err = slurp("run", "err");
            out = slurp("run", "out");
            why = bad_output(err);
            if (!why && code == 124)
                why = "hang (timeout)";
            if (!why && code > 255)
                why = "run exited with a status above 255";
            if (!why && code == 134 && strncmp(err, "trap: ", 6) != 0)
                why = "run exited with 134 without a trap report";
            if (!why && code > 128 && code != 134)
                why = "run was killed by a signal";
            if (!why && code == 1 && diag_lines_ok(err) && !strstr(err, " E0002") && !strstr(err, " E0003"))
                why = "run reported a compile error that check --lib did not";
            if (why)
                report(seed, iter, &prog, why, "run");
            free(err);
            free(out);
        }
        if (verbose)
            printf("iteration %lu: %s, check %d\n", iter, generated ? "generated" : "mutant", code);
        free(prog.p);
    }
    printf("fuzz: seed %lu, %lu iterations (%lu generated, %lu mutants), %lu runs, %lu findings\n", seed, iters,
           ngen, iters - ngen, nruns, nfindings);
    return nfindings ? 1 : 0;
}
