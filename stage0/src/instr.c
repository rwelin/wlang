/* instr.c - the runtime's instrumentation recorder (spec 23); see instr.h.
 *
 * Names are interned by content (zones and counters aggregate by name).
 * Per name we keep the summary data (zone end count, counter total);
 * trace events are only kept when a trace is written.  Times come from
 * the monotonic clock (os_monotonic_ns) and are microseconds from
 * instr_begin.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "instr.h"
#include "interp.h"
#include "osdir.h"

typedef struct IName {
    char *p;
    U32 len;
    U32 zones;          /* zones of this name that ended */
    int is_zone, is_count;
    U64 total;          /* counter total (i64, wrapping) */
} IName;

typedef struct IEvent {
    U32 name;
    int kind;           /* 'X' zone, 'C' counter */
    int trap;           /* zone closed by a trap */
    double ts, dur;     /* microseconds */
    U64 value;          /* counter: total after the event */
} IEvent;

typedef struct IOpen {
    U32 name;
    double ts;
} IOpen;

static IName *names;
static U32 nnames, capnames;
static U32 *htab;
static U32 hmask;
static IEvent *events;
static U32 nevents, capevents;
static IOpen *open_zones;
static U32 nopen, capopen;
static U64 t0;
static int keep_events, active;

static double now_us(void)
{
    U64 d = u64_sub(os_monotonic_ns(), t0);
    return ((double)d.hi * 4294967296.0 + (double)d.lo) / 1000.0;
}

static U32 hash_bytes(const char *p, U32 len)
{
    U32 h = 2166136261UL, i;
    for (i = 0; i < len; i++)
        h = ((h ^ (U8)p[i]) * 16777619UL) & 0xFFFFFFFFUL;
    return h;
}

static U32 name_id(const char *p, U32 len)
{
    U32 h, i;
    if ((nnames + 1) * 2 > hmask) {
        U32 k;
        free(htab);
        hmask = hmask ? hmask * 2 + 1 : 63;
        htab = (U32 *)xmalloc((hmask + 1) * sizeof(U32));
        memset(htab, 0, (hmask + 1) * sizeof(U32));
        for (k = 0; k < nnames; k++) {
            i = hash_bytes(names[k].p, names[k].len) & hmask;
            while (htab[i])
                i = (i + 1) & hmask;
            htab[i] = k + 1;
        }
    }
    h = hash_bytes(p, len);
    for (i = h & hmask; htab[i]; i = (i + 1) & hmask) {
        IName *n = &names[htab[i] - 1];
        if (n->len == len && memcmp(n->p, p, len) == 0)
            return htab[i] - 1;
    }
    if (nnames == capnames)
        names = (IName *)grow_array(names, &capnames, nnames + 1, sizeof(IName));
    memset(&names[nnames], 0, sizeof(IName));
    names[nnames].p = (char *)xmalloc(len + 1);
    memcpy(names[nnames].p, p, len);
    names[nnames].p[len] = 0;
    names[nnames].len = len;
    names[nnames].total = U64_ZERO;
    htab[i] = nnames + 1;
    return nnames++;
}

static IEvent *new_event(void)
{
    if (nevents == capevents)
        events = (IEvent *)grow_array(events, &capevents, nevents + 1, sizeof(IEvent));
    return &events[nevents++];
}

void instr_begin(void)
{
    active = instr_opts.enabled;
    /* instr.out.trace: the default output is a trace in w-trace.json */
    keep_events = active && (instr_opts.trace_out || !instr_opts.summary_out);
    t0 = os_monotonic_ns();
}

void instr_zone_begin(const char *name, U32 len)
{
    if (!active)
        return;
    if (nopen == capopen)
        open_zones = (IOpen *)grow_array(open_zones, &capopen, nopen + 1, sizeof(IOpen));
    open_zones[nopen].name = name_id(name, len);
    names[open_zones[nopen].name].is_zone = 1;
    open_zones[nopen].ts = now_us();
    nopen++;
}

static void close_zone(int trap)
{
    IOpen *z = &open_zones[--nopen];
    double t = now_us();
    names[z->name].zones++;
    if (keep_events) {
        IEvent *e = new_event();
        e->name = z->name;
        e->kind = 'X';
        e->trap = trap;
        e->ts = z->ts;
        e->dur = t - z->ts;
        e->value = U64_ZERO;
    }
}

void instr_zone_end(void)
{
    if (active && nopen)
        close_zone(0);
}

void instr_count(const char *name, U32 len, U64 amount)
{
    U32 id;
    if (!active)
        return;
    id = name_id(name, len);
    names[id].is_count = 1;
    names[id].total = u64_add(names[id].total, amount);
    if (keep_events) {
        IEvent *e = new_event();
        e->name = id;
        e->kind = 'C';
        e->trap = 0;
        e->ts = now_us();
        e->dur = 0;
        e->value = names[id].total;
    }
}

