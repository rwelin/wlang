/* trace_check.c - validates a Chrome trace written by --trace-out (spec
 * 23.6, instr.out.trace) and prints the summary it implies.
 *
 *   trace_check TRACE.json
 *
 * Checks that the file is one JSON object whose "traceEvents" member is an
 * array of objects, each with a string "name", a "ph" of "X", "C" or "M",
 * "pid" and "tid" numbers, and:
 *   X: numbers "ts" and "dur" (dur >= 0), optional "args" {"trap": true}
 *   C: number "ts" and "args" {"value": INTEGER}
 *   M: name "thread_name" and "args" {"name": STRING}; one for "main"
 * and that the X events of each thread nest properly (as intervals).
 * Then prints, sorted byte-wise, "zone NAME N" (number of X events) and
 * "count NAME V" (the value of the counter's last event, by time), i.e.
 * what --profile-summary prints for the same run.  Exit status 1 with a
 * message on stderr if anything is wrong.
 *
 * A deliberately small JSON reader: strings with escapes \" \\ \/ \b \f
 * \n \r \t \uXXXX (kept as written), numbers, true/false/null, objects,
 * arrays.  Strict C89.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *src, *p;
static const char *fname;

static void fail(const char *msg)
{
    fprintf(stderr, "trace_check: %s: %s at byte %lu\n", fname, msg, (unsigned long)(p - src));
    exit(1);
}

static void ws(void)
{
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')
        p++;
}

static int lit(const char *s)
{
    size_t n = strlen(s);
    ws();
    if (strncmp(p, s, n) == 0) {
        p += n;
        return 1;
    }
    return 0;
}

static void expect(const char *s)
{
    if (!lit(s))
        fail("unexpected input");
}

/* A string: returns a malloc'd copy of its raw contents (escapes kept). */
static char *str(void)
{
    const char *b;
    char *r;
    ws();
    if (*p != '"')
        fail("expected a string");
    b = ++p;
    while (*p != '"') {
        if (!*p || (unsigned char)*p < 0x20)
            fail("bad string");
        if (*p == '\\') {
            p++;
            if (*p == 'u') {
                int k;
                for (k = 1; k <= 4; k++)
                    if (!strchr("0123456789abcdefABCDEF", p[k]) || !p[k])
                        fail("bad \\u escape");
                p += 4;
            } else if (!strchr("\"\\/bfnrt", *p) || !*p) {
                fail("bad escape");
            }
        }
        p++;
    }
    r = (char *)malloc((size_t)(p - b) + 1);
    memcpy(r, b, (size_t)(p - b));
    r[p - b] = 0;
    p++;
    return r;
}

/* A number: returns its value; *is_int says whether it had no fraction or
 * exponent. */
static double num(int *is_int)
{
    char *e;
    double d;
    ws();
    if (*p != '-' && (*p < '0' || *p > '9'))
        fail("expected a number");
    *is_int = 1;
    {
        const char *q = p;
        if (*q == '-')
            q++;
        while (*q >= '0' && *q <= '9')
            q++;
        if (*q == '.' || *q == 'e' || *q == 'E')
            *is_int = 0;
    }
    d = strtod(p, &e);
    if (e == p)
        fail("bad number");
    p = e;
    return d;
}

static void skip_value(void);

static void skip_value(void)
{
    int dummy;
    ws();
    if (*p == '"') {
        free(str());
    } else if (*p == '{') {
        p++;
        if (lit("}"))
            return;
        do {
            free(str());
            expect(":");
            skip_value();
        } while (lit(","));
        expect("}");
    } else if (*p == '[') {
        p++;
        if (lit("]"))
            return;
        do
            skip_value();
        while (lit(","));
        expect("]");
    } else if (lit("true") || lit("false") || lit("null")) {
        return;
    } else {
        num(&dummy);
    }
}

typedef struct Ev {
    char *name;
    char ph;
    double ts, dur, tid;
    double value;
    int trap;
} Ev;

static Ev *evs;
static size_t nevs, capevs;
static int saw_main;

static void event(void)
{
    Ev e;
    int have_name = 0, have_ph = 0, have_ts = 0, have_dur = 0, have_pid = 0, have_tid = 0;
    int have_value = 0, have_tname = 0, is_int;
    memset(&e, 0, sizeof e);
    expect("{");
    if (!lit("}")) {
        do {
            char *k = str();
            expect(":");
            if (strcmp(k, "name") == 0) {
                e.name = str();
                have_name = 1;
            } else if (strcmp(k, "ph") == 0) {
                char *v = str();
                if (strlen(v) != 1 || !strchr("XCM", v[0]))
                    fail("unexpected ph");
                e.ph = v[0];
                free(v);
                have_ph = 1;
            } else if (strcmp(k, "ts") == 0) {
                e.ts = num(&is_int);
                have_ts = 1;
            } else if (strcmp(k, "dur") == 0) {
                e.dur = num(&is_int);
                if (e.dur < 0)
                    fail("negative dur");
                have_dur = 1;
            } else if (strcmp(k, "pid") == 0) {
                num(&is_int);
                have_pid = 1;
            } else if (strcmp(k, "tid") == 0) {
                e.tid = num(&is_int);
                have_tid = 1;
            } else if (strcmp(k, "args") == 0) {
                expect("{");
                if (!lit("}")) {
                    do {
                        char *a = str();
                        expect(":");
                        if (strcmp(a, "value") == 0) {
                            e.value = num(&is_int);
                            if (!is_int)
                                fail("counter value is not an integer");
                            have_value = 1;
                        } else if (strcmp(a, "trap") == 0) {
                            if (!lit("true"))
                                fail("trap must be true");
                            e.trap = 1;
                        } else if (strcmp(a, "name") == 0) {
                            char *v = str();
                            if (strcmp(v, "main") == 0)
                                saw_main = 1;
                            free(v);
                            have_tname = 1;
                        } else {
                            skip_value();
                        }
                        free(a);
                    } while (lit(","));
                    expect("}");
                }
            } else {
                skip_value();
            }
            free(k);
        } while (lit(","));
        expect("}");
    }
    if (!have_name || !have_ph || !have_pid || !have_tid)
        fail("event without name, ph, pid or tid");
    if (e.ph == 'X' && (!have_ts || !have_dur))
        fail("X event without ts or dur");
    if (e.ph == 'C' && (!have_ts || !have_value))
        fail("C event without ts or args.value");
    if (e.ph == 'M') {
        if (strcmp(e.name, "thread_name") != 0 || !have_tname)
            fail("M event that is not thread_name with args.name");
        free(e.name);
        return;
    }
    if (nevs == capevs) {
        capevs = capevs ? capevs * 2 : 256;
        evs = (Ev *)realloc(evs, capevs * sizeof(Ev));
        if (!evs)
            fail("out of memory");
    }
    evs[nevs++] = e;
}

