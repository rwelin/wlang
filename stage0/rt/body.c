/* ==== W runtime, part 2: the runtime proper ====
 *
 * Traps (spec 17), the frame region (14.6), the heap allocator (14.8,
 * 18.3), static and host data (14.4), the System on C89 stdio (18.2) with
 * one POSIX hook (directory listing, clocks, stack limit; -DW_NO_POSIX for
 * the C89-only fallback), instrumentation (23), and the entry points for
 * programs and test builds (19).  It behaves byte for byte like stage0's
 * interpreter host (stage0/src/host.c, interp.c).
 *
 * The generated part of the file before this text defines: w_static (the
 * static data: poison header at 0, its 64 zero bytes, the static header at
 * 80, string data from 96), W_NDATA, w_sites/w_files/w_msgs, the type and
 * error name tables, w_err_core, the entry point W_ENTRY or the test table,
 * and the configuration macros W_TEST, W_INSTR, W_EXIT_SITE.
 */

#define W_ST_POISON 0
#define W_ST_HDR 80
#define W_ST_DATA 96

static void w_poison(void)
{
}

/* ---- little-endian memory access (the target is little-endian) ---- */
static w_u32 w_rd32(const unsigned char *p)
{
    w_u32 v;
    memcpy(&v, p, 4);
    return v;
}
static w_u64 w_rd64(const unsigned char *p)
{
    w_u64 v;
    memcpy(&v, p, 8);
    return v;
}
static void w_wr32(unsigned char *p, w_u32 v)
{
    memcpy(p, &v, 4);
}
static void w_wr64(unsigned char *p, w_u64 v)
{
    memcpy(p, &v, 8);
}
static w_u64 w_ptrbits(const void *p)
{
    w_u64 v;
    memcpy(&v, &p, 8);
    return v;
}
static void *w_bitsptr(w_u64 v)
{
    void *p;
    memcpy(&p, &v, 8);
    return p;
}
static W_UNUSED w_u64 w_fnbits(w_fnptr f)
{
    w_u64 v;
    memcpy(&v, &f, 8);
    return v;
}
static w_u64 w_bits_of_f64(double d)
{
    w_u64 v;
    memcpy(&v, &d, 8);
    return v;
}
static double w_f64_of_bits(w_u64 u)
{
    double d;
    memcpy(&d, &u, 8);
    return d;
}
static w_u32 w_bits_of_f32(float f)
{
    w_u32 v;
    memcpy(&v, &f, 4);
    return v;
}
static float w_f32_of_bits(w_u32 u)
{
    float f;
    memcpy(&f, &u, 4);
    return f;
}
static double w_fbits(w_u32 hi, w_u32 lo)
{
    unsigned char b[8];
    w_wr32(b, lo);
    w_wr32(b + 4, hi);
    return w_f64_of_bits(w_rd64(b));
}

static void w_fatal(const char *msg)
{
    fflush(stdout);
    fputs("w runtime: ", stderr);
    fputs(msg, stderr);
    fputc('\n', stderr);
    exit(70);
}

static void *w_xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p)
        w_fatal("out of memory");
    return p;
}

static void *w_xrealloc(void *p, size_t n)
{
    p = realloc(p, n ? n : 1);
    if (!p)
        w_fatal("out of memory");
    return p;
}

/* ---- a growable byte buffer ---- */
typedef struct w_buf {
    char *p;
    size_t n, cap;
} w_buf;

static void w_buf_putn(w_buf *b, const char *s, size_t n)
{
    if (b->n + n + 1 > b->cap) {
        size_t c = b->cap ? b->cap : 256;
        while (c < b->n + n + 1)
            c *= 2;
        b->p = (char *)w_xrealloc(b->p, c);
        b->cap = c;
    }
    if (n)
        memcpy(b->p + b->n, s, n);
    b->n += n;
}
static void w_buf_puts(w_buf *b, const char *s)
{
    w_buf_putn(b, s, strlen(s));
}
static void w_buf_putc(w_buf *b, int c)
{
    char ch = (char)c;
    w_buf_putn(b, &ch, 1);
}

/* decimal formatting of 64-bit values (buf: 24 bytes) */
static int w_fmt_u64(char *buf, w_u64 v)
{
    char t[24];
    int n = 0, i;
    do {
        t[n++] = (char)('0' + W_LO32(W_UREM64(v, W_KU(10))));
        v = W_UDIV64(v, W_KU(10));
    } while (!W_ISZ(v));
    for (i = 0; i < n; i++)
        buf[i] = t[n - 1 - i];
    buf[n] = 0;
    return n;
}
static int w_fmt_s64(char *buf, w_i64 v)
{
    if (W_ISNEG(v)) {
        buf[0] = '-';
        return 1 + w_fmt_u64(buf + 1, W_SUBW_U(W_KU(0), W_S2U(v)));
    }
    return w_fmt_u64(buf, W_S2U(v));
}
static void w_buf_dec(w_buf *b, w_u64 v, int sgn)
{
    char t[24];
    if (sgn)
        w_fmt_s64(t, W_U2S(v));
    else
        w_fmt_u64(t, v);
    w_buf_puts(b, t);
}

/* ---- output streams (the runtime's stdout/stderr writers) ---- */
static int w_capture;           /* test builds: output captured per test */
static w_buf w_cap_out;
static void *w_files_open[64];

static int w_out_bytes(int err, const unsigned char *p, size_t n)
{
    FILE *f = err ? stderr : stdout;
    int ok;
    if (w_capture) {
        w_buf_putn(&w_cap_out, (const char *)p, n);
        return 1;
    }
    if (err)
        fflush(stdout);
    ok = !n || fwrite(p, 1, n, f) == n;
    if (err)
        fflush(stderr);
    return ok;
}

static void w_close_files(void)
{
    int i;
    for (i = 1; i < 64; i++)
        if (w_files_open[i]) {
            fclose((FILE *)w_files_open[i]);
            w_files_open[i] = 0;
        }
}

/* ---- instrumentation (spec 23) ---- */
#if W_INSTR
typedef struct w_iname {
    char *p;
    w_u32 len, zones;
    int is_zone, is_count;
    w_u64 total;
} w_iname;
typedef struct w_ievent {
    w_u32 name;
    int kind, trap;
    double ts, dur;
    w_u64 value;
} w_ievent;
typedef struct w_iopen {
    w_u32 name;
    double ts;
} w_iopen;
static w_iname *w_inames;
static w_u32 w_ninames, w_capinames, *w_ihtab, w_ihmask;
static w_ievent *w_ievents;
static w_u32 w_nievents, w_capievents;
static w_iopen *w_iopens;
static w_u32 w_niopen, w_capiopen;
static double w_it0;
static int w_ikeep;
static const char *w_trace_out, *w_summary_out;
static double w_mono_us(void);

static w_u32 w_ihash(const char *p, w_u32 len)
{
    w_u32 h = 2166136261UL, i;
    for (i = 0; i < len; i++)
        h = ((h ^ (unsigned char)p[i]) * 16777619UL) & 0xFFFFFFFFUL;
    return h;
}

static w_u32 w_iname_id(const char *p, w_u32 len)
{
    w_u32 i;
    if ((w_ninames + 1) * 2 > w_ihmask) {
        w_u32 k;
        free(w_ihtab);
        w_ihmask = w_ihmask ? w_ihmask * 2 + 1 : 63;
        w_ihtab = (w_u32 *)w_xmalloc((w_ihmask + 1) * sizeof(w_u32));
        memset(w_ihtab, 0, (w_ihmask + 1) * sizeof(w_u32));
        for (k = 0; k < w_ninames; k++) {
            i = w_ihash(w_inames[k].p, w_inames[k].len) & w_ihmask;
            while (w_ihtab[i])
                i = (i + 1) & w_ihmask;
            w_ihtab[i] = k + 1;
        }
    }
    for (i = w_ihash(p, len) & w_ihmask; w_ihtab[i]; i = (i + 1) & w_ihmask) {
        w_iname *n = &w_inames[w_ihtab[i] - 1];
        if (n->len == len && memcmp(n->p, p, len) == 0)
            return w_ihtab[i] - 1;
    }
    if (w_ninames == w_capinames) {
        w_capinames = w_capinames ? w_capinames * 2 : 16;
        w_inames = (w_iname *)w_xrealloc(w_inames, w_capinames * sizeof(w_iname));
    }
    memset(&w_inames[w_ninames], 0, sizeof(w_iname));
    w_inames[w_ninames].p = (char *)w_xmalloc(len + 1);
    memcpy(w_inames[w_ninames].p, p, len);
    w_inames[w_ninames].p[len] = 0;
    w_inames[w_ninames].len = len;
    w_inames[w_ninames].total = W_KU(0);
    w_ihtab[i] = w_ninames + 1;
    return w_ninames++;
}

static w_ievent *w_new_event(void)
{
    if (w_nievents == w_capievents) {
        w_capievents = w_capievents ? w_capievents * 2 : 256;
        w_ievents = (w_ievent *)w_xrealloc(w_ievents, w_capievents * sizeof(w_ievent));
    }
    return &w_ievents[w_nievents++];
}