void instr_trap_close(void)
{
    while (active && nopen)
        close_zone(1);
}

static void json_str(FILE *f, const char *p, U32 len)
{
    U32 i;
    fputc('"', f);
    for (i = 0; i < len; i++) {
        U8 c = (U8)p[i];
        if (c == '"' || c == '\\')
            fprintf(f, "\\%c", c);
        else if (c < 0x20)
            fprintf(f, "\\u%04x", (unsigned)c);
        else
            fputc(c, f);
    }
    fputc('"', f);
}

static void write_trace(const char *path)
{
    FILE *f = fopen(path, "w");
    U32 i;
    char num[24];
    if (!f)
        return;
    fputs("{\"traceEvents\":[\n", f);
    fputs("{\"name\":\"thread_name\",\"ph\":\"M\",\"pid\":1,\"tid\":1,\"args\":{\"name\":\"main\"}}", f);
    for (i = 0; i < nevents; i++) {
        IEvent *e = &events[i];
        fputs(",\n{\"name\":", f);
        json_str(f, names[e->name].p, names[e->name].len);
        if (e->kind == 'X') {
            fprintf(f, ",\"ph\":\"X\",\"ts\":%.3f,\"dur\":%.3f,\"pid\":1,\"tid\":1", e->ts, e->dur);
            if (e->trap)
                fputs(",\"args\":{\"trap\":true}", f);
            fputc('}', f);
        } else {
            i64_to_dec(e->value, num);
            fprintf(f, ",\"ph\":\"C\",\"ts\":%.3f,\"pid\":1,\"tid\":1,\"args\":{\"value\":%s}}", e->ts, num);
        }
    }
    fputs("\n]}\n", f);
    fclose(f);
}

typedef struct SLine {
    char *p;
    U32 len;
} SLine;

static int cmp_lines(const void *a, const void *b)
{
    const SLine *x = (const SLine *)a, *y = (const SLine *)b;
    U32 n = x->len < y->len ? x->len : y->len;
    int c = memcmp(x->p, y->p, n);
    if (c)
        return c;
    return x->len < y->len ? -1 : x->len > y->len ? 1 : 0;
}

static void add_line(SLine *l, const char *kind, IName *nm, const char *num)
{
    U32 k = (U32)strlen(kind), d = (U32)strlen(num);
    l->len = k + 1 + nm->len + 1 + d;
    l->p = (char *)xmalloc(l->len + 1);
    memcpy(l->p, kind, k);
    l->p[k] = ' ';
    memcpy(l->p + k + 1, nm->p, nm->len);
    l->p[k + 1 + nm->len] = ' ';
    memcpy(l->p + k + 2 + nm->len, num, d);
}

/* instr.out.summary: "zone NAME N" and "count NAME TOTAL", sorted */
static void write_summary(const char *path)
{
    FILE *f;
    SLine *lines;
    char num[24];
    U32 n = 0, i;
    lines = (SLine *)xmalloc((2 * nnames + 1) * sizeof(SLine));
    for (i = 0; i < nnames; i++) {
        if (names[i].is_zone) {
            sprintf(num, "%lu", (unsigned long)names[i].zones);
            add_line(&lines[n++], "zone", &names[i], num);
        }
        if (names[i].is_count) {
            i64_to_dec(names[i].total, num);
            add_line(&lines[n++], "count", &names[i], num);
        }
    }
    qsort(lines, n, sizeof(SLine), cmp_lines);
    f = strcmp(path, "-") == 0 ? stderr : fopen(path, "w");
    for (i = 0; i < n; i++) {
        if (f) {
            fwrite(lines[i].p, 1, lines[i].len, f);
            fputc('\n', f);
        }
        free(lines[i].p);
    }
    free(lines);
    if (f && f != stderr)
        fclose(f);
    else if (f)
        fflush(f);
}

void instr_write(void)
{
    U32 i;
    if (active) {
        if (instr_opts.trace_out || !instr_opts.summary_out)
            write_trace(instr_opts.trace_out ? instr_opts.trace_out : "w-trace.json");
        if (instr_opts.summary_out)
            write_summary(instr_opts.summary_out);
    }
    for (i = 0; i < nnames; i++)
        free(names[i].p);
    free(names);
    free(htab);
    free(events);
    free(open_zones);
    names = 0;
    htab = 0;
    events = 0;
    open_zones = 0;
    nnames = capnames = hmask = nevents = capevents = nopen = capopen = 0;
    active = 0;
}