static int cmp_x(const void *a, const void *b)
{
    const Ev *x = (const Ev *)a, *y = (const Ev *)b;
    if (x->tid != y->tid)
        return x->tid < y->tid ? -1 : 1;
    if (x->ts != y->ts)
        return x->ts < y->ts ? -1 : 1;
    /* same start: the longer (outer) one first */
    if (x->dur != y->dur)
        return x->dur > y->dur ? -1 : 1;
    return 0;
}

static int cmp_str(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

int main(int argc, char **argv)
{
    FILE *f;
    long n;
    char *buf, **lines;
    size_t i, j, nl = 0, nx = 0;
    Ev *xs;
    if (argc != 2) {
        fputs("usage: trace_check TRACE.json\n", stderr);
        return 2;
    }
    fname = argv[1];
    f = fopen(fname, "rb");
    if (!f) {
        fprintf(stderr, "trace_check: cannot open %s\n", fname);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    fseek(f, 0, SEEK_SET);
    buf = (char *)malloc((size_t)n + 1);
    if (!buf || fread(buf, 1, (size_t)n, f) != (size_t)n) {
        fprintf(stderr, "trace_check: cannot read %s\n", fname);
        return 1;
    }
    buf[n] = 0;
    fclose(f);
    src = p = buf;
    {
        int seen = 0;
        expect("{");
        if (!lit("}")) {
            do {
                char *k = str();
                expect(":");
                if (strcmp(k, "traceEvents") == 0) {
                    seen = 1;
                    expect("[");
                    if (!lit("]")) {
                        do
                            event();
                        while (lit(","));
                        expect("]");
                    }
                } else {
                    skip_value();
                }
                free(k);
            } while (lit(","));
            expect("}");
        }
        ws();
        if (*p)
            fail("trailing data");
        if (!seen)
            fail("no traceEvents");
        if (!saw_main)
            fail("no thread_name event for main");
    }
    /* nesting: per thread, sorted by start, each zone lies within the
     * innermost enclosing open one (a tolerance for rounding of printed
     * microseconds) */
    xs = (Ev *)malloc((nevs + 1) * sizeof(Ev));
    for (i = 0; i < nevs; i++)
        if (evs[i].ph == 'X')
            xs[nx++] = evs[i];
    qsort(xs, nx, sizeof(Ev), cmp_x);
    {
        size_t *stack = (size_t *)malloc((nx + 1) * sizeof(size_t)), ns = 0;
        for (i = 0; i < nx; i++) {
            while (ns && (xs[stack[ns - 1]].tid != xs[i].tid ||
                          xs[stack[ns - 1]].ts + xs[stack[ns - 1]].dur <= xs[i].ts + 0.0015))
                ns--;
            if (ns && xs[i].ts + xs[i].dur > xs[stack[ns - 1]].ts + xs[stack[ns - 1]].dur + 0.0015)
                fail("zones do not nest");
            stack[ns++] = i;
        }
        free(stack);
    }
    /* the implied summary */
    lines = (char **)malloc((nevs + 1) * sizeof(char *));
    for (i = 0; i < nevs; i++) {
        Ev *e = &evs[i];
        int dup = 0;
        size_t cnt = 0;
        double last_ts = -1, last = 0;
        for (j = 0; j < i; j++)
            if (evs[j].ph == e->ph && strcmp(evs[j].name, e->name) == 0)
                dup = 1;
        if (dup)
            continue;
        for (j = i; j < nevs; j++)
            if (evs[j].ph == e->ph && strcmp(evs[j].name, e->name) == 0) {
                cnt++;
                if (evs[j].ts >= last_ts) {
                    last_ts = evs[j].ts;
                    last = evs[j].value;
                }
            }
        lines[nl] = (char *)malloc(strlen(e->name) + 48);
        if (e->ph == 'X')
            sprintf(lines[nl], "zone %s %lu", e->name, (unsigned long)cnt);
        else
            sprintf(lines[nl], "count %s %.0f", e->name, last);
        nl++;
    }
    qsort(lines, nl, sizeof(char *), cmp_str);
    for (i = 0; i < nl; i++)
        printf("%s\n", lines[i]);
    return 0;
}