static void w_instr_begin(void)
{
    w_trace_out = W_TRACE_OUT;
    w_summary_out = W_SUMMARY_OUT;
    w_ikeep = w_trace_out || !w_summary_out;
    w_it0 = w_mono_us();
}

static void w_zone_begin(w_u32 off, w_u32 len)
{
    if (w_niopen == w_capiopen) {
        w_capiopen = w_capiopen ? w_capiopen * 2 : 16;
        w_iopens = (w_iopen *)w_xrealloc(w_iopens, w_capiopen * sizeof(w_iopen));
    }
    w_iopens[w_niopen].name = w_iname_id((const char *)W_SD + W_ST_DATA + off, len);
    w_inames[w_iopens[w_niopen].name].is_zone = 1;
    w_iopens[w_niopen].ts = w_mono_us() - w_it0;
    w_niopen++;
}

static void w_close_zone(int trap)
{
    w_iopen *z = &w_iopens[--w_niopen];
    double t = w_mono_us() - w_it0;
    w_inames[z->name].zones++;
    if (w_ikeep) {
        w_ievent *e = w_new_event();
        e->name = z->name;
        e->kind = 'X';
        e->trap = trap;
        e->ts = z->ts;
        e->dur = t - z->ts;
        e->value = W_KU(0);
    }
}

static void w_zone_end(void)
{
    if (w_niopen)
        w_close_zone(0);
}

static void w_count(w_u32 off, w_u32 len, w_i64 amount)
{
    w_u32 id = w_iname_id((const char *)W_SD + W_ST_DATA + off, len);
    w_inames[id].is_count = 1;
    w_inames[id].total = W_ADDW_U(w_inames[id].total, W_S2U(amount));
    if (w_ikeep) {
        w_ievent *e = w_new_event();
        e->name = id;
        e->kind = 'C';
        e->trap = 0;
        e->ts = w_mono_us() - w_it0;
        e->dur = 0;
        e->value = w_inames[id].total;
    }
}

static void w_json_str(FILE *f, const char *p, w_u32 len)
{
    w_u32 i;
    fputc('"', f);
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)p[i];
        if (c == '"' || c == '\\')
            fprintf(f, "\\%c", c);
        else if (c < 0x20)
            fprintf(f, "\\u%04x", (unsigned)c);
        else
            fputc(c, f);
    }
    fputc('"', f);
}

static void w_write_trace(const char *path)
{
    FILE *f = fopen(path, "w");
    w_u32 i;
    char num[24];
    if (!f)
        return;
    fputs("{\"traceEvents\":[\n", f);
    fputs("{\"name\":\"thread_name\",\"ph\":\"M\",\"pid\":1,\"tid\":1,\"args\":{\"name\":\"main\"}}", f);
    for (i = 0; i < w_nievents; i++) {
        w_ievent *e = &w_ievents[i];
        fputs(",\n{\"name\":", f);
        w_json_str(f, w_inames[e->name].p, w_inames[e->name].len);
        if (e->kind == 'X') {
            fprintf(f, ",\"ph\":\"X\",\"ts\":%.3f,\"dur\":%.3f,\"pid\":1,\"tid\":1", e->ts, e->dur);
            if (e->trap)
                fputs(",\"args\":{\"trap\":true}", f);
            fputc('}', f);
        } else {
            w_fmt_s64(num, W_U2S(e->value));
            fprintf(f, ",\"ph\":\"C\",\"ts\":%.3f,\"pid\":1,\"tid\":1,\"args\":{\"value\":%s}}", e->ts, num);
        }
    }
    fputs("\n]}\n", f);
    fclose(f);
}

typedef struct w_sline {
    char *p;
    size_t len;
} w_sline;

static int w_cmp_lines(const void *a, const void *b)
{
    const w_sline *x = (const w_sline *)a, *y = (const w_sline *)b;
    size_t n = x->len < y->len ? x->len : y->len;
    int c = memcmp(x->p, y->p, n);
    if (c)
        return c;
    return x->len < y->len ? -1 : x->len > y->len ? 1 : 0;
}

static void w_add_line(w_sline *l, const char *kind, w_iname *nm, const char *num)
{
    size_t k = strlen(kind), d = strlen(num);
    l->len = k + 1 + nm->len + 1 + d;
    l->p = (char *)w_xmalloc(l->len + 1);
    memcpy(l->p, kind, k);
    l->p[k] = ' ';
    memcpy(l->p + k + 1, nm->p, nm->len);
    l->p[k + 1 + nm->len] = ' ';
    memcpy(l->p + k + 2 + nm->len, num, d);
}

static void w_write_summary(const char *path)
{
    FILE *f;
    w_sline *lines = (w_sline *)w_xmalloc((2 * w_ninames + 1) * sizeof(w_sline));
    char num[24];
    w_u32 n = 0, i;
    for (i = 0; i < w_ninames; i++) {
        if (w_inames[i].is_zone) {
            sprintf(num, "%lu", (unsigned long)w_inames[i].zones);
            w_add_line(&lines[n++], "zone", &w_inames[i], num);
        }
        if (w_inames[i].is_count) {
            w_fmt_s64(num, W_U2S(w_inames[i].total));
            w_add_line(&lines[n++], "count", &w_inames[i], num);
        }
    }
    qsort(lines, n, sizeof(w_sline), w_cmp_lines);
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

static void w_instr_trap_close(void)
{
    while (w_niopen)
        w_close_zone(1);
}

static void w_instr_write(void)
{
    if (w_trace_out || !w_summary_out)
        w_write_trace(w_trace_out ? w_trace_out : "w-trace.json");
    if (w_summary_out)
        w_write_summary(w_summary_out);
}
#else
#define w_instr_begin() ((void)0)
#define w_instr_trap_close() ((void)0)
#define w_instr_write() ((void)0)
#endif

/* ---- traps (spec 17) ---- */
static w_buf w_report;
#if W_TEST
static jmp_buf w_test_jb;
static int w_in_test;
#endif

static void w_put_site(w_buf *b, w_u32 site)
{
    const w_site *s = &w_sites[site];
    char t[24];
    w_buf_puts(b, w_files[s->file]);
    sprintf(t, ":%lu:%lu", (unsigned long)s->line, (unsigned long)s->col);
    w_buf_puts(b, t);
}

static void w_put_fname(w_buf *b, w_u32 site)
{
    const w_site *s = &w_sites[site];
    w_buf_putn(b, (const char *)W_SD + W_ST_DATA + s->func, s->func_len);
}

static void w_frame_reset(void);

/* Writes the report (kind and message already in w_report after
 * "trap: "), then flushes, writes instrumentation output and aborts; in a
 * test build, returns to the test runner. */
static void w_trap_end(w_u32 site, w_u32 cs) W_NORETURN;
static void w_trap_end(w_u32 site, w_u32 cs)
{
    w_buf *b = &w_report;
    w_instr_trap_close();
    w_buf_putc(b, '\n');
    if (site) {
        const w_site *s = &w_sites[site];
        w_buf_puts(b, "  at ");
        w_put_site(b, site);
        w_buf_puts(b, " in ");
        w_put_fname(b, site);
        w_buf_putc(b, '\n');
        if ((s->kind & 1) && s->cond_len) {
            w_buf_puts(b, "  condition: ");
            w_buf_putn(b, (const char *)W_SD + W_ST_DATA + s->cond, s->cond_len);
            w_buf_putc(b, '\n');
        }
        if ((s->kind & 2) && cs) {
            w_buf_puts(b, "  called from ");
            w_put_site(b, cs);
            w_buf_putc(b, '\n');
        }
    }
#if W_TEST
    if (w_in_test)
        longjmp(w_test_jb, 1);
#endif
    fflush(stdout);
    fwrite(b->p, 1, b->n, stderr);
    fflush(stderr);
    w_instr_write();
    w_close_files();
    abort();
}

static void w_trap_begin(void)
{
    w_report.n = 0;
    w_buf_puts(&w_report, "trap: ");
}

/* kind and message as one constant "kind: message" */
static void w_trap(w_u32 site, w_u32 msg)
{
    w_trap_begin();
    w_buf_puts(&w_report, w_msgs[msg]);
    w_trap_end(site, 0);
}

static void w_trap_cs(w_u32 site, w_u32 msg, w_u32 cs)
{
    w_trap_begin();
    w_buf_puts(&w_report, w_msgs[msg]);
    w_trap_end(site, cs);
}

static void w_trap_k(w_u32 site, const char *kind, const char *msg)
{
    w_trap_begin();
    w_buf_puts(&w_report, kind);
    w_buf_puts(&w_report, ": ");
    w_buf_puts(&w_report, msg);
    w_trap_end(site, 0);
}

/* message template with \001 placeholders for the values */
static void w_trap_vals(w_u32 site, w_u32 msg, const w_u64 *v, int sgn) W_NORETURN;
static void w_trap_vals(w_u32 site, w_u32 msg, const w_u64 *v, int sgn)
{
    const char *m = w_msgs[msg];
    int k = 0;
    w_trap_begin();
    for (; *m; m++) {
        if (*m == 1)
            w_buf_dec(&w_report, v[k++], sgn);
        else
            w_buf_putc(&w_report, *m);
    }
    w_trap_end(site, 0);
}

static void w_trap1(w_u32 site, w_u32 msg, w_u64 v, int sgn)
{
    w_trap_vals(site, msg, &v, sgn);
}

static void w_trap2(w_u32 site, w_u32 msg, w_i64 a, w_i64 b)
{
    w_u64 v[2];
    v[0] = W_S2U(a);
    v[1] = W_S2U(b);
    w_trap_vals(site, msg, v, 1);
}

static void w_trap3(w_u32 site, w_u32 msg, w_i64 a, w_i64 b, w_i64 c)
{
    w_u64 v[3];
    v[0] = W_S2U(a);
    v[1] = W_S2U(b);
    v[2] = W_S2U(c);
    w_trap_vals(site, msg, v, 1);
}

static void w_trap_stale(w_u32 site, const unsigned char *hdr, w_u32 gen)
{
    w_u32 found = w_rd32(hdr), flags = w_rd32(hdr + 4);
    char t[200];
    if (flags & W_HF_POISON)
        w_trap_k(site, "poison", "access through a poison reference");
    sprintf(t, "reference expects generation %lu, %s header has generation %lu%s", (unsigned long)gen,
            (flags & W_HF_FRAME) ? "frame" : (flags & W_HF_STATIC) ? "static" : "heap", (unsigned long)found,
            (flags & W_HF_FRAME) ? " (the local's frame has ended)" : found == W_GEN_RETIRED ? " (retired)" : "");
    w_trap_k(site, "stale", t);
}

static void w_put_tname(w_buf *b, w_u32 tid)
{
    if (tid < W_NTID && w_tnames[tid][1])
        w_buf_putn(b, (const char *)W_SD + W_ST_DATA + w_tnames[tid][0], w_tnames[tid][1]);
}

static void w_trap_tid(w_u32 site, w_u32 have, w_u32 want)
{
    w_buf b;
    b.p = 0;
    b.n = b.cap = 0;
    w_buf_puts(&b, "any holds ");
    if (have == W_TID_HOST)
        w_buf_puts(&b, "host");
    else if (have < W_NTID && w_tnames[have][1])
        w_put_tname(&b, have);
    else
        w_buf_puts(&b, "?");
    w_buf_puts(&b, ", not ");
    w_put_tname(&b, want);
    if (b.n > 290)
        b.n = 290;
    w_buf_putc(&b, 0);
    w_trap_k(site, "any type", b.p);
}

static void w_trap_strb(w_u32 site, w_u64 i)
{
    char t[100];
    sprintf(t, "index %lu is not on a code point boundary", (unsigned long)W_LO32(i));
    w_trap_k(site, "string boundary", t);
}

static void w_trap_stack(w_u32 site)
{
    w_trap_k(site, "stack overflow", "C stack exhausted");
}

static void w_trap_internal(const char *what)
{
    w_trap_k(0, "internal", what);
}

/* panic / assert with a formatted message (trap.format.values) */
static w_buf w_mb;
static void w_mb_begin(void)
{
    w_mb.n = 0;
}
static void w_mb_data(w_u32 off, w_u32 len)
{
    w_buf_putn(&w_mb, (const char *)W_SD + W_ST_DATA + off, len);
}
static void w_mb_s(w_i64 v)
{
    w_buf_dec(&w_mb, W_S2U(v), 1);
}
static void w_mb_u(w_u64 v)
{
    w_buf_dec(&w_mb, v, 0);
}
static unsigned w_flt_format(char *out, double d, int bits);
static void w_mb_f(double d, int bits)
{
    char t[40];
    w_flt_format(t, d, bits);
    w_buf_puts(&w_mb, t);
}
static void w_mb_bool(int b)
{
    w_buf_puts(&w_mb, b ? "true" : "false");
}
static void w_put_utf8(w_buf *b, w_u32 r)
{
    if (r < 0x80) {
        w_buf_putc(b, (int)r);
    } else if (r < 0x800) {
        w_buf_putc(b, (int)(0xC0 | (r >> 6)));
        w_buf_putc(b, (int)(0x80 | (r & 0x3F)));
    } else if (r < 0x10000) {
        w_buf_putc(b, (int)(0xE0 | (r >> 12)));
        w_buf_putc(b, (int)(0x80 | ((r >> 6) & 0x3F)));
        w_buf_putc(b, (int)(0x80 | (r & 0x3F)));
    } else {
        w_buf_putc(b, (int)(0xF0 | (r >> 18)));
        w_buf_putc(b, (int)(0x80 | ((r >> 12) & 0x3F)));
        w_buf_putc(b, (int)(0x80 | ((r >> 6) & 0x3F)));
        w_buf_putc(b, (int)(0x80 | (r & 0x3F)));
    }
}
static void w_mb_rune(w_u32 r)
{
    w_put_utf8(&w_mb, r);
}
static void w_mb_err(w_u32 e)
{
    if (e < W_NERR)
        w_buf_putn(&w_mb, (const char *)W_SD + W_ST_DATA + w_errs[e][0], w_errs[e][1]);
}
static void w_mb_cstr(const char *s)
{
    w_buf_puts(&w_mb, s);
}
static void w_mb_str(w_slice s, w_u32 site)
{
    if (!W_ISZ(s.len)) {
        W_CHKGEN(s, site);
        w_buf_putn(&w_mb, (const char *)s.addr, W_SIZE(s.len));
    }
}
static void w_trap_mb(w_u32 site, const char *kind, w_u32 cs)
{
    if (w_mb.n > 500)
        w_mb.n = 500;
    w_trap_begin();
    w_buf_puts(&w_report, kind);
    w_buf_puts(&w_report, ": ");
    w_buf_putn(&w_report, w_mb.p ? w_mb.p : "", w_mb.n);
    w_trap_end(site, cs);
}

static int w_streq(w_slice a, w_slice b, w_u32 site)
{
    size_t n;
    if (!W_EQ(a.len, b.len))
        return 0;
    if (W_ISZ(a.len))
        return 1;
    n = W_SIZE(a.len);
    W_CHKGEN(a, site);
    W_CHKGEN(b, site);
    return memcmp(a.addr, b.addr, n) == 0;
}

/* ---- conversions that would be undefined in C (spec 7.9) ---- */
static double w_fcast(double d, double lo, double hi, w_u32 site, int fbits, const char *tname)
{
    double t;
    char b[120], f[40];
    if (d != d) {
        sprintf(b, "NaN cannot be converted to %s", tname);
        w_trap_k(site, "cast", b);
    }
    t = d < 0 ? ceil(d) : floor(d);
    if (!(t >= lo && t < hi)) {
        w_flt_format(f, d, fbits);
        sprintf(b, "%s is out of range for %s", f, tname);
        w_trap_k(site, "cast", b);
    }
    return t;
}

/* f64 -> f32 rounding without C undefined behaviour (spec 7.9) */
static float w_f32(double d)
{
    if (d > FLT_MAX || d < -FLT_MAX) {
        double lim = (double)FLT_MAX + ldexp(1.0, 103);
        if (d != d)
            return (float)d;
        if (d >= lim)
            return (float)HUGE_VAL;
        if (d <= -lim)
            return (float)-HUGE_VAL;
        return d > 0 ? FLT_MAX : -FLT_MAX;
    }
    return (float)d;
}

/* a float comparison of a value with itself (NaN-aware, without a
 * tautological C comparison) */
static int w_fself(double a, double b, int op)
{
    switch (op) {
    case 0: return a == b;
    case 1: return a != b;
    case 2: return a < b;
    case 3: return a <= b;
    case 4: return a > b;
    default: return a >= b;
    }
}

/* min and max of floats (spec builtin.minmax.float): a NaN operand is the
 * result (the first one if both are); otherwise the smaller (larger) value,
 * with -0.0 below +0.0. */
static W_UNUSED int w_fneg(double a)
{
    static const double negz = -0.0;
    return a < 0 || (a == 0 && memcmp(&a, &negz, sizeof a) == 0);
}
static double w_fmin(double a, double b)
{
    if (a != a) return a;
    if (b != b) return b;
    if (a < b) return a;
    if (b < a) return b;
    return w_fneg(a) ? a : b;
}
static double w_fmax(double a, double b)
{
    if (a != a) return a;
    if (b != b) return b;
    if (a > b) return a;
    if (b > a) return b;
    return w_fneg(a) ? b : a;
}

/* IEEE division with a zero divisor, without C undefined behaviour */
static double w_fdiv(double a, double b)
{
    if (b == 0.0) {
        if (a != a || a == 0.0)
            return w_fbits(0x7FF80000UL, 0);
        return ((a < 0) != ((W_HI32(w_bits_of_f64(b)) >> 31) != 0)) ? -HUGE_VAL : HUGE_VAL;
    }
    return a / b;
}

/* ---- the frame region (spec 14.6; design.md 3.3) ---- */
#define W_POOL_SIZE ((size_t)1 << 20)
#define W_BOX_LIMIT (W_POOL_SIZE + ((size_t)64 << 20))
static unsigned char *w_fr;
static w_u32 *w_fslot, w_fcap, w_fdepth;
static size_t w_pool_next, w_box_top;

static unsigned char *w_frame_enter(w_u32 size, unsigned char **hdr, w_u32 *gen, w_u32 cs)
{
    w_u32 d;
    size_t sz = ((size_t)size + 15) & ~(size_t)15;
    unsigned char *box;
    if (!w_fr) {
        w_fr = (unsigned char *)w_xmalloc(W_BOX_LIMIT);
        w_box_top = W_POOL_SIZE;
    }
    d = ++w_fdepth;
    if (d >= w_fcap) {
        w_u32 old = w_fcap, i;
        w_fcap = w_fcap ? w_fcap * 2 : 256;
        while (w_fcap <= d)
            w_fcap *= 2;
        w_fslot = (w_u32 *)w_xrealloc(w_fslot, w_fcap * sizeof(w_u32));
        for (i = old; i < w_fcap; i++)
            w_fslot[i] = 0xFFFFFFFFUL;
    }
    if (w_fslot[d] == 0xFFFFFFFFUL) {
        size_t h = w_pool_next;
        if (h + 16 > W_POOL_SIZE) {
            w_fdepth--;
            w_trap_k(cs, "frame region", "frame region exhausted (header pool)");
        }
        w_pool_next += 16;
        w_wr32(w_fr + h, 1);
        w_wr32(w_fr + h + 4, W_HF_FRAME);
        w_wr64(w_fr + h + 8, W_OFSIZE(W_BOX_LIMIT - h - 16));
        w_fslot[d] = (w_u32)h;
    }
    if (sz > W_BOX_LIMIT - w_box_top) {
        w_fdepth--;
        w_trap_k(cs, "frame region", "frame region exhausted (box stack)");
    }
    *hdr = w_fr + w_fslot[d];
    *gen = w_rd32(*hdr);
    box = w_fr + w_box_top;
    w_box_top += sz;
    return box;
}

static void w_frame_exit(unsigned char *box, unsigned char *hdr)
{
    w_u32 d = w_fdepth--, g = w_rd32(hdr) + 1;
    w_wr32(hdr, g);
    if (g == W_GEN_RETIRED)
        w_fslot[d] = 0xFFFFFFFFUL;
    w_box_top = (size_t)(box - w_fr);
}

static W_UNUSED void w_frame_reset(void)
{
    w_u32 d;
    for (d = w_fdepth; d > 0; d--) {
        unsigned char *m = w_fr + w_fslot[d];
        w_u32 g = w_rd32(m) + 1;
        w_wr32(m, g);
        if (g == W_GEN_RETIRED)
            w_fslot[d] = 0xFFFFFFFFUL;
    }
    w_fdepth = 0;
    w_box_top = W_POOL_SIZE;
}

/* ---- host data: runtime objects under static headers (System, args, env) ---- */
static unsigned char *w_host_cur;
static size_t w_host_used, w_host_cap;

/* zeroed, 8-aligned bytes; *hoff = distance from their chunk's header */
static unsigned char *w_host_alloc(size_t n, w_u32 *hoff)
{
    size_t off = (w_host_used + 7) & ~(size_t)7;
    if (!w_host_cur || off + n > w_host_cap) {
        size_t cap = n + 16 > 65536 ? n + 16 : 65536;
        w_host_cur = (unsigned char *)w_xmalloc(cap);
        memset(w_host_cur, 0, cap);
        w_wr32(w_host_cur, 0);
        w_wr32(w_host_cur + 4, W_HF_STATIC);
        w_wr64(w_host_cur + 8, W_OFSIZE(cap - 16));
        w_host_cap = cap;
        off = 16;
    }
    w_host_used = off + n;
    *hoff = (w_u32)off;
    return w_host_cur + off;
}

static w_ref w_host_ref(unsigned char *p, w_u32 hoff)
{
    w_ref r;
    r.addr = p;
    r.gen = 0;
    r.hoff = hoff;
    return r;
}

/* ---- the heap (spec 14.8, core.alloc.runtime) ----
 * Block layout: [meta 16][header 16][payload]; for align > 16 the payload
 * is at header + align, as in the interpreter.  Freed blocks keep their
 * header (with the generation bumped) and are reused for later
 * allocations of the same size class, never under the same generation
 * (I1-I3).  Nothing is returned to malloc (I4). */
#define W_HMAGIC 0x57010000UL   /* allocator-owned flag bits 16..31 */
#define W_NCLS 128
#define W_CLS_FREE 0x80000000UL
#define W_CLS_BIG 0x40000000UL  /* over-aligned blocks (| payload offset): never reused */
#define W_START(cls) (((cls) & W_CLS_BIG) ? (size_t)((cls) & 0xFFFFUL) : (size_t)16)
typedef struct w_meta {
    w_u32 cls, owner, site, seq;
} w_meta;
static unsigned char *w_freel[W_NCLS];
static w_u32 w_seq;
#if W_TEST
typedef struct w_live {
    unsigned char *hdr;
    w_u32 seq;
} w_live;
static w_live *w_lives;
static size_t w_nlives, w_caplives;
#endif

static w_u32 w_cls_of(size_t n, size_t *cap)
{
    size_t c;
    w_u32 k;
    if (n <= 256) {
        k = (w_u32)((n + 15) / 16);
        if (k == 0)
            k = 1;
        *cap = (size_t)k * 16;
        return k;
    }
    k = 16;
    c = 256;
    for (;;) {
        size_t q = c / 4, i;
        for (i = 1; i <= 4; i++) {
            k++;
            if (n <= c + i * q) {
                *cap = c + i * q;
                return k;
            }
        }
        c *= 2;
    }
}

static w_meta *w_meta_of(unsigned char *hdr)
{
    return (w_meta *)(void *)(hdr - 16);
}

static int w_is_pow2(w_u64 a)
{
    return !W_ISZ(a) && W_ISZ(W_AND(a, W_SUBW_U(a, W_KU(1))));
}

static int w_heap_alloc(w_u32 owner, w_i64 size, w_i64 align, w_block *b, w_u32 site)
{
    size_t sz, al, start, cap;
    w_u32 cls;
    unsigned char *raw, *hdr, *pay;
    w_meta *m;
    if (W_ISNEG(size) || W_HI32(size) != 0 || W_ISNEG(align) || W_HI32(align) != 0)
        return 0;
    sz = W_SIZE(size);
    al = W_SIZE(align);
    if (!w_is_pow2(W_S2U(align)) || al > 4096) {
        char t[100];
        sprintf(t, "allocator: align %lu is not a power of two <= 4096", (unsigned long)al);
        w_trap_k(site, "requires", t);
    }
    start = al > 16 ? al : 16;
    if (sz > 0xFFFFFFFFUL - 17 - start)
        return 0;
    if (al > 16) {
        raw = (unsigned char *)malloc(sz + 2 * al + 32);
        if (!raw)
            return 0;
        hdr = raw + 16;
        while (W_LO32(w_ptrbits(hdr)) & (al - 1))
            hdr++;
        cls = W_CLS_BIG | (w_u32)start;
        w_wr32(hdr, 1);
    } else {
        cls = w_cls_of(sz, &cap);
        if (cls < W_NCLS && w_freel[cls]) {
            hdr = w_freel[cls];
            memcpy(&w_freel[cls], hdr + 16, sizeof(unsigned char *));
        } else {
            raw = (unsigned char *)malloc(32 + cap);
            if (!raw)
                return 0;
            hdr = raw + 16;
            if (W_LO32(w_ptrbits(hdr + 16)) & (al - 1)) {
                /* malloc gave less than 16-byte alignment: over-align */
                free(raw);
                raw = (unsigned char *)malloc(cap + 64);
                if (!raw)
                    return 0;
                hdr = raw + 16;
                while (W_LO32(w_ptrbits(hdr)) & 15)
                    hdr++;
            }
            w_wr32(hdr, 1);
        }
    }
    pay = hdr + start;
    w_wr32(hdr + 4, W_HMAGIC);
    w_wr64(hdr + 8, W_OFSIZE(start - 16 + sz));
    m = w_meta_of(hdr);
    m->cls = cls;
    m->owner = owner;
    m->site = site;
    m->seq = ++w_seq;
#if W_TEST
    if (owner) {
        if (w_nlives == w_caplives) {
            w_caplives = w_caplives ? w_caplives * 2 : 256;
            w_lives = (w_live *)w_xrealloc(w_lives, w_caplives * sizeof(w_live));
        }
        w_lives[w_nlives].hdr = hdr;
        w_lives[w_nlives].seq = m->seq;
        w_nlives++;
    }
#endif
    b->addr = pay;
    b->header = hdr;
    b->size = size;
    return 1;
}

static void w_heap_free(w_block blk, w_u32 site)
{
    unsigned char *hdr = (unsigned char *)blk.header, *addr = (unsigned char *)blk.addr;
    w_u32 flags = hdr ? w_rd32(hdr + 4) : 0, gen;
    w_meta *m;
    if (!hdr || (flags & 0xFFFF0000UL) != W_HMAGIC || (flags & (W_HF_FRAME | W_HF_STATIC))) {
        if (hdr && (flags & W_HF_FRAME))
            w_trap_k(site, "bad free", "free of a reference to a local (frame header)");
        if (hdr && (flags & W_HF_STATIC))
            w_trap_k(site, "bad free", "free of static data");
        w_trap_k(site, "bad free", "free of a block this allocator did not allocate");
    }
    m = w_meta_of(hdr);
    if (m->cls & W_CLS_FREE) {
        char t[100];
        sprintf(t, "double free (header generation %lu is no longer live)", (unsigned long)w_rd32(hdr));
        w_trap_k(site, "bad free", t);
    }
    if (addr != hdr + W_START(m->cls))
        w_trap_k(site, "bad free", "free of a reference that is not the start of its allocation");
    gen = w_rd32(hdr);
    gen = gen == W_GEN_RETIRED - 1 ? W_GEN_RETIRED : gen + 1;
    w_wr32(hdr, gen);
    m->cls |= W_CLS_FREE;
    if (gen != W_GEN_RETIRED && !(m->cls & W_CLS_BIG) && (m->cls & ~W_CLS_FREE) < W_NCLS) {
        memcpy(hdr + 16, &w_freel[m->cls & ~W_CLS_FREE], sizeof(unsigned char *));
        w_freel[m->cls & ~W_CLS_FREE] = hdr;
    }
}

/* ---- the System (spec 18.2, 18.3), as stage0/src/host.c ---- */
enum { W_HO_STDOUT = 1, W_HO_STDERR, W_HO_STDIN, W_HO_ALLOC, W_HO_FS, W_HO_CLOCK, W_HO_PROC };
enum { W_E_OOM, W_E_NOTFOUND, W_E_PERM, W_E_ISDIR, W_E_NOTDIR, W_E_INVAL, W_E_IO, W_E_UNSUP };

static w_u32 w_err(int e)
{
    return e < 0 ? 0 : w_err_core[e];
}

/* core.fs.errors: the core error of a failed OS call with errno e */
static w_u32 w_errno_err(int e)
{
#ifdef ENOENT
    if (e == ENOENT)
        return w_err(W_E_NOTFOUND);
#endif
#ifdef EACCES
    if (e == EACCES)
        return w_err(W_E_PERM);
#endif
#ifdef EPERM
    if (e == EPERM)
        return w_err(W_E_PERM);
#endif
#ifdef EISDIR
    if (e == EISDIR)
        return w_err(W_E_ISDIR);
#endif
#ifdef ENOTDIR
    if (e == ENOTDIR)
        return w_err(W_E_NOTDIR);
#endif
#ifdef EINVAL
    if (e == EINVAL)
        return w_err(W_E_INVAL);
#endif
#ifdef ENOMEM
    if (e == ENOMEM)
        return w_err(W_E_OOM);
#endif
    return w_err(W_E_IO);
}

static w_u32 w_host_kind(w_any d, w_u32 *val, w_u32 site)
{
    W_CHKGEN(d, site);
    if (d.tid != W_TID_HOST)
        w_trap_k(site, "any type", "capability data is not a host object");
    *val = w_rd32(d.addr + 4);
    return w_rd32(d.addr);
}

static unsigned char *w_slice_mem(w_slice s, size_t *n, w_u32 site)
{
    if (W_HI32(s.len))
        w_trap_k(site, "invalid access", "slice longer than 4 GiB");
    *n = W_SIZE(s.len);
    if (!*n)
        return 0;
    W_CHKGEN(s, site);
    return s.addr;
}

/* NUL-terminated copy of a string argument (0 if it contains NUL) */
static char *w_cstr(w_slice s, w_u32 site)
{
    size_t n, i;
    unsigned char *m = w_slice_mem(s, &n, site);
    char *r = (char *)w_xmalloc(n + 1);
    for (i = 0; i < n; i++)
        if (!m[i]) {
            free(r);
            return 0;
        }
    if (n)
        memcpy(r, m, n);
    r[n] = 0;
    return r;
}

static w_u32 w_rt_write(w_any data, w_slice bytes)
{
    w_u32 site = w_cs, v, k = w_host_kind(data, &v, site);
    size_t n;
    unsigned char *m = w_slice_mem(bytes, &n, site);
    if (k != W_HO_STDOUT && k != W_HO_STDERR)
        w_trap_k(site, "any type", "writer data is not a host stream");
    return w_out_bytes(k == W_HO_STDERR, m, n) ? 0 : w_err(W_E_IO);
}

static w_i64 w_rt_read(w_any data, w_slice buf, w_u32 *err)
{
    w_u32 site = w_cs, v;
    size_t n, got = 0;
    unsigned char *m;
    (void)w_host_kind(data, &v, site);
    m = w_slice_mem(buf, &n, site);
    if (n && !w_capture)
        got = fread(m, 1, n, stdin);
    *err = got == 0 && n && !w_capture && ferror(stdin) ? w_err(W_E_IO) : 0;
    return W_U2S(W_OFSIZE(got));
}

static w_block w_rt_alloc(w_any data, w_i64 size, w_i64 align, w_u32 *err)
{
    w_u32 site = w_cs, owner, k = w_host_kind(data, &owner, site);
    w_block b;
    if (k != W_HO_ALLOC)
        w_trap_k(site, "any type", "allocator data is not a host allocator");
    if (W_ISNEG(size))
        w_trap_k(site, "requires", "allocator: negative size");
#if W_TEST
    if (w_heap_alloc(owner, size, align, &b, owner ? (w_us ? w_us : site) : site)) {
#else
    if (w_heap_alloc(owner, size, align, &b, site)) {
#endif
        *err = 0;
    } else {
        memset(&b, 0, sizeof b);
        *err = w_err(W_E_OOM);
    }
    return b;
}

static void w_rt_free(w_any data, w_block b)
{
    w_u32 site = w_cs, owner, k = w_host_kind(data, &owner, site);
    if (k != W_HO_ALLOC)
        w_trap_k(site, "any type", "allocator data is not a host allocator");
    w_heap_free(b, site);
}

/* ---- the POSIX hook: directories, clocks, the stack limit ---- */
static int w_cmp_str(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

static void w_add_name(char ***names, w_u32 *n, w_u32 *cap, const char *s)
{
    size_t l = strlen(s);
    if (*n == *cap) {
        *cap = *cap ? *cap * 2 : 16;
        *names = (char **)w_xrealloc(*names, *cap * sizeof(char *));
    }
    (*names)[*n] = (char *)w_xmalloc(l + 1);
    memcpy((*names)[*n], s, l + 1);
    (*n)++;
}

static void w_free_list(char **names, w_u32 n)
{
    w_u32 i;
    for (i = 0; i < n; i++)
        free(names[i]);
    free(names);
}

#ifndef W_NO_POSIX
static int w_os_is_dir(const char *path)
{
    struct stat st;
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

/* core.fs.executable: executable by everyone who may read it */
static void w_os_make_executable(const char *path)
{
    struct stat st;
    if (stat(path, &st) == 0)
        chmod(path, st.st_mode | (st.st_mode & 0444) >> 2);
}

static int w_os_list_dir(const char *dir, char ***names, w_u32 *n)
{
    DIR *d = opendir(dir);
    struct dirent *e;
    w_u32 cap = 0;
    *names = 0;
    *n = 0;
    if (!d)
        return 0;
    while ((e = readdir(d)) != 0)
        if (strcmp(e->d_name, ".") != 0 && strcmp(e->d_name, "..") != 0)
            w_add_name(names, n, &cap, e->d_name);
    closedir(d);
    if (*n)
        qsort(*names, *n, sizeof(char *), w_cmp_str);
    return 1;
}

static w_i64 w_ns_of(struct timespec *ts)
{
    return W_ADDW_S(W_MULW_S(W_SEXT((long)ts->tv_sec), W_KS(1000000000L)), W_SEXT((long)ts->tv_nsec));
}

static w_i64 w_os_mono_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return w_ns_of(&ts);
}

static w_i64 w_os_wall_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return w_ns_of(&ts);
}

/* bytes of C stack the program may use (raises the soft limit if allowed) */
static size_t w_os_stack_budget(void)
{
    struct rlimit rl;
    size_t want = (size_t)64 << 20, have;
    if (getrlimit(RLIMIT_STACK, &rl) != 0)
        return (size_t)4 << 20;
    if (rl.rlim_cur != RLIM_INFINITY && rl.rlim_cur < (rlim_t)want + ((rlim_t)1 << 20)) {
        rlim_t nw = (rlim_t)want + ((rlim_t)1 << 20);
        if (rl.rlim_max == RLIM_INFINITY || rl.rlim_max >= nw) {
            rl.rlim_cur = nw;
            setrlimit(RLIMIT_STACK, &rl);
            getrlimit(RLIMIT_STACK, &rl);
        }
    }
    have = rl.rlim_cur == RLIM_INFINITY ? want + ((size_t)1 << 20) : (size_t)rl.rlim_cur;
    if (have > want + ((size_t)1 << 20))
        have = want + ((size_t)1 << 20);
    return have > ((size_t)1 << 20) ? have - ((size_t)1 << 20) : have / 2;
}
#else
static int w_run_ls(const char *opts, const char *dir, char ***names, w_u32 *n)
{
    char tmp[L_tmpnam + 1], *cmd, line[4096];
    FILE *f;
    w_u32 cap = 0;
    int rc;
    *names = 0;
    *n = 0;
    if (!tmpnam(tmp))
        return 0;
    cmd = (char *)w_xmalloc(strlen(dir) + strlen(tmp) + 64);
    sprintf(cmd, "ls %s '%s' > '%s' 2>/dev/null", opts, dir, tmp);
    rc = system(cmd);
    free(cmd);
    f = fopen(tmp, "r");
    if (!f)
        return 0;
    while (fgets(line, sizeof line, f)) {
        size_t l = strlen(line);
        while (l && (line[l - 1] == '\n' || line[l - 1] == '\r'))
            line[--l] = 0;
        w_add_name(names, n, &cap, line);
    }
    fclose(f);
    remove(tmp);
    return rc == 0;
}

static void w_os_make_executable(const char *path)
{
    (void)path;
}

static int w_os_is_dir(const char *path)
{
    char **names, *p;
    w_u32 n;
    int ok = w_run_ls("-1d", path, &names, &n) && n == 1;
    if (ok) {
        w_free_list(names, n);
        p = (char *)w_xmalloc(strlen(path) + 3);
        sprintf(p, "%s/.", path);
        ok = w_run_ls("-1d", p, &names, &n) && n == 1;
        free(p);
    }
    if (names)
        w_free_list(names, n);
    return ok;
}

static int w_os_list_dir(const char *dir, char ***names, w_u32 *n)
{
    *names = 0;
    *n = 0;
    if (!w_os_is_dir(dir))
        return 0;
    if (!w_run_ls("-1", dir, names, n))
        return 0;
    if (*n)
        qsort(*names, *n, sizeof(char *), w_cmp_str);
    return 1;
}

static w_i64 w_os_mono_ns(void)
{
    double s = (double)clock() / CLOCKS_PER_SEC * 1e9;
    return W_U2S(W_OR(W_SHL_U(W_ZEXT((w_u32)(s / 4294967296.0)), 32), W_ZEXT((w_u32)fmod(s, 4294967296.0))));
}

static w_i64 w_os_wall_ns(void)
{
    double s = (double)time(0) * 1e9;
    return W_U2S(W_OR(W_SHL_U(W_ZEXT((w_u32)(s / 4294967296.0)), 32), W_ZEXT((w_u32)fmod(s, 4294967296.0))));
}

static size_t w_os_stack_budget(void)
{
    return (size_t)768 << 10;
}
#endif

#if W_INSTR
static double w_mono_us(void)
{
    w_i64 ns = w_os_mono_ns();
    return ((double)W_HI32(ns) * 4294967296.0 + (double)W_LO32(ns)) / 1000.0;
}
#endif

/* ---- Fs ---- */
static FILE *w_file_of(w_file f, w_u32 *slot)
{
    w_u32 i = W_LO32(f.handle);
    if (W_HI32(f.handle) || i == 0 || i >= 64 || !w_files_open[i])
        return 0;
    *slot = i;
    return (FILE *)w_files_open[i];
}

static w_file w_rt_open(w_any data, w_slice path, w_u32 mode, w_u32 *err)
{
    w_u32 site = w_cs, i;
    char *p = w_cstr(path, site);
    FILE *f;
    w_file r;
    (void)data;
    r.handle = W_KU(0);
    if (!p) {
        *err = w_err(W_E_INVAL);
        return r;
    }
    if (w_os_is_dir(p)) {
        free(p);
        *err = w_err(W_E_ISDIR);
        return r;
    }
    for (i = 1; i < 64 && w_files_open[i]; i++)
        ;
    if (i == 64) {
        free(p);
        *err = w_err(W_E_IO);
        return r;
    }
    errno = 0;
    f = fopen(p, mode == 0 ? "rb" : mode == 2 ? "ab" : "wb");
    if (!f) {
        *err = w_errno_err(errno);
        free(p);
        return r;
    }
    if (mode == 3)
        w_os_make_executable(p);
    free(p);
    w_files_open[i] = f;
    r.handle = W_ZEXT(i);
    *err = 0;
    return r;
}

static w_u32 w_rt_close(w_any data, w_file file)
{
    w_u32 s;
    FILE *f = w_file_of(file, &s);
    (void)data;
    if (!f)
        return w_err(W_E_INVAL);
    w_files_open[s] = 0;
    return fclose(f) ? w_err(W_E_IO) : 0;
}

static w_i64 w_rt_fread(w_any data, w_file file, w_slice buf, w_u32 *err)
{
    w_u32 s, site = w_cs;
    size_t n, got = 0;
    FILE *f = w_file_of(file, &s);
    unsigned char *m;
    (void)data;
    if (!f) {
        *err = w_err(W_E_INVAL);
        return W_KS(0);
    }
    m = w_slice_mem(buf, &n, site);
    if (n)
        got = fread(m, 1, n, f);
    *err = got == 0 && n && ferror(f) ? w_err(W_E_IO) : 0;
    return W_U2S(W_OFSIZE(got));
}

static w_u32 w_rt_fwrite(w_any data, w_file file, w_slice bytes)
{
    w_u32 s, site = w_cs;
    size_t n;
    FILE *f = w_file_of(file, &s);
    unsigned char *m;
    (void)data;
    if (!f)
        return w_err(W_E_INVAL);
    m = w_slice_mem(bytes, &n, site);
    return n && fwrite(m, 1, n, f) != n ? w_err(W_E_IO) : 0;
}

static w_i64 w_rt_fsize(w_any data, w_file file, w_u32 *err)
{
    w_u32 s;
    FILE *f = w_file_of(file, &s);
    long pos, end;
    (void)data;
    if (!f) {
        *err = w_err(W_E_INVAL);
        return W_KS(0);
    }
    pos = ftell(f);
    if (pos < 0 || fseek(f, 0, SEEK_END) != 0 || (end = ftell(f)) < 0 || fseek(f, pos, SEEK_SET) != 0) {
        *err = w_err(W_E_IO);
        return W_KS(0);
    }
    *err = 0;
    return W_U2S(W_OFSIZE((size_t)end));
}

static w_u32 w_rt_remove(w_any data, w_slice path)
{
    char *p = w_cstr(path, w_cs);
    w_u32 r;
    (void)data;
    if (!p)
        return w_err(W_E_INVAL);
    errno = 0;
    r = remove(p) ? w_errno_err(errno) : 0;
    free(p);
    return r;
}

typedef w_block (*w_alloc_fn)(w_any, w_i64, w_i64, w_u32 *);
typedef void (*w_free_fn)(w_any, w_block);

/* calls the W allocator *Allocator a */
static int w_call_alloc(w_ref a, size_t size, size_t align, w_block *b, w_u32 site)
{
    w_any data;
    w_fnptr fn;
    w_u32 err;
    W_CHKGEN(a, site);
    memcpy(&data, a.addr, 24);
    memcpy(&fn, a.addr + 24, 8);
    if (fn == w_poison)
        w_trap_k(site, "poison", "call of a poison function");
    w_cs = site;
    *b = ((w_alloc_fn)fn)(data, W_U2S(W_OFSIZE(size)), W_U2S(W_OFSIZE(align)), &err);
    return err == 0;
}

static void w_call_free(w_ref a, w_block b, w_u32 site)
{
    w_any data;
    w_fnptr fn;
    W_CHKGEN(a, site);
    memcpy(&data, a.addr, 24);
    memcpy(&fn, a.addr + 32, 8);
    if (fn == w_poison)
        w_trap_k(site, "poison", "call of a poison function");
    w_cs = site;
    ((w_free_fn)fn)(data, b);
}

static w_slice w_block_ref(w_block b)
{
    w_slice r;
    r.addr = (unsigned char *)b.addr;
    r.gen = w_rd32((unsigned char *)b.header);
    r.hoff = (w_u32)((unsigned char *)b.addr - (unsigned char *)b.header);
    r.len = W_KU(0);
    return r;
}

static w_slice w_rt_list_dir(w_any data, w_ref a, w_slice path, w_u32 *err)
{
    w_u32 site = w_cs, n, i;
    char *p = w_cstr(path, site), **names;
    w_block arr, *blocks;
    w_slice r;
    (void)data;
    memset(&r, 0, sizeof r);
    if (!p) {
        *err = w_err(W_E_INVAL);
        return r;
    }
    if (!w_os_is_dir(p)) {
        FILE *f;
        errno = 0;
        f = fopen(p, "rb");
        *err = f ? w_err(W_E_NOTDIR) : w_errno_err(errno);
        if (f)
            fclose(f);
        free(p);
        return r;
    }
    if (!w_os_list_dir(p, &names, &n)) {
        *err = w_err(W_E_IO);
        free(p);
        return r;
    }
    free(p);
    if (n == 0) {
        w_free_list(names, n);
        *err = 0;
        return r;
    }
    blocks = (w_block *)w_xmalloc((n + 1) * sizeof(w_block));
    if (!w_call_alloc(a, (size_t)n * 24, 8, &arr, site)) {
        w_free_list(names, n);
        free(blocks);
        *err = w_err(W_E_OOM);
        return r;
    }
    for (i = 0; i < n; i++) {
        size_t len = strlen(names[i]);
        w_slice s;
        if (len == 0) {
            memset(&blocks[i], 0, sizeof(w_block));
            memset(&s, 0, sizeof s);
        } else {
            if (!w_call_alloc(a, len, 1, &blocks[i], site)) {
                w_u32 j;
                for (j = 0; j < i; j++)
                    if (!W_ISNEG(blocks[j].size) && W_LO32(blocks[j].size))
                        w_call_free(a, blocks[j], site);
                w_call_free(a, arr, site);
                w_free_list(names, n);
                free(blocks);
                *err = w_err(W_E_OOM);
                return r;
            }
            memcpy(blocks[i].addr, names[i], len);
            s = w_block_ref(blocks[i]);
            s.len = W_OFSIZE(len);
        }
        memcpy((unsigned char *)arr.addr + 24 * (size_t)i, &s, 24);
    }
    r = w_block_ref(arr);
    r.len = W_ZEXT(n);
    w_free_list(names, n);
    free(blocks);
    *err = 0;
    return r;
}

/* ---- Fs error details (spec 10.5, core.fs.detail) ----
 * ds is the caller's std/core.FsDetail slot {op u32 @0, path string @8,
 * os int @32} or 0; os is errno. */
static void w_fs_detail(unsigned char *ds, w_u32 err, w_u32 op, const w_slice *path)
{
    w_i64 os = W_KS(errno);
    if (!ds || err == 0)
        return;
    memset(ds, 0, 40);
    memcpy(ds, &op, 4);
    if (path)
        memcpy(ds + 8, path, 24);
    memcpy(ds + 32, &os, 8);
}

static w_file w_rtd_open(w_any data, w_slice path, w_u32 mode, w_u32 *err, unsigned char *ds)
{
    w_file r;
    errno = 0;
    r = w_rt_open(data, path, mode, err);
    w_fs_detail(ds, *err, 0, &path);
    return r;
}

static w_u32 w_rtd_close(w_any data, w_file file, unsigned char *ds)
{
    w_u32 e;
    errno = 0;
    e = w_rt_close(data, file);
    w_fs_detail(ds, e, 1, 0);
    return e;
}

static w_i64 w_rtd_fread(w_any data, w_file file, w_slice buf, w_u32 *err, unsigned char *ds)
{
    w_i64 n;
    errno = 0;
    n = w_rt_fread(data, file, buf, err);
    w_fs_detail(ds, *err, 2, 0);
    return n;
}

static w_u32 w_rtd_fwrite(w_any data, w_file file, w_slice bytes, unsigned char *ds)
{
    w_u32 e;
    errno = 0;
    e = w_rt_fwrite(data, file, bytes);
    w_fs_detail(ds, e, 3, 0);
    return e;
}

static w_i64 w_rtd_fsize(w_any data, w_file file, w_u32 *err, unsigned char *ds)
{
    w_i64 n;
    errno = 0;
    n = w_rt_fsize(data, file, err);
    w_fs_detail(ds, *err, 4, 0);
    return n;
}

static w_u32 w_rtd_remove(w_any data, w_slice path, unsigned char *ds)
{
    w_u32 e;
    errno = 0;
    e = w_rt_remove(data, path);
    w_fs_detail(ds, e, 5, &path);
    return e;
}

static w_slice w_rtd_list_dir(w_any data, w_ref a, w_slice path, w_u32 *err, unsigned char *ds)
{
    w_slice r;
    errno = 0;
    r = w_rt_list_dir(data, a, path, err);
    w_fs_detail(ds, *err, 6, &path);
    return r;
}

/* ---- Clock, Process ---- */
static w_i64 w_rt_mono(w_any data)
{
    (void)data;
    return w_os_mono_ns();
}

static w_i64 w_rt_wall(w_any data)
{
    (void)data;
    return w_os_wall_ns();
}

static w_slice w_rt_env(w_any data, w_slice name)
{
    char *nm = w_cstr(name, w_cs);
    const char *v = nm ? getenv(nm) : 0;
    w_slice r;
    (void)data;
    free(nm);
    if (!v) {
        memset(&r, 0, sizeof r);
        r.len = W_CU(0xFFFFFFFFUL, 0xFFFFFFFFUL);
        return r;
    }
    {
        size_t n = strlen(v);
        w_u32 hoff;
        unsigned char *m = w_host_alloc(n ? n : 1, &hoff);
        w_ref ref = w_host_ref(m, hoff);
        memcpy(m, v, n);
        r.addr = ref.addr;
        r.gen = 0;
        r.hoff = ref.hoff;
        r.len = W_OFSIZE(n);
    }
    return r;
}

static void w_put_fn(unsigned char *at, w_fnptr f)
{
    memcpy(at, &f, sizeof f);
}

/* capability struct of size bytes with data {kind, val}; its reference
 * is stored at field of sys */
static unsigned char *w_cap_new(unsigned char *sys, size_t field, size_t size, w_u32 kind, w_u32 val)
{
    w_u32 ch, dh;
    unsigned char *c = w_host_alloc(size, &ch), *d = w_host_alloc(8, &dh);
    w_ref r = w_host_ref(c, ch), dr = w_host_ref(d, dh);
    w_any any;
    w_wr32(d, kind);
    w_wr32(d + 4, val);
    any.addr = dr.addr;
    any.gen = 0;
    any.hoff = dr.hoff;
    any.tid = W_TID_HOST;
    any.pad = 0;
    memcpy(c, &any, 24);
    memcpy(sys + field, &r, 16);
    return c;
}

static w_ref w_make_system(int argc, char **argv, int test, w_u32 owner)
{
    w_u32 sh;
    unsigned char *sys = w_host_alloc(152, &sh), *c;     /* random (offset 136) stays 0: stage0 is frozen */
    int i;
    if (!test && argc > 0) {
        w_u32 ah;
        unsigned char *arr = w_host_alloc((size_t)argc * 24, &ah);
        w_slice s;
        for (i = 0; i < argc; i++) {
            size_t n = strlen(argv[i]);
            w_u32 h;
            unsigned char *m = w_host_alloc(n ? n : 1, &h);
            memcpy(m, argv[i], n);
            s.addr = m;
            s.gen = 0;
            s.hoff = h;
            s.len = W_OFSIZE(n);
            memcpy(arr + 24 * (size_t)i, &s, 24);
        }
        s.addr = arr;
        s.gen = 0;
        s.hoff = ah;
        s.len = W_OFSIZE((size_t)argc);
        memcpy(sys, &s, 24);
    }
    c = w_cap_new(sys, 24, 48, W_HO_ALLOC, test ? owner : 0);     /* resize stays none */
    w_put_fn(c + 24, (w_fnptr)w_rt_alloc);
    w_put_fn(c + 32, (w_fnptr)w_rt_free);
    c = w_cap_new(sys, 40, 32, W_HO_STDIN, 0);
    w_put_fn(c + 24, (w_fnptr)w_rt_read);
    c = w_cap_new(sys, 56, 40, W_HO_STDOUT, 0);
    w_put_fn(c + 24, (w_fnptr)w_rt_write);
    w_put_fn(c + 32, (w_fnptr)w_rt_write);
    c = w_cap_new(sys, 72, 40, W_HO_STDERR, 0);
    w_put_fn(c + 24, (w_fnptr)w_rt_write);
    w_put_fn(c + 32, (w_fnptr)w_rt_write);
    c = w_cap_new(sys, 88, 104, W_HO_FS, 0);     /* stat, mkdir, rename stay none */
    w_put_fn(c + 24, (w_fnptr)w_rtd_open);
    w_put_fn(c + 32, (w_fnptr)w_rtd_close);
    w_put_fn(c + 40, (w_fnptr)w_rtd_fread);
    w_put_fn(c + 48, (w_fnptr)w_rtd_fwrite);
    w_put_fn(c + 56, (w_fnptr)w_rtd_fsize);
    w_put_fn(c + 64, (w_fnptr)w_rtd_remove);
    w_put_fn(c + 72, (w_fnptr)w_rtd_list_dir);
    c = w_cap_new(sys, 104, 48, W_HO_CLOCK, 0);     /* sleep stays none */
    w_put_fn(c + 24, (w_fnptr)w_rt_mono);
    w_put_fn(c + 32, (w_fnptr)w_rt_wall);
    c = w_cap_new(sys, 120, 48, W_HO_PROC, 0);     /* spawn, wait stay none */
    w_put_fn(c + 24, (w_fnptr)w_rt_env);
    return w_host_ref(sys, sh);
}

/* ---- intrinsics (docs/ir.md 4.7) ---- */
static w_slice w_static_str(w_u32 off, w_u32 len)
{
    w_slice r;
    r.addr = W_SD + W_ST_DATA + off;
    r.gen = 0;
    r.hoff = W_ST_DATA - W_ST_HDR + off;
    r.len = W_ZEXT(len);
    return r;
}

static w_slice w_type_name(w_u32 tid)
{
    if (tid < W_NTID && w_tnames[tid][1])
        return w_static_str(w_tnames[tid][0], w_tnames[tid][1]);
    if (tid == W_TID_HOST)
        return w_static_str(W_HOST_STR, 4);
    return w_static_str(0, 0);
}

static w_slice w_error_name(w_u32 e, int msg)
{
    if (e >= W_NERR)
        e = 0;
    return msg ? w_static_str(w_errs[e][2], w_errs[e][3]) : w_static_str(w_errs[e][0], w_errs[e][1]);
}

static w_u32 w_utf8_at(const unsigned char *p, size_t n, w_i64 *size)
{
    w_u32 c = p[0], r, k, need;
    *size = W_KS(0);
    if (c < 0x80) {
        *size = W_KS(1);
        return c;
    }
    if (c >= 0xF0 && c < 0xF5) {
        need = 3;
        r = c & 0x07;
    } else if (c >= 0xE0) {
        need = 2;
        r = c & 0x0F;
    } else if (c >= 0xC2) {
        need = 1;
        r = c & 0x1F;
    } else {
        return 0;
    }
    if (need >= n || c >= 0xF5)
        return 0;
    for (k = 1; k <= need; k++) {
        if ((p[k] & 0xC0) != 0x80)
            return 0;
        r = (r << 6) | (p[k] & 0x3F);
    }
    *size = W_KS((long)need + 1);
    return r;
}

static void w_utf8_decode(w_slice s, w_i64 i, w_u32 site, w_u32 *r, w_i64 *size)
{
    size_t len = W_SIZE(s.len), at = W_SIZE(i);
    W_CHKGEN(s, site);
    *r = w_utf8_at(s.addr + at, len - at, size);
    if (W_ISZ(*size))
        w_trap_k(site, "invalid access", "string is not valid UTF-8 (unsafe code broke an invariant)");
}

static w_i64 w_fmt_f64(w_slice buf, double x, w_u32 site)
{
    char t[40];
    size_t n = w_flt_format(t, x, 64), cap = W_HI32(buf.len) ? (size_t)0xFFFFFFFFUL : (size_t)W_LO32(buf.len);
    if (n > cap)
        n = cap;
    if (n) {
        W_CHKGEN(buf, site);
        memcpy(buf.addr, t, n);
    }
    return W_KS((long)n);
}

static void w_raw_copy(w_rawptr d, w_rawptr s, w_i64 n, w_u32 site)
{
    if (W_ISNEG(n) || W_HI32(n))
        w_trap_k(site, "invalid access", "raw.copy of a negative or huge size");
    if (!W_ISZ(n))
        memmove(d, s, W_SIZE(n));
}

static void w_raw_fill(w_rawptr d, w_u8 c, w_i64 n, w_u32 site)
{
    if (W_ISNEG(n) || W_HI32(n))
        w_trap_k(site, "invalid access", "raw.fill of a negative or huge size");
    if (!W_ISZ(n))
        memset(d, c, W_SIZE(n));
}

static w_bool w_bump_gen(w_rawptr h)
{
    unsigned char *m = (unsigned char *)h;
    w_u32 g = w_rd32(m);
    if (g != W_GEN_RETIRED)
        g++;
    w_wr32(m, g);
    return g != W_GEN_RETIRED;
}

static w_ref w_make_ref(w_block b, w_u32 site)
{
    w_ref r;
    w_u64 diff = W_SUBW_U(w_ptrbits(b.addr), w_ptrbits(b.header));
    if (W_HI32(diff))
        w_trap_k(site, "invalid access", "raw block address is more than 4 GiB after its header");
    r.addr = (unsigned char *)b.addr;
    r.gen = w_rd32((unsigned char *)b.header);
    r.hoff = W_LO32(diff);
    return r;
}

static w_rawptr w_raw_header(unsigned char *addr, w_u32 hoff)
{
    if (addr)
        return addr - hoff;
    return w_bitsptr(W_SUBW_U(W_KU(0), W_ZEXT(hoff)));
}

/* ---- startup ---- */
static void w_startup(void)
{
    union { w_u32 x; unsigned char b[4]; } u;
    char probe = 0;
    size_t here;
    u.x = 1;
    if (u.b[0] != 1)
        w_fatal("the c target needs a little-endian machine (spec mem.target.c_requirements)");
    here = (size_t)&probe;
    w_stack_lo = here - w_os_stack_budget();
    (void)probe;
    w_init_data();
}

#if W_TEST
/* ---- test builds (spec 19) ---- */
static w_u32 w_test_owner;

static int w_leaks(w_u32 owner, w_buf *out)
{
    size_t i, n = 0;
    for (i = 0; i < w_nlives; i++) {
        unsigned char *h = w_lives[i].hdr;
        w_meta *m = w_meta_of(h);
        if (m->seq == w_lives[i].seq && !(m->cls & W_CLS_FREE) && m->owner == owner)
            n++;
    }
    if (!n || !out)
        return n != 0;
    w_buf_puts(out, "leak: ");
    w_buf_dec(out, W_OFSIZE(n), 0);
    w_buf_puts(out, n == 1 ? " allocation was not freed\n" : " allocations were not freed\n");
    for (i = 0; i < w_nlives; i++) {
        unsigned char *h = w_lives[i].hdr;
        w_meta *m = w_meta_of(h);
        if (m->seq == w_lives[i].seq && !(m->cls & W_CLS_FREE) && m->owner == owner) {
            w_u64 sz = W_SUBW_U(w_rd64(h + 8), W_OFSIZE(W_START(m->cls) - 16));
            w_buf_puts(out, "  ");
            w_buf_dec(out, sz, 0);
            w_buf_puts(out, " bytes allocated at ");
            if (m->site) {
                w_put_site(out, m->site);
                w_buf_puts(out, " in ");
                w_put_fname(out, m->site);
            } else {
                w_buf_puts(out, "<unknown>");
            }
            w_buf_putc(out, '\n');
        }
    }
    return 1;
}

/* runs one test; 0 if it trapped (w_trap_end longjmps back here) */
static int w_run_test(const w_test *tc, w_u32 owner)
{
    static const w_test *cur;   /* static: not clobbered by longjmp */
    cur = tc;
    if (setjmp(w_test_jb) != 0)
        return 0;
    if (cur->sys)
        ((void (*)(w_ref))cur->fn)(w_make_system(0, 0, 1, owner));
    else
        ((void (*)(void))cur->fn)();
    return 1;
}

int main(int argc, char **argv)
{
    w_u32 t, pass = 0, fail = 0;
    w_buf out;
    (void)argc;
    (void)argv;
    w_startup();
    w_instr_begin();
    out.p = 0;
    out.n = out.cap = 0;
    for (t = 0; t < W_NTESTS; t++) {
        const w_test *tc = &w_tests[t];
        int ok, leaked = 0;
        w_u32 owner = ++w_test_owner;
        w_capture = 1;
        w_cap_out.n = 0;
        w_nlives = 0;
        out.n = 0;
        w_buf_putn(&out, (const char *)W_SD + W_ST_DATA + tc->name, tc->name_len);
        w_buf_puts(&out, " ... ");
        w_in_test = 1;
        w_cs = 0;
        w_us = 0;
        ok = w_run_test(tc, owner);
        if (!ok)
            w_frame_reset();
        w_in_test = 0;
        if (ok && w_leaks(owner, 0))
            leaked = 1;
        if (ok && !leaked) {
            w_buf_puts(&out, "ok\n");
            pass++;
        } else {
            w_buf_puts(&out, "FAIL\n");
            if (!ok)
                w_buf_putn(&out, w_report.p, w_report.n);
            else
                w_leaks(owner, &out);
            if (w_cap_out.n) {
                w_buf_puts(&out, "--- output\n");
                w_buf_putn(&out, w_cap_out.p, w_cap_out.n);
                if (w_cap_out.p[w_cap_out.n - 1] != '\n')
                    w_buf_putc(&out, '\n');
                w_buf_puts(&out, "---\n");
            }
            fail++;
        }
        w_capture = 0;
        w_close_files();
        fwrite(out.p, 1, out.n, stdout);
        fflush(stdout);
    }
    free(out.p);
    printf("%lu passed, %lu failed\n", (unsigned long)pass, (unsigned long)fail);
    fflush(stdout);
    w_instr_write();
    return fail ? 1 : 0;
}
#elif defined(W_ENTRY)
int main(int argc, char **argv)
{
    w_ref sys;
    w_i64 r;
    w_startup();
    w_instr_begin();
    sys = w_make_system(argc, argv, 0, 0);
    w_cs = 0;
    r = W_ENTRY(sys);
    if (W_ISNEG(r) || W_HI32(r) || W_LO32(r) > 255)
        w_trap1(W_EXIT_SITE, W_EXIT_MSG, W_S2U(r), 1);
    fflush(stdout);
    fflush(stderr);
    w_instr_write();
    w_close_files();
    return (int)W_LO32(r);
}
#else
/* a library build (stage0's w build --target=c --lib): no entry point;
 * the W functions are external (W_FN), and a C main calls w_lib_init,
 * then W functions (w_lib_system makes the System), then w_lib_exit. */
void w_lib_init(void);
w_ref w_lib_system(int argc, char **argv);
void w_lib_exit(void);
void w_lib_init(void)
{
    w_startup();
    w_instr_begin();
}
w_ref w_lib_system(int argc, char **argv) { return w_make_system(argc, argv, 0, 0); }
void w_lib_exit(void)
{
    fflush(stdout);
    fflush(stderr);
    w_instr_write();
    w_close_files();
}
#endif
/* ==== end of the runtime ==== */
