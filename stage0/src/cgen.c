/* cgen.c - the C backend (see cgen.h; design.md 13.1).
 *
 * Output layout (one translation unit):
 *   configuration macros (W_TEST, W_INSTR, output paths)
 *   runtime part 1 (rt/head.h): types, the 64-bit macro layer, prototypes
 *   the program's types: one C type per W type that needs one, with
 *     W_CHECK size/offset assertions (ctarget.layout)
 *   static data: the static segment (poison header, static header, string
 *     bytes) as one byte array, constant blobs, the site/message/name tables
 *   prototypes, then one static C function per reachable W function
 *   runtime part 2 (rt/body.c, with fltfmt.c): traps, frame region, heap,
 *     System, instrumentation, main
 *
 * Mapping (docs/ir.md, spec 14.2):
 *   registers -> C locals rN of the register's C type; parameters are the
 *     first registers; results: the first is the C return value, the
 *     others are written through pointer parameters w_oN
 *   integers -> w_i8 ... w_u64 (64-bit: native or emulated, macro layer),
 *     bool w_bool, rune/Error/type w_u32, enums their backing type,
 *     floats float/double, rawptr w_rawptr (void *), fn values w_fnptr
 *   *T -> w_ref, []T/string -> w_slice, any -> w_any (niche optionals of
 *     them are the same C type); structs, arrays, unions and flag
 *     optionals -> C structs whose layout is checked against W's
 *   blocks -> labels bN, terminators -> goto / switch / return
 *   memory access -> memcpy (strict-aliasing clean); every IR check is
 *     emitted before the operation it guards (ctarget.no_c_ub)
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "check.h"
#include "types.h"
#include "token.h"
#include "ir.h"
#include "fltfmt.h"
#include "value.h"
#include "cgen.h"

#define SLOTS(n) ((n) + 64)

static const CgenOptions *opt;

/* ---- small helpers ---- */

static void pf(Buf *b, const char *fmt, ...);
#include <stdarg.h>
static void pf(Buf *b, const char *fmt, ...)
{
    static char t[16384];
    va_list ap;
    va_start(ap, fmt);
    vsprintf(t, fmt, ap);
    va_end(ap);
    buf_puts(b, t);
}

static char *xstrdup(const char *s)
{
    size_t n = strlen(s);
    char *r = (char *)xmalloc(n + 1);
    memcpy(r, s, n + 1);
    return r;
}

/* C string literal of n bytes (escaped) */
static void c_str(Buf *b, const char *s, U32 n)
{
    U32 i;
    buf_putc(b, '"');
    for (i = 0; i < n; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c == '"' || c == '\\') {
            buf_putc(b, '\\');
            buf_putc(b, c);
        } else if (c == '\n') {
            buf_puts(b, "\\n");
        } else if (c < 0x20 || c >= 0x7F || c == '?') {
            /* octal: always 3 digits (no merging with a following digit);
             * '?' avoids trigraphs */
            pf(b, "\\%03o", (unsigned)c);
        } else {
            buf_putc(b, c);
        }
        if (i % 200 == 199 && i + 1 < n)
            buf_puts(b, "\"\n    \"");    /* C89: string literals of <= 509 chars */
    }
    buf_putc(b, '"');
}

static U32 u64lo(U64 v)
{
    return (U32)(v.lo & 0xFFFFFFFFUL);
}

static U32 u64hi(U64 v)
{
    return (U32)(v.hi & 0xFFFFFFFFUL);
}


/* s as the text of a C comment (at most 200 bytes, no comment end) */
static const char *cmt(const char *s)
{
    static char b[4][210];
    static int k;
    U32 i, n = 0;
    k = (k + 1) & 3;
    for (i = 0; s[i] && n < 200; i++) {
        b[k][n++] = s[i];
        if (s[i] == '*' && s[i + 1] == '/')
            b[k][n++] = ' ';
    }
    b[k][n] = 0;
    return b[k];
}

/* ---- string sets (unique C names) ---- */

typedef struct NameSet {
    char **s;
    U32 mask, n;
} NameSet;

static U32 str_hash(const char *s)
{
    U32 h = 2166136261UL;
    while (*s)
        h = ((h ^ (unsigned char)*s++) * 16777619UL) & 0xFFFFFFFFUL;
    return h;
}

static int nameset_add(NameSet *ns, const char *s)
{
    U32 i;
    if ((ns->n + 1) * 2 > ns->mask) {
        U32 om = ns->mask, k, nm = om ? om * 2 + 1 : 255;
        char **old = ns->s;
        ns->s = (char **)xmalloc((nm + 1) * sizeof(char *));
        memset(ns->s, 0, (nm + 1) * sizeof(char *));
        ns->mask = nm;
        for (k = 0; old && k <= om; k++)
            if (old[k]) {
                i = str_hash(old[k]) & nm;
                while (ns->s[i])
                    i = (i + 1) & nm;
                ns->s[i] = old[k];
            }
        free(old);
    }
    for (i = str_hash(s) & ns->mask; ns->s[i]; i = (i + 1) & ns->mask)
        if (strcmp(ns->s[i], s) == 0)
            return 0;
    ns->s[i] = xstrdup(s);
    ns->n++;
    return 1;
}

static void nameset_free(NameSet *ns)
{
    U32 i;
    for (i = 0; ns->s && i <= ns->mask; i++)
        free(ns->s[i]);
    free(ns->s);
    memset(ns, 0, sizeof *ns);
}

/* identifier-safe version of s (at most max chars) appended to b */
static void sanitize(Buf *b, const char *s, U32 n, U32 max)
{
    U32 i, out = 0;
    int us = 1;
    for (i = 0; i < n && out < max; i++) {
        char c = s[i];
        if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) {
            buf_putc(b, c);
            us = 0;
            out++;
        } else if (!us) {
            buf_putc(b, '_');
            us = 1;
            out++;
        }
    }
    while (b->n && b->p[b->n - 1] == '_')
        b->n--;
    b->p[b->n] = 0;
}

static const char *const c_reserved[] = {
    "auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else", "enum",
    "extern", "float", "for", "goto", "if", "int", "long", "register", "return", "short", "signed",
    "sizeof", "static", "struct", "switch", "typedef", "union", "unsigned", "void", "volatile", "while",
    "inline", "restrict", "asm", "bool", "true", "false", "stdin", "stdout", "stderr", "errno",
    "assert", "offsetof", "setjmp", "va_arg", "va_start", "va_end", "unix", "linux", "main", 0
};

/* C member name for a W field / variant name */
static void member_name(Buf *b, U32 name, U32 index)
{
    Str s = intern_str(&prog.ctx.names, name);
    U32 i, start = b->n;
    int ok = s.len > 0 && s.len < 64 && ((s.p[0] >= 'a' && s.p[0] <= 'z') || (s.p[0] >= 'A' && s.p[0] <= 'Z'));
    for (i = 0; ok && i < s.len; i++) {
        char c = s.p[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'))
            ok = 0;
    }
    if (!ok) {
        pf(b, "f%lu", (unsigned long)index);
        return;
    }
    buf_putn(b, s.p, s.len);
    b->p[b->n] = 0;
    for (i = 0; c_reserved[i]; i++)
        if (strcmp(b->p + start, c_reserved[i]) == 0) {
            buf_putc(b, '_');
            return;
        }
    /* all-capital names may be C library macros */
    for (i = 0; i < s.len; i++)
        if (s.p[i] >= 'a' && s.p[i] <= 'z')
            return;
    buf_putc(b, '_');
}

/* ---- global state ---- */

typedef struct DSite {
    U32 file, off;      /* file index in prog.files; 0 for no position */
    U32 irf;            /* function display name */
    U32 cond, cond_len;
    U8 kind;            /* 1: condition shown, 2: requires (called from) */
} DSite;

static struct {
    Buf types, fwd, data, protos, code, tables, init;
    /* functions */
    U32 *fstate;        /* per IR function: 0 unreached, 1 reached */
    U32 *work, nwork, capwork;
    char **fname;       /* C names */
    U8 *fneedcs;        /* uses w_cs (requires / frame) */
    U8 *mayfree;        /* per IR function: a call may change a generation */
    U32 nmayfree;       /* entries of mayfree */
    U32 capf;
    NameSet names;
    /* types */
    char **tname;
    U8 *tstate;         /* 1 defining, 2 defined */
    U8 *tblob;          /* defined as a byte blob */
    U32 capt;
    /* sites, files, messages */
    U32 *siteid;        /* irm site -> dense index (0 = not yet) */
    U32 capsite;
    DSite *dsites;
    U32 ndsites, capdsites;
    U32 *fileid;        /* prog file -> dense file index + 1 */
    U32 *files, nfiles;
    char **msgs;
    U32 nmsgs, capmsgs;
    NameSet msgset;
    U32 *msgidx;        /* parallel to msgset slots: message index */
    /* blobs */
    U32 *blobid;        /* irm blob -> 1 if emitted */
    U32 capblob;
    /* function pointer typedefs, foreign declarations, enum helpers */
    NameSet fts, foreign;
    char **ftsig;
    U32 nft, capft;
    U32 *enumhelp;      /* per type: 1 member test, 2 name helper emitted */
    U32 capenum;
    int error;
} G;

static void grow_u32(U32 **a, U32 *cap, U32 need)
{
    if (need > *cap) {
        U32 old = *cap;
        *a = (U32 *)grow_array(*a, cap, need, sizeof(U32));
        memset(*a + old, 0, (*cap - old) * sizeof(U32));
    }
}

static void cg_fail(const char *what, const char *arg)
{
    if (!G.error)
        fprintf(stderr, "w: error[E0001]: the c target cannot translate this program: %s%s\n", what, arg ? arg : "");
    G.error = 1;
}

/* ---- type names and definitions ---- */

static void ensure_types(void)
{
    if (tt.n + 1 > G.capt) {
        U32 old = G.capt, n = tt.n + 256, i;
        G.tname = (char **)xrealloc(G.tname, n * sizeof(char *));
        G.tstate = (U8 *)xrealloc(G.tstate, n);
        G.tblob = (U8 *)xrealloc(G.tblob, n);
        for (i = old; i < n; i++) {
            G.tname[i] = 0;
            G.tstate[i] = 0;
            G.tblob[i] = 0;
        }
        G.capt = n;
    }
}

static const char *ct(U32 t);

static int is_zero_size(U32 t)
{
    return t != TID_TYPE && ir_size(t) == 0;
}

/* the C name of a named struct with a fixed runtime type */
static const char *runtime_struct(U32 b)
{
    const char *s;
    if (TKIND(b) != TY_STRUCT)
        return 0;
    s = type_str(b);
    if (strcmp(s, "std/raw.Block") == 0)
        return "w_block";
    if (strcmp(s, "std/core.File") == 0)
        return "w_file";
    return 0;
}

static const char *int_ct(int bits, int sgn)
{
    switch (bits) {
    case 8: return sgn ? "w_i8" : "w_u8";
    case 16: return sgn ? "w_i16" : "w_u16";
    case 32: return sgn ? "w_i32" : "w_u32";
    default: return sgn ? "w_i64" : "w_u64";
    }
}

static const char *align_ct(U32 al)
{
    return al >= 8 ? "w_u64" : al == 4 ? "w_u32" : al == 2 ? "w_u16" : "w_u8";
}

static void layout_check(U32 tid, const char *what, const char *expr, U32 val)
{
    pf(&G.types, "W_CHECK(t%lu_%s, %s == %lu);\n", (unsigned long)tid, what, expr, (unsigned long)val);
}

/* Is the C struct for W type b (struct / union / flag optional) exactly
 * W's layout?  Zero-size members are left out of C types, which is only
 * correct when their alignment does not matter. */
static int needs_blob(U32 b)
{
    U32 i;
    Type *ty = TYPE(b);
    switch (ty->kind) {
    case TY_STRUCT:
        for (i = 0; i < ty->b; i++) {
            U32 ft = tt.fields[ty->a + i].type;
            if (is_zero_size(ft) && ir_align(ft) > 1)
                return 1;
        }
        return 0;
    case TY_UNION: {
        U32 wal = 1, cal = 1, nz = 0, tagsize = ty->b <= 256 ? 1 : 2;
        for (i = 0; i < ty->b; i++) {
            U32 pt = tt.fields[ty->a + i].type;
            if (!pt)
                continue;
            if (ir_align(pt) > wal)
                wal = ir_align(pt);
            if (!is_zero_size(pt)) {
                nz++;
                if (ir_align(pt) > cal)
                    cal = ir_align(pt);
            }
        }
        if (wal != cal)
            return 1;
        if (!nz && ir_size(b) != tagsize)
            return 1;
        return 0;
    }
    case TY_OPT:
        return is_zero_size(ty->a) && ir_size(b) != 1;
    default:
        return 1;
    }
}

static void define_type(U32 b, const char *name)
{
    Type *ty = TYPE(b);
    U32 i, size = ir_size(b);
    Buf body, chk;
    body.p = chk.p = 0;
    body.n = body.cap = chk.n = chk.cap = 0;
    if (needs_blob(b) && ty->kind != TY_ARRAY) {
        G.tblob[b] = 1;
        pf(&G.types, "typedef union %s { w_u8 b[%lu]; %s al; } %s;   /* %s (byte layout) */\n", name,
           (unsigned long)size, align_ct(ir_align(b)), name, cmt(type_str(b)));
        pf(&chk, "sizeof(%s)", name);
        layout_check(b, "size", chk.p, size);
        buf_free(&chk);
        return;
    }
    switch (ty->kind) {
    case TY_STRUCT:
        for (i = 0; i < ty->b; i++) {
            Field *f = &tt.fields[ty->a + i];
            const char *fc;
            if (is_zero_size(f->type))
                continue;
            fc = ct(f->type);
            pf(&body, "    %s ", fc);
            member_name(&body, f->name, i);
            buf_puts(&body, ";\n");
        }
        pf(&G.types, "typedef struct %s {   /* %s */\n", name, cmt(type_str(b)));
        buf_puts(&G.types, body.p ? body.p : "");
        pf(&G.types, "} %s;\n", name);
        pf(&chk, "sizeof(%s)", name);
        layout_check(b, "size", chk.p, size);
        for (i = 0; i < ty->b; i++) {
            Field *f = &tt.fields[ty->a + i];
            Buf m, w;
            if (is_zero_size(f->type))
                continue;
            m.p = w.p = 0;
            m.n = m.cap = w.n = w.cap = 0;
            member_name(&m, f->name, i);
            pf(&w, "offsetof(%s, %s)", name, m.p);
            pf(&G.types, "W_CHECK(t%lu_f%lu, %s == %lu);\n", (unsigned long)b, (unsigned long)i, w.p,
               (unsigned long)u64_to_ul(f->val));
            buf_free(&m);
            buf_free(&w);
        }
        break;
    case TY_ARRAY:
        pf(&G.types, "typedef struct %s { %s a[%lu]; } %s;   /* %s */\n", name, ct(ty->a),
           (unsigned long)u64_to_ul(ty->len), name, cmt(type_str(b)));
        pf(&chk, "sizeof(%s)", name);
        layout_check(b, "size", chk.p, size);
        break;
    case TY_UNION: {
        U32 tagsize = ty->b <= 256 ? 1 : 2, nz = 0;
        for (i = 0; i < ty->b; i++) {
            Field *f = &tt.fields[ty->a + i];
            if (!f->type || is_zero_size(f->type))
                continue;
            pf(&body, "        %s ", ct(f->type));
            member_name(&body, f->name, i);
            buf_puts(&body, ";\n");
            nz++;
        }
        pf(&G.types, "typedef struct %s {   /* %s */\n    %s tag;\n", name, cmt(type_str(b)), tagsize == 1 ? "w_u8" : "w_u16");
        if (nz) {
            buf_puts(&G.types, "    union {\n");
            buf_puts(&G.types, body.p);
            buf_puts(&G.types, "    } p;\n");
        }
        pf(&G.types, "} %s;\n", name);
        pf(&chk, "sizeof(%s)", name);
        layout_check(b, "size", chk.p, size);
        if (nz) {
            Buf w;
            w.p = 0;
            w.n = w.cap = 0;
            pf(&w, "offsetof(%s, p)", name);
            layout_check(b, "p", w.p, ir_union_payload_off(b));
            buf_free(&w);
        }
        break;
    }
    case TY_OPT:
        if (is_zero_size(ty->a)) {
            pf(&G.types, "typedef struct %s { w_bool some; } %s;   /* %s */\n", name, name, cmt(type_str(b)));
        } else {
            Buf w;
            w.p = 0;
            w.n = w.cap = 0;
            pf(&G.types, "typedef struct %s { %s v; w_bool some; } %s;   /* %s */\n", name, ct(ty->a), name,
               cmt(type_str(b)));
            pf(&w, "offsetof(%s, some)", name);
            layout_check(b, "some", w.p, ir_size(ty->a));
            buf_free(&w);
        }
        pf(&chk, "sizeof(%s)", name);
        layout_check(b, "size", chk.p, size);
        break;
    default:
        break;
    }
    buf_free(&body);
    buf_free(&chk);
}

static const char *ct(U32 t)
{
    U32 b = type_base(t);
    Type *ty = TYPE(b);
    switch (ty->kind) {
    case TY_BOOL: return "w_bool";
    case TY_INT: return int_ct(ty->bits, (ty->flags & TFL_SIGNED) != 0);
    case TY_FLOAT: return ty->bits == 32 ? "float" : "double";
    case TY_RUNE: case TY_ERROR: case TY_TYPE: return "w_u32";
    case TY_ENUM: return ct(ty->c);
    case TY_RAWPTR: return "w_rawptr";
    case TY_STRING: case TY_SLICE: return "w_slice";
    case TY_ANY: return "w_any";
    case TY_PTR: return "w_ref";
    case TY_FN: return "w_fnptr";
    default: break;
    }
    if (is_zero_size(b))
        return "w_unit";
    if (ty->kind == TY_OPT && ir_opt_niche(b))
        return ct(ty->a);
    ensure_types();
    if (G.tname[b])
        return G.tname[b];
    {
        const char *rs = runtime_struct(b);
        Buf n;
        n.p = 0;
        n.n = n.cap = 0;
        if (rs) {
            G.tname[b] = xstrdup(rs);
            G.tstate[b] = 2;
            if (strcmp(rs, "w_block") == 0)
                pf(&G.types, "W_CHECK(t%lu_size, sizeof(w_block) == %lu);   /* std/raw.Block */\n",
                   (unsigned long)b, (unsigned long)ir_size(b));
            else
                pf(&G.types, "W_CHECK(t%lu_size, sizeof(w_file) == %lu);   /* std/core.File */\n",
                   (unsigned long)b, (unsigned long)ir_size(b));
            return G.tname[b];
        }
        pf(&n, "t%lu_", (unsigned long)b);
        {
            const char *s = type_str(b);
            sanitize(&n, s, (U32)strlen(s), 40);
        }
        G.tname[b] = n.p;
        if (G.tstate[b] == 0) {
            G.tstate[b] = 1;
            define_type(b, n.p);
            G.tstate[b] = 2;
        }
        return G.tname[b];
    }
}


static int tkind(U32 t)
{
    return TKIND(type_base(t));
}

static int is_int(U32 t)
{
    return ir_class(t) == RC_INT && tkind(t) != TY_RAWPTR && tkind(t) != TY_FN;
}

static int ibits(U32 t)
{
    return ir_int_bits(t);
}

static int isgn(U32 t)
{
    return ir_int_signed(t);
}

static int is_float(U32 t)
{
    return ir_class(t) == RC_FLOAT;
}

static int fbits(U32 t)
{
    return TYPE(type_base(t))->bits;
}

/* kname of interp.c: the integer kind's spelling */
static const char *kname(U32 t)
{
    if (tkind(t) == TY_BOOL)
        return "bool";
    return int_ct(ibits(t), isgn(t)) + 2;
}

/* ---- sites, files, messages ---- */

static U32 file_index(U32 file)
{
    if (!G.fileid) {
        G.fileid = (U32 *)xmalloc((prog.nfiles + 1) * sizeof(U32));
        memset(G.fileid, 0, (prog.nfiles + 1) * sizeof(U32));
        G.files = (U32 *)xmalloc((prog.nfiles + 1) * sizeof(U32));
    }
    if (!G.fileid[file]) {
        G.files[G.nfiles] = file;
        G.fileid[file] = ++G.nfiles;
    }
    return G.fileid[file] - 1;
}

static U32 new_dsite(U32 file, U32 off, U32 irf, U32 cond, U32 cond_len, int kind)
{
    DSite *d;
    if (G.ndsites + 1 > G.capdsites)
        G.dsites = (DSite *)grow_array(G.dsites, &G.capdsites, G.ndsites + 1, sizeof(DSite));
    if (G.ndsites == 0) {
        memset(&G.dsites[0], 0, sizeof(DSite));
        G.ndsites = 1;
        return new_dsite(file, off, irf, cond, cond_len, kind);
    }
    d = &G.dsites[G.ndsites];
    d->file = file;
    d->off = off;
    d->irf = irf;
    d->cond = cond;
    d->cond_len = cond_len;
    d->kind = (U8)kind;
    if (file)
        file_index(file);
    return G.ndsites++;
}

/* dense site index of IR site s (0 stays 0) */
static U32 site(U32 s)
{
    IrSite *is;
    int k = 0;
    if (!s)
        return 0;
    grow_u32(&G.siteid, &G.capsite, irm.nsites + 1);
    if (G.siteid[s])
        return G.siteid[s];
    is = &irm.sites[s];
    if (is->kind == SITE_ASSERT || is->kind == SITE_AUDIT || is->kind == SITE_REQUIRES || is->kind == SITE_ENSURES)
        k |= 1;
    if (is->kind == SITE_REQUIRES)
        k |= 2;
    G.siteid[s] = new_dsite(is->file, is->off, is->func, is->cond, is->cond_len, k);
    return G.siteid[s];
}

/* index of message text m (kind: message, \001 = a value) */
static U32 msg(const char *m)
{
    U32 i;
    for (i = str_hash(m) & G.msgset.mask; G.msgset.s && G.msgset.s[i]; i = (i + 1) & G.msgset.mask)
        if (strcmp(G.msgset.s[i], m) == 0)
            break;
    if (G.msgset.s && G.msgset.s[i]) {
        U32 k;
        for (k = 0; k < G.nmsgs; k++)
            if (strcmp(G.msgs[k], m) == 0)
                return k;
    }
    nameset_add(&G.msgset, m);
    if (G.nmsgs + 1 > G.capmsgs) {
        G.capmsgs = G.capmsgs ? G.capmsgs * 2 : 64;
        G.msgs = (char **)xrealloc(G.msgs, G.capmsgs * sizeof(char *));
    }
    G.msgs[G.nmsgs] = xstrdup(m);
    return G.nmsgs++;
}

static const char *site_kind_name(int k)
{
    switch (k) {
    case SITE_ASSERT: case SITE_AUDIT: return "assert";
    case SITE_REQUIRES: return "requires";
    case SITE_ENSURES: return "ensures";
    case SITE_PANIC: return "panic";
    case SITE_BOUNDS: return "bounds";
    case SITE_STRB: return "string boundary";
    case SITE_STALE: return "stale";
    case SITE_PLACEHOLDER: return "placeholder";
    case SITE_OVERFLOW: return "overflow";
    case SITE_DIVISION: return "division";
    case SITE_SHIFT: return "shift";
    case SITE_CAST: return "cast";
    case SITE_UNWRAP: return "unwrap";
    case SITE_ANYTYPE: return "any type";
    case SITE_EXIT: return "exit code";
    default: return "internal";
    }
}

static const char *op_text(U32 op)
{
    switch (op) {
    case T_PLUS: return "+";
    case T_MINUS: return "-";
    case T_STAR: return "*";
    case T_SLASH: return "/";
    case T_PERCENT: return "%";
    case T_SHL: return "<<";
    case T_SHR: return ">>";
    case T_PLUS_ASSIGN: return "+=";
    case T_MINUS_ASSIGN: return "-=";
    case T_STAR_ASSIGN: return "*=";
    case T_SLASH_ASSIGN: return "/=";
    case T_PERCENT_ASSIGN: return "%=";
    case T_SHL_ASSIGN: return "<<=";
    case T_SHR_ASSIGN: return ">>=";
    default: return "?";
    }
}

/* ---- reachability ---- */

static void ensure_funcs(void)
{
    if (irm.nfuncs + 1 > G.capf) {
        U32 old = G.capf, n = irm.nfuncs + 256, i;
        G.fstate = (U32 *)xrealloc(G.fstate, n * sizeof(U32));
        G.fname = (char **)xrealloc(G.fname, n * sizeof(char *));
        G.fneedcs = (U8 *)xrealloc(G.fneedcs, n);
        for (i = old; i < n; i++) {
            G.fstate[i] = 0;
            G.fname[i] = 0;
            G.fneedcs[i] = 0;
        }
        G.capf = n;
    }
}

static void reach(U32 f)
{
    ensure_funcs();
    if (!f || G.fstate[f])
        return;
    G.fstate[f] = 1;
    if (G.nwork + 1 > G.capwork)
        G.work = (U32 *)grow_array(G.work, &G.capwork, G.nwork + 1, sizeof(U32));
    G.work[G.nwork++] = f;
}

static void reach_blob(U32 bi)
{
    IrBlob *b = &irm.blobs[bi];
    U32 i;
    for (i = 0; i < b->nrelocs; i++)
        if (irm.relocs[b->reloc0 + i].kind == RELOC_FN)
            reach(irm.relocs[b->reloc0 + i].target);
}

static int lower_reachable(void)
{
    U32 k;
    for (k = 0; k < G.nwork; k++) {
        U32 f = G.work[k], need = 0, b, i;
        IrFunc *fn;
        if (!ir_lower(f, &need)) {
            Buf n;
            n.p = 0;
            n.n = n.cap = 0;
            if (need)
                func_display(need, &n);
            cg_fail("a function was not checked: ", n.p ? n.p : "?");
            buf_free(&n);
            return 0;
        }
        fn = &irm.funcs[f];
        if (fn->flags & IRF_FRAME)
            G.fneedcs[f] = 1;
        for (b = 0; b < fn->nblocks; b++) {
            IrBlock *bl = &irm.blocks[fn->block0 + b];
            for (i = 0; i < bl->n; i++) {
                IrIns *in = &irm.ins[bl->first + i];
                if (in->site && irm.sites[in->site].kind == SITE_REQUIRES)
                    G.fneedcs[f] = 1;
                if (in->op == IR_CALL)
                    reach(in->a);
                else if (in->op == IR_FUNC)
                    reach(in->a);
                else if (in->op == IR_BLOB)
                    reach_blob(in->a);
            }
        }
        ensure_funcs();
    }
    return 1;
}

/* C names of W functions (docs/design.md 13.1): FN_PREFIX + the sanitized
 * display name, plus "_N" for uniqueness.  No identifier of the prelude,
 * the runtime or the float formatter begins with FN_PREFIX ("make
 * check-c-names" verifies it), and the other generated names (w_/W_
 * names, types t<N>_..., locals rN, labels bN) cannot begin with it, so
 * no W declaration's name can collide with them (stage0 bug 002). */
#define FN_PREFIX "wf_"

static void name_funcs(void)
{
    U32 k;
    for (k = 0; k < G.nwork; k++) {
        U32 f = G.work[k], n = 2;
        IrFunc *fn = &irm.funcs[f];
        Buf b;
        U32 base;
        b.p = 0;
        b.n = b.cap = 0;
        buf_puts(&b, FN_PREFIX);
        sanitize(&b, (const char *)irm.data + fn->name, fn->name_len, 48);
        if (b.n == sizeof FN_PREFIX - 1)
            buf_puts(&b, "f");
        base = b.n;
        while (!nameset_add(&G.names, b.p)) {
            b.n = base;
            pf(&b, "_%lu", (unsigned long)n++);
        }
        G.fname[f] = b.p;
    }
}

/* ---- per-function emission ---- */

typedef struct FnCtx {
    U32 f;
    IrFunc *fn;
    Buf *o;
    U8 *rd, *wr;        /* per register: read / written */
    U32 *nrd, *nwr;     /* per register: number of reads / writes */
    U32 *nxs;           /* per register: reads as the source of EXTRACT(I) */
    U32 *blob;          /* per register: 1 + the blob of its IR_BLOB write */
    U8 *direct;         /* per register: constant blob read in place (its
                         * only write is an IR_BLOB; every read is an
                         * EXTRACT/EXTRACTI, which reads w_bN directly) */
    /* redundant generation checks (spec opt.check.dominated) */
    U32 *gkey;          /* per register: 1 + key of its header, or 0 */
    U32 ngkeys, gw;     /* number of keys, bitset words per set */
    U32 *gin;           /* per block: keys checked on every path to it */
    U32 *gcur;          /* the current set while emitting */
    U8 *label;          /* per block: needs a label */
    U32 cur, next;      /* current block, the block emitted next */
    int user;           /* test build and user (non-std) code */
    int calls;          /* makes W calls */
    int need_ft, need_sz;
    U32 oused;                  /* bit i: out-parameter w_oi written */
    Buf temps;          /* declarations of temporaries */
    U32 ntemps;
} FnCtx;

static FnCtx *F;

static U32 RT(U32 r)
{
    return IR_REGTYPE(F->f, r);
}

static const char *R(U32 r)
{
    static char buf[32][16];
    static int k;
    k = (k + 1) & 31;
    sprintf(buf[k], "r%lu", (unsigned long)r);
    return buf[k];
}

/* a fresh temporary of C type c (declared at the top of the function) */
static const char *temp(const char *c)
{
    static char buf[8][16];
    static int k;
    k = (k + 1) & 7;
    sprintf(buf[k], "w_t%lu", (unsigned long)++F->ntemps);
    if (strcmp(c, "w_i64") == 0 || strcmp(c, "w_u64") == 0)
        pf(&F->temps, "    %s %s = W_Z64;\n", c, buf[k]);
    else if (strncmp(c, "w_", 2) == 0 && (strcmp(c, "w_slice") == 0 || strcmp(c, "w_ref") == 0 ||
                                          strcmp(c, "w_any") == 0 || strcmp(c, "w_block") == 0 ||
                                          strcmp(c, "w_file") == 0))
        pf(&F->temps, "    %s %s;\n", c, buf[k]);
    else if (c[0] == 't' && c[1] != 0 && c[1] >= '0' && c[1] <= '9')
        pf(&F->temps, "    %s %s;\n", c, buf[k]);
    else
        pf(&F->temps, "    %s %s = 0;\n", c, buf[k]);
    return buf[k];
}

/* expression: integer register r as w_u64 bits / as w_i64 */
static void u64v(Buf *b, U32 r)
{
    U32 t = RT(r);
    if (ibits(t) == 64)
        pf(b, isgn(t) ? "W_S2U(%s)" : "%s", R(r));
    else
        pf(b, isgn(t) ? "W_SEXTU(%s)" : "W_ZEXT(%s)", R(r));
}

static void i64v(Buf *b, U32 r)
{
    U32 t = RT(r);
    if (ibits(t) == 64)
        pf(b, isgn(t) ? "%s" : "W_U2S(%s)", R(r));
    else
        pf(b, isgn(t) ? "W_SEXT(%s)" : "W_U2S(W_ZEXT(%s))", R(r));
}

static char *S_(void (*fn)(Buf *, U32), U32 r)
{
    static char buf[6][160];
    static int k;
    Buf b;
    b.p = 0;
    b.n = b.cap = 0;
    fn(&b, r);
    k = (k + 1) % 6;
    strncpy(buf[k], b.p, 159);
    buf[k][159] = 0;
    buf_free(&b);
    return buf[k];
}

#define U64V(r) S_(u64v, r)
#define I64V(r) S_(i64v, r)

/* integer conversion of expression e from type st to type dt (bits kept
 * modulo 2^dbits, sign-extension by st's signedness) */
static void conv_int(Buf *b, U32 st, U32 dt, const char *e)
{
    int sb = ibits(st), db = ibits(dt), ss = isgn(st), ds = isgn(dt);
    if (tkind(dt) == TY_BOOL && tkind(st) != TY_BOOL) {
        if (sb == 64)
            pf(b, "(w_bool)(W_LO32(%s) & 1)", e);
        else
            pf(b, "(w_bool)(%s & 1)", e);
        return;
    }
    if (sb == 64 && db == 64) {
        if (ss == ds)
            buf_puts(b, e);
        else
            pf(b, ds ? "W_U2S(%s)" : "W_S2U(%s)", e);
    } else if (sb == 64) {
        pf(b, "(%s)W_LO32(%s)", int_ct(db, ds), e);
    } else if (db == 64) {
        if (ss)
            pf(b, ds ? "W_SEXT(%s)" : "W_SEXTU(%s)", e);
        else
            pf(b, ds ? "W_U2S(W_ZEXT(%s))" : "W_ZEXT(%s)", e);
    } else if (sb == db && ss == ds) {
        buf_puts(b, e);
    } else {
        pf(b, "(%s)%s", int_ct(db, ds), e);
    }
}

/* integer constant of type t with value bits v */
static void kint(Buf *b, U32 t, U64 v)
{
    int bits = ibits(t), sgn = isgn(t), k = tkind(t);
    unsigned long lo = u64lo(v), hi = u64hi(v);
    if (k == TY_RAWPTR) {
        if (!lo && !hi)
            buf_puts(b, "(w_rawptr)0");
        else
            pf(b, "w_bitsptr(W_CU(0x%08lxUL, 0x%08lxUL))", hi, lo);
        return;
    }
    if (k == TY_FN) {
        buf_puts(b, "(w_fnptr)0");
        return;
    }
    if (k == TY_BOOL) {
        buf_puts(b, (lo & 1) ? "1" : "0");
        return;
    }
    if (bits == 64) {
        if (sgn && ((hi == 0 && lo < 0x80000000UL) || (hi == 0xFFFFFFFFUL && lo > 0x80000000UL))) {
            if (hi == 0)
                pf(b, "W_KS(%ld)", (long)lo);
            else
                pf(b, "W_KS(-%ld)", (long)(0xFFFFFFFFUL - lo + 1));
        } else if (!sgn && hi == 0 && lo < 0x80000000UL) {
            pf(b, "W_KU(%lu)", lo);
        } else {
            pf(b, "%s(0x%08lxUL, 0x%08lxUL)", sgn ? "W_CS" : "W_CU", hi, lo);
        }
        return;
    }
    if (bits < 32)
        lo &= (1UL << bits) - 1;
    if (sgn && (lo >> (bits - 1)) & 1) {
        unsigned long m = ((bits == 32 ? 0xFFFFFFFFUL : (1UL << bits) - 1) - lo) + 1;   /* magnitude */
        if (bits == 32 && m == 0x80000000UL)
            buf_puts(b, "(-2147483647L - 1)");
        else
            pf(b, m > 32767 ? "(-%luL)" : "(-%lu)", m);
    } else if (sgn) {
        pf(b, lo > 32767 ? "%luL" : "%lu", lo);
    } else {
        pf(b, lo > 32767 ? "%luUL" : "%luU", lo);
    }
}

static void kint_l(Buf *b, U32 t, long v)
{
    U64 x = i64_from_l(v);
    kint(b, t, x);
}

static double dbl_of_bits(U64 v)
{
    unsigned char t[8];
    double d;
    unsigned long lo = u64lo(v), hi = u64hi(v);
    int i;
    for (i = 0; i < 4; i++) {
        t[i] = (unsigned char)((lo >> (8 * i)) & 0xFF);
        t[4 + i] = (unsigned char)((hi >> (8 * i)) & 0xFF);
    }
    memcpy(&d, t, 8);   /* stage0 hosts are little-endian (as the interpreter's fast path) */
    return d;
}

/* float constant (value d already rounded to the type) */
static void kflt(Buf *b, double d, U64 bits)
{
    char t[40];
    if (d != d) {
        pf(b, "w_fbits(0x%08lxUL, 0x%08lxUL)", (unsigned long)u64hi(bits), (unsigned long)u64lo(bits));
        return;
    }
    if (d > 1.7976931348623157e308) {
        buf_puts(b, "HUGE_VAL");
        return;
    }
    if (d < -1.7976931348623157e308) {
        buf_puts(b, "(-HUGE_VAL)");
        return;
    }
    flt_format(t, d, 64);
    if (t[0] == '-')
        pf(b, "(%s)", t);
    else
        buf_puts(b, t);
}

static double f32_round(double d)
{
    if (d > 3.4028234663852886e38 || d < -3.4028234663852886e38) {
        double lim = 3.4028234663852886e38 + 10141204801825835211973625643008.0;   /* + 2^103 */
        if (d != d)
            return d;
        if (d >= lim || d <= -lim)
            return d > 0 ? d * 1e308 * 1e308 : -(d * -1e308 * 1e308);
        return d > 0 ? 3.4028234663852886e38 : -3.4028234663852886e38;
    }
    return (double)(float)d;
}

/* ---- member paths for extract / insert ---- */

static int same_ct(U32 a, U32 b, int *conv)
{
    *conv = 0;
    if (strcmp(ct(a), ct(b)) == 0)
        return 1;
    if (is_int(a) && is_int(b) && ir_size(a) == ir_size(b)) {
        *conv = 1;
        return 1;
    }
    return 0;
}

/* Finds a C member path in a value of type t to the sub-object at byte
 * off of type want.  *ft = the type of the member found. */
static int cpath(U32 t, U32 off, U32 want, Buf *p, U32 *ft, int *conv)
{
    U32 b = type_base(t), i;
    Type *ty = TYPE(b);
    const char *c;
    if (is_zero_size(b) || is_zero_size(want))
        return 0;
    if (off == 0 && ir_size(b) == ir_size(want) && same_ct(b, want, conv)) {
        *ft = b;
        return 1;
    }
    c = ct(b);
    if (strcmp(c, "w_ref") == 0 || strcmp(c, "w_slice") == 0 || strcmp(c, "w_any") == 0) {
        if (!is_int(want))
            return 0;
        if (off == 8 && ir_size(want) == 4) {
            buf_puts(p, ".gen");
            *ft = TID_U32;
        } else if (off == 12 && ir_size(want) == 4) {
            buf_puts(p, ".hoff");
            *ft = TID_U32;
        } else if (off == 16 && ir_size(want) == 8 && strcmp(c, "w_slice") == 0) {
            buf_puts(p, ".len");
            *ft = TID_U64;
        } else if (off == 16 && ir_size(want) == 4 && strcmp(c, "w_any") == 0) {
            buf_puts(p, ".tid");
            *ft = TID_U32;
        } else {
            return 0;
        }
        *conv = strcmp(ct(want), "w_u32") != 0 && strcmp(ct(want), "w_u64") != 0;
        return 1;
    }
    if (strcmp(c, "w_block") == 0) {
        if (off == 0 || off == 8) {
            if (tkind(want) != TY_RAWPTR)
                return 0;
            buf_puts(p, off == 0 ? ".addr" : ".header");
            *ft = TID_RAWPTR;
            *conv = 0;
            return 1;
        }
        if (off == 16 && is_int(want) && ir_size(want) == 8) {
            buf_puts(p, ".size");
            *ft = TID_I64;
            *conv = strcmp(ct(want), "w_i64") != 0;
            return 1;
        }
        return 0;
    }
    if (strcmp(c, "w_file") == 0) {
        if (off == 0 && is_int(want) && ir_size(want) == 8) {
            buf_puts(p, ".handle");
            *ft = TID_U64;
            *conv = strcmp(ct(want), "w_u64") != 0;
            return 1;
        }
        return 0;
    }
    if (c[0] != 't' || G.tblob[b])
        return 0;
    switch (ty->kind) {
    case TY_STRUCT:
        for (i = 0; i < ty->b; i++) {
            Field *f = &tt.fields[ty->a + i];
            U32 fo = (U32)u64_to_ul(f->val), fs = ir_size(f->type);
            if (fs && off >= fo && off < fo + fs) {
                U32 mark = p->n;
                buf_putc(p, '.');
                member_name(p, f->name, i);
                if (cpath(f->type, off - fo, want, p, ft, conv))
                    return 1;
                p->n = mark;
                return 0;
            }
        }
        return 0;
    case TY_ARRAY: {
        U32 es = ir_size(ty->a), k, mark = p->n;
        if (!es)
            return 0;
        k = off / es;
        pf(p, ".a[%lu]", (unsigned long)k);
        if (cpath(ty->a, off - k * es, want, p, ft, conv))
            return 1;
        p->n = mark;
        return 0;
    }
    case TY_UNION: {
        U32 po = ir_union_payload_off(b), tagsize = ty->b <= 256 ? 1 : 2;
        if (off == 0 && is_int(want) && ir_size(want) == tagsize) {
            buf_puts(p, ".tag");
            *ft = tagsize == 1 ? TID_U8 : TID_U16;
            *conv = strcmp(ct(want), ct(*ft)) != 0;
            return 1;
        }
        if (off < po)
            return 0;
        for (i = 0; i < ty->b; i++) {
            Field *f = &tt.fields[ty->a + i];
            U32 mark = p->n;
            if (!f->type || is_zero_size(f->type) || off - po >= ir_size(f->type))
                continue;
            buf_puts(p, ".p.");
            member_name(p, f->name, i);
            if (cpath(f->type, off - po, want, p, ft, conv))
                return 1;
            p->n = mark;
        }
        return 0;
    }
    case TY_OPT: {
        U32 es = ir_size(ty->a), mark = p->n;
        if (off == es && ir_size(want) == 1 && is_int(want)) {
            buf_puts(p, ".some");
            *ft = TID_BOOL;
            *conv = strcmp(ct(want), "w_bool") != 0;
            return 1;
        }
        if (off < es) {
            buf_puts(p, ".v");
            if (cpath(ty->a, off, want, p, ft, conv))
                return 1;
            p->n = mark;
        }
        return 0;
    }
    default:
        return 0;
    }
}

/* ---- emission helpers ---- */

#define O (F->o)

static void line(const char *fmt, ...)
{
    static char t[16384];
    va_list ap;
    va_start(ap, fmt);
    vsprintf(t, fmt, ap);
    va_end(ap);
    buf_puts(O, "    ");
    buf_puts(O, t);
    buf_putc(O, '\n');
}

/* rD = value of expression e of type st (converting to RT(d)) */
static void assign_expr(U32 d, U32 st, const char *e)
{
    U32 dt = RT(d);
    if (is_zero_size(dt))
        return;
    if (strcmp(ct(st), ct(dt)) == 0) {
        line("%s = %s;", R(d), e);
    } else if (is_int(st) && is_int(dt)) {
        Buf b;
        b.p = 0;
        b.n = b.cap = 0;
        conv_int(&b, st, dt, e);
        line("%s = %s;", R(d), b.p);
        buf_free(&b);
    } else {
        const char *t = temp(ct(st));
        U32 n = ir_size(st) < ir_size(dt) ? ir_size(st) : ir_size(dt);
        line("%s = %s;", t, e);
        line("memcpy(&%s, &%s, %lu);", R(d), t, (unsigned long)n);
    }
}

/* argument expression: register r passed as a value of type pt */
static const char *arg_expr(U32 r, U32 pt)
{
    static char buf[4][200];
    static int k;
    U32 at = RT(r);
    k = (k + 1) & 3;
    if (strcmp(ct(at), ct(pt)) == 0) {
        strcpy(buf[k], R(r));
    } else if (is_int(at) && is_int(pt)) {
        Buf b;
        b.p = 0;
        b.n = b.cap = 0;
        conv_int(&b, at, pt, R(r));
        strncpy(buf[k], b.p, 199);
        buf[k][199] = 0;
        buf_free(&b);
    } else {
        const char *t = temp(ct(pt));
        U32 n = ir_size(at) < ir_size(pt) ? ir_size(at) : ir_size(pt);
        line("memcpy(&%s, &%s, %lu);", t, R(r), (unsigned long)n);
        strcpy(buf[k], t);
    }
    return buf[k];
}

static void trap_c(U32 s, const char *m)
{
    line("w_trap(%lu, %lu);", (unsigned long)site(s), (unsigned long)msg(m));
}

/* kind prefix of a trap message */
static void trap_msg(char *out, const char *kind, const char *text)
{
    sprintf(out, "%s: %s", kind, text);
}

/* ---- function signatures ---- */

static U32 fn_param_type(U32 ftype, U32 i)
{
    Type *ty = TYPE(ftype);
    U32 pl = ty->a, n = LIST_LEN(pl), pt = LIST_AT(pl, i);
    if ((ty->flags & TFL_VARIADIC) && i + 1 == n)
        return type_slice(pt);
    return pt;
}

/* spec 10.5: functions of type ftype take a trailing detail slot pointer
 * (D *w_ds, 0 when the caller does not want the detail) iff their detail
 * type has a size; returns the detail type then, else 0 */
static U32 detail_slot(U32 ftype)
{
    U32 d;
    if (!ftype)
        return 0;
    d = TYPE(type_base(ftype))->c;
    return d && !is_zero_size(d) ? d : 0;
}

/* C signature of an IR function: "RET NAME(PARAMS)" (params named rN) */
static void signature(Buf *b, U32 f, const char *name, int named)
{
    IrFunc *fn = &irm.funcs[f];
    U32 i, np = fn->nparams, nr = fn->nres;
    U32 rl = fn->type ? TYPE(fn->type)->b : 0;
    int first = 1;
    pf(b, "%s %s(", nr ? ct(LIST_AT(rl, 0)) : "void", name);
    for (i = 0; i < np; i++) {
        U32 pt = fn->type ? fn_param_type(fn->type, i) : IR_REGTYPE(f, i + 1);
        if (!first)
            buf_puts(b, ", ");
        first = 0;
        if (named)
            pf(b, "%s r%lu", ct(pt), (unsigned long)(i + 1));
        else
            buf_puts(b, ct(pt));
    }
    for (i = 1; i < nr; i++) {
        if (!first)
            buf_puts(b, ", ");
        first = 0;
        if (named)
            pf(b, "%s *w_o%lu", ct(LIST_AT(rl, i)), (unsigned long)(i + 1));
        else
            pf(b, "%s *", ct(LIST_AT(rl, i)));
    }
    if (detail_slot(fn->type)) {
        if (!first)
            buf_puts(b, ", ");
        first = 0;
        pf(b, named ? "%s *w_ds" : "%s *", ct(detail_slot(fn->type)));
    }
    if (first)
        buf_puts(b, "void");
    buf_putc(b, ')');
}

/* typedef name of the C function pointer type of W fn type ftype */
static const char *fn_ptr_type(U32 ftype)
{
    Type *ty = TYPE(type_base(ftype));
    U32 pl = ty->a, rl = ty->b, i, np = LIST_LEN(pl), nr = LIST_LEN(rl);
    Buf s;
    U32 k;
    s.p = 0;
    s.n = s.cap = 0;
    pf(&s, "%s (*", nr ? ct(LIST_AT(rl, 0)) : "void");
    buf_puts(&s, "@)(");
    for (i = 0; i < np; i++) {
        if (i)
            buf_puts(&s, ", ");
        buf_puts(&s, ct(fn_param_type(type_base(ftype), i)));
    }
    for (i = 1; i < nr; i++) {
        if (np || i > 1)
            buf_puts(&s, ", ");
        pf(&s, "%s *", ct(LIST_AT(rl, i)));
    }
    if (detail_slot(ftype)) {
        if (np || nr > 1)
            buf_puts(&s, ", ");
        pf(&s, "%s *", ct(detail_slot(ftype)));
    }
    if (!np && nr <= 1 && !detail_slot(ftype))
        buf_puts(&s, "void");
    buf_putc(&s, ')');
    for (k = 0; k < G.nft; k++)
        if (strcmp(G.ftsig[k], s.p) == 0)
            break;
    if (k == G.nft) {
        char *at;
        if (G.nft + 1 > G.capft) {
            G.capft = G.capft ? G.capft * 2 : 16;
            G.ftsig = (char **)xrealloc(G.ftsig, G.capft * sizeof(char *));
        }
        G.ftsig[G.nft++] = xstrdup(s.p);
        at = strchr(s.p, '@');
        *at = 0;
        pf(&G.fwd, "typedef %sw_ft%lu%s;\n", s.p, (unsigned long)k, at + 1);
    }
    buf_free(&s);
    {
        static char nm[4][24];
        static int j;
        j = (j + 1) & 3;
        sprintf(nm[j], "w_ft%lu", (unsigned long)k);
        return nm[j];
    }
}

/* ---- C library names declared by the headers the runtime includes ---- */

static const char *const c_lib_names[] = {
    "memcpy", "memmove", "memset", "memcmp", "memchr", "strcpy", "strncpy", "strcat", "strncat", "strcmp",
    "strncmp", "strcoll", "strxfrm", "strchr", "strrchr", "strspn", "strcspn", "strpbrk", "strstr", "strtok",
    "strerror", "strlen", "atof", "atoi", "atol", "strtod", "strtol", "strtoul", "rand", "srand", "calloc",
    "malloc", "realloc", "free", "abort", "exit", "atexit", "getenv", "system", "bsearch", "qsort", "abs",
    "labs", "div", "ldiv", "mblen", "mbtowc", "wctomb", "mbstowcs", "wcstombs", "remove", "rename",
    "tmpfile", "tmpnam", "fclose", "fflush", "fopen", "freopen", "setbuf", "setvbuf", "fprintf", "fscanf",
    "printf", "scanf", "sprintf", "sscanf", "vfprintf", "vprintf", "vsprintf", "fgetc", "fgets", "fputc",
    "fputs", "getc", "getchar", "gets", "putc", "putchar", "puts", "ungetc", "fread", "fwrite", "fgetpos",
    "fseek", "fsetpos", "ftell", "rewind", "clearerr", "feof", "ferror", "perror", "fileno", "fdopen",
    "acos", "asin", "atan", "atan2", "cos", "sin", "tan", "cosh", "sinh", "tanh", "exp", "frexp", "ldexp",
    "log", "log10", "modf", "pow", "sqrt", "ceil", "fabs", "floor", "fmod", "clock", "difftime", "mktime",
    "time", "asctime", "ctime", "gmtime", "localtime", "strftime", "clock_gettime", "clock_getres",
    "nanosleep", "tzset", "setjmp", "longjmp", "stat", "fstat", "lstat", "mkdir", "chmod", "umask",
    "mkfifo", "opendir", "readdir", "closedir", "rewinddir", "getrlimit", "setrlimit", "getrusage",
    "getpriority", "setpriority", "ctermid", "flockfile", "funlockfile", "getc_unlocked",
    "getchar_unlocked", "putc_unlocked", "putchar_unlocked", "readdir_r", "localtime_r", "gmtime_r",
    "asctime_r", "ctime_r", "strtok_r", "rand_r", "setenv", "unsetenv", "seekdir", "telldir", "fchmod",
    "mknod", "timer_create", "timer_delete", "timer_settime", "timer_gettime", "timer_getoverrun",
    "clock_settime", "pclose", "popen", "putenv", "strerror_r", "fseeko", "ftello", "posix_memalign",
    "mkstemp", "strdup", "dirfd", "fdopendir", "scandir", "alphasort", "fchmodat", "fstatat", "mkdirat",
    "utimensat", "futimens", "mkfifoat", "mknodat", "getline", "getdelim", "dprintf", "fmemopen",
    "open_memstream", "vdprintf", "renameat", "stpcpy", "stpncpy", "strndup", "strnlen", "strsignal",
    "strcoll_l", "strerror_l", "strxfrm_l", "mkdtemp", "clock_nanosleep", "clock_getcpuclockid", 0
};

static int c_lib_declared(const char *s, U32 n)
{
    U32 i;
    for (i = 0; c_lib_names[i]; i++)
        if (strlen(c_lib_names[i]) == n && memcmp(c_lib_names[i], s, n) == 0)
            return 1;
    return 0;
}

/* C type of a value at the #foreign boundary */
static const char *foreign_ct(U32 t)
{
    if (is_int(t) && ibits(t) == 64)
        return isgn(t) ? "w_cs64" : "w_cu64";
    return ct(t);
}

/* ---- enum helpers ---- */

static void enum_helpers(U32 tb, int names)
{
    Type *ty = TYPE(tb);
    U32 i, j;
    const char *c = ct(tb);
    int bits = ibits(tb);
    grow_u32(&G.enumhelp, &G.capenum, tt.n + 1);
    if (G.enumhelp[tb] & (names ? 2 : 1))
        return;
    G.enumhelp[tb] |= names ? 2 : 1;
    if (!names) {
        pf(&G.fwd, "static int w_enum%lu(%s v)   /* is v a value of %s? */\n{\n", (unsigned long)tb, c, cmt(type_str(tb)));
        if (bits < 64)
            buf_puts(&G.fwd, "    switch (v) {\n");
    } else {
        pf(&G.fwd, "static const char *w_ename%lu(%s v)   /* member name of %s */\n{\n", (unsigned long)tb, c,
           cmt(type_str(tb)));
        if (bits < 64)
            buf_puts(&G.fwd, "    switch (v) {\n");
    }
    for (i = 0; i < ty->b; i++) {
        Field *f = &tt.fields[ty->a + i];
        Buf k;
        int dup = 0;
        U64 vi = f->val;
        for (j = 0; j < i; j++)
            if (u64_eq(tt.fields[ty->a + j].val, vi))
                dup = 1;
        if (dup)
            continue;
        k.p = 0;
        k.n = k.cap = 0;
        kint(&k, tb, vi);
        if (bits < 64) {
            if (names) {
                Str s = intern_str(&prog.ctx.names, f->name);
                pf(&G.fwd, "    case %s: return ", k.p);
                c_str(&G.fwd, s.p, s.len);
                buf_puts(&G.fwd, ";\n");
            } else {
                pf(&G.fwd, "    case %s:\n", k.p);
            }
        } else {
            if (names) {
                Str s = intern_str(&prog.ctx.names, f->name);
                pf(&G.fwd, "    if (W_EQ(v, %s)) return ", k.p);
                c_str(&G.fwd, s.p, s.len);
                buf_puts(&G.fwd, ";\n");
            } else {
                pf(&G.fwd, "    if (W_EQ(v, %s)) return 1;\n", k.p);
            }
        }
        buf_free(&k);
    }
    if (bits < 64) {
        if (!names && ty->b)
            buf_puts(&G.fwd, "        return 1;\n");
        buf_puts(&G.fwd, "    default: break;\n    }\n");
    }
    if (names)
        buf_puts(&G.fwd, "    return 0;\n}\n");
    else
        buf_puts(&G.fwd, "    return 0;\n}\n");
}

/* ---- the instructions ---- */

static const char *ck_name(U32 t)
{
    static char b[32];
    sprintf(b, "%s%d", isgn(t) ? "I" : "U", ibits(t));
    return b;
}

static void emit_overflow(IrIns *in, const char *opname)
{
    char m[200];
    sprintf(m, "overflow: result of %s does not fit in %s", opname, kname(in->type));
    trap_c(in->site, m);
}

static void emit_arith(IrIns *in)
{
    U32 t = in->type, d = in->dst, a = in->a, bb = in->b;
    const char *cd = R(d), *ca = R(a), *cb = bb ? R(bb) : "";
    char m[256];
    int bits, sgn;
    if (is_float(t)) {
        int f32 = fbits(t) == 32;
        const char *op = in->op == IR_ADD ? "+" : in->op == IR_SUB ? "-" : in->op == IR_MUL ? "*" : "/";
        switch (in->op) {
        case IR_ADD: case IR_SUB: case IR_MUL:
            if (f32) {
                F->need_ft = 1;
                line("w_ft = (double)%s %s %s;", ca, op, cb);
                line("%s = W_F32(w_ft);", cd);
            } else {
                line("%s = %s %s %s;", cd, ca, op, cb);
            }
            return;
        case IR_DIV:
            if (f32) {
                F->need_ft = 1;
                line("w_ft = %s != 0 ? (double)%s / %s : w_fdiv(%s, %s);", cb, ca, cb, ca, cb);
                line("%s = W_F32(w_ft);", cd);
            } else {
                line("%s = %s != 0 ? %s / %s : w_fdiv(%s, %s);", cd, cb, ca, cb, ca, cb);
            }
            return;
        case IR_NEG:
            line("%s = -%s;", cd, ca);
            return;
        case IR_ABS:
            line(f32 ? "%s = (float)fabs(%s);" : "%s = fabs(%s);", cd, ca);
            return;
        case IR_MIN:
            line(f32 ? "%s = (float)w_fmin(%s, %s);" : "%s = w_fmin(%s, %s);", cd, ca, cb);
            return;
        case IR_MAX:
            line(f32 ? "%s = (float)w_fmax(%s, %s);" : "%s = w_fmax(%s, %s);", cd, ca, cb);
            return;
        default:
            line("w_trap_internal(\"float operation %s\");", ir_op_names[in->op]);
            return;
        }
    }
    bits = ibits(t);
    sgn = isgn(t);
    switch (in->op) {
    case IR_ADD: case IR_SUB: case IR_MUL: {
        const char *k = in->op == IR_ADD ? "ADD" : in->op == IR_SUB ? "SUB" : "MUL";
        buf_puts(O, "    if (");
        pf(O, "W_CK_%s_%s(%s, %s, %s))\n    ", k, ck_name(t), cd, ca, cb);
        emit_overflow(in, op_text(irm.sites[in->site].op));
        return;
    }
    case IR_NEG: {
        Buf z;
        z.p = 0;
        z.n = z.cap = 0;
        kint_l(&z, t, 0);
        pf(O, "    if (W_CK_SUB_%s(%s, %s, %s))\n    ", ck_name(t), cd, z.p, ca);
        emit_overflow(in, irm.sites[in->site].op == T_MINUS ? "unary -" : op_text(irm.sites[in->site].op));
        buf_free(&z);
        return;
    }
    case IR_ABS: {
        Buf z;
        if (!sgn) {
            line("%s = %s;", cd, ca);
            return;
        }
        z.p = 0;
        z.n = z.cap = 0;
        kint_l(&z, t, 0);
        if (bits == 64)
            line("if (!W_ISNEG(%s)) %s = %s;", ca, cd, ca);
        else
            line("if (%s >= 0) %s = %s;", ca, cd, ca);
        pf(O, "    else if (W_CK_SUB_%s(%s, %s, %s))\n    ", ck_name(t), cd, z.p, ca);
        emit_overflow(in, "abs");
        buf_free(&z);
        return;
    }
    case IR_DIV: case IR_REM: {
        int rem = in->op == IR_REM;
        if (bits == 64)
            line("if (W_ISZ(%s))", cb);
        else
            line("if (%s == 0)", cb);
        buf_puts(O, "    ");
        trap_c(in->site, rem ? "division: remainder by zero" : "division: division by zero");
        if (sgn) {
            Buf mn, m1;
            mn.p = m1.p = 0;
            mn.n = mn.cap = m1.n = m1.cap = 0;
            kint(&mn, t, bits == 64 ? u64_make(0x80000000UL, 0) : u64_make(0, 1UL << (bits - 1)));
            kint_l(&m1, t, -1);
            if (bits == 64)
                line("if (W_EQ(%s, %s) && W_EQ(%s, %s))", cb, m1.p, ca, mn.p);
            else
                line("if (%s == %s && %s == %s)", cb, m1.p, ca, mn.p);
            sprintf(m, "division: %s %s -1 does not fit in %s",
                    bits == 64 ? "-9223372036854775808" : bits == 32 ? "-2147483648" : bits == 16 ? "-32768" : "-128",
                    op_text(irm.sites[in->site].op), kname(t));
            buf_puts(O, "    ");
            trap_c(in->site, m);
            buf_free(&mn);
            buf_free(&m1);
            if (bits == 64)
                line("%s = %s(%s, %s);", cd, rem ? "W_SREM64" : "W_SDIV64", ca, cb);
            else
                line("%s = (%s)%s(%s, %s);", cd, ct(t), rem ? "W_SREM32" : "W_SDIV32", ca, cb);
        } else {
            if (bits == 64)
                line("%s = %s(%s, %s);", cd, rem ? "W_UREM64" : "W_UDIV64", ca, cb);
            else
                line("%s = (%s)(%s %s %s);", cd, ct(t), ca, rem ? "%" : "/", cb);
        }
        return;
    }
    case IR_ADDW: case IR_SUBW: case IR_MULW: {
        const char *op = in->op == IR_ADDW ? "+" : in->op == IR_SUBW ? "-" : "*";
        if (bits == 64)
            line("%s = W_%sW_%s(%s, %s);", cd, in->op == IR_ADDW ? "ADD" : in->op == IR_SUBW ? "SUB" : "MUL",
                 sgn ? "S" : "U", ca, cb);
        else
            line("%s = (%s)(w_u32)((w_u32)%s %s (w_u32)%s);", cd, ct(t), ca, op, cb);
        return;
    }
    case IR_AND: case IR_OR: case IR_XOR: {
        const char *op = in->op == IR_AND ? "&" : in->op == IR_OR ? "|" : "^";
        if (bits == 64)
            line("%s = W_%s(%s, %s);", cd, in->op == IR_AND ? "AND" : in->op == IR_OR ? "OR" : "XOR", ca, cb);
        else
            line("%s = (%s)(%s %s %s);", cd, ct(t), ca, op, cb);
        return;
    }
    case IR_SHL: case IR_SHR: {
        U32 nt = RT(bb);
        int nb = ibits(nt), ns = isgn(nt);
        char cnt[200];
        if (nb == 64) {
            if (ns)
                line("if (W_ISNEG(%s) || !W_LT_U(W_S2U(%s), W_KU(%d)))", cb, cb, bits);
            else
                line("if (!W_LT_U(%s, W_KU(%d)))", cb, bits);
            sprintf(cnt, "W_LO32(%s)", cb);
        } else {
            if (ns)
                line("if (%s < 0 || %s >= %d)", cb, cb, bits);
            else
                line("if (%s >= %dU)", cb, bits);
            sprintf(cnt, "(unsigned)%s", cb);
        }
        sprintf(m, "shift: shift count \001 is out of range for %s", kname(t));
        line("    w_trap1(%lu, %lu, %s, %d);", (unsigned long)site(in->site), (unsigned long)msg(m), U64V(bb), ns);
        if (in->op == IR_SHL) {
            if (bits == 64)
                line("%s = W_SHL_%s(%s, %s);", cd, sgn ? "S" : "U", ca, cnt);
            else
                line("%s = (%s)((w_u32)%s << %s);", cd, ct(t), ca, cnt);
        } else {
            if (bits == 64)
                line("%s = W_SHR_%s(%s, %s);", cd, sgn ? "S" : "U", ca, cnt);
            else if (sgn)
                line("%s = (%s)W_SAR32(%s, %s);", cd, ct(t), ca, cnt);
            else
                line("%s = (%s)(%s >> %s);", cd, ct(t), ca, cnt);
        }
        return;
    }
    case IR_NOT:
        if (bits == 64)
            line("%s = W_NOT(%s);", cd, ca);
        else
            line("%s = (%s)~(w_u32)%s;", cd, ct(t), ca);
        return;
    case IR_LNOT:
        line("%s = !%s;", cd, ca);
        return;
    case IR_MIN: case IR_MAX: {
        char lt[200];
        if (bits == 64)
            sprintf(lt, "W_LT_%s(%s, %s)", sgn ? "S" : "U", ca, cb);
        else
            sprintf(lt, "%s < %s", ca, cb);
        if (in->op == IR_MIN)
            line("%s = %s ? %s : %s;", cd, lt, ca, cb);
        else
            line("%s = %s ? %s : %s;", cd, lt, cb, ca);
        return;
    }
    default:
        line("w_trap_internal(\"operation %s\");", ir_op_names[in->op]);
    }
}

static int is_pointerish(U32 t)
{
    return tkind(t) == TY_RAWPTR || tkind(t) == TY_FN;
}

static void emit_cmp(IrIns *in)
{
    U32 t = in->type;
    const char *cd = R(in->dst), *ca = R(in->a), *cb = R(in->b);
    static const char *const cop[] = { "==", "!=", "<", "<=", ">", ">=" };
    static const char *const mop[] = { "EQ", "NE", "LT", "LE", "GT", "GE" };
    int k = in->op - IR_EQ;
    if (in->a == in->b && is_float(t)) {
        line("%s = w_fself(%s, %s, %d);", cd, ca, cb, k);
        return;
    }
    if (in->a == in->b && (is_int(t) || is_pointerish(t))) {
        line("%s = %d;", cd, k == 0 || k == 3 || k == 5);
        line("(void)%s;", ca);
        return;
    }
    if (is_float(t) || (is_int(t) && ibits(t) < 64) || (is_pointerish(t) && k < 2)) {
        line("%s = %s %s %s;", cd, ca, cop[k], cb);
    } else if (is_int(t)) {
        if (k < 2)
            line("%s = W_%s(%s, %s);", cd, mop[k], ca, cb);
        else
            line("%s = W_%s_%s(%s, %s);", cd, mop[k], isgn(t) ? "S" : "U", ca, cb);
    } else if (is_pointerish(t)) {
        if (tkind(t) == TY_RAWPTR)
            line("%s = W_%s_U(w_ptrbits(%s), w_ptrbits(%s));", cd, mop[k], ca, cb);
        else
            line("%s = W_%s_U(w_fnbits(%s), w_fnbits(%s));", cd, mop[k], ca, cb);
    } else if (tkind(t) == TY_STRING) {
        line("%s = %sw_streq(%s, %s, %lu);", cd, k == 1 ? "!" : "", ca, cb, (unsigned long)site(in->site));
    } else {
        const char *c = ct(t);
        int any = tkind(t) == TY_ANY;
        if (strcmp(c, "w_ref") == 0 || strcmp(c, "w_slice") == 0 || strcmp(c, "w_any") == 0) {
            if (any)
                line("%s = %s(%s.addr == %s.addr && %s.tid == %s.tid);", cd, k == 1 ? "!" : "", ca, cb, ca, cb);
            else
                line("%s = %s.addr %s %s.addr;", cd, ca, k == 1 ? "!=" : "==", cb);
        } else if (strcmp(c, "w_fnptr") == 0) {
            line("%s = %s %s %s;", cd, ca, k == 1 ? "!=" : "==", cb);
        } else {
            line("%s = memcmp(&%s, &%s, 8) %s 0;", cd, ca, cb, k == 1 ? "!=" : "==");
        }
    }
}

static void fpow2(char *out, int e)
{
    static const char *const p[] = { "128.0", "256.0", "32768.0", "65536.0", "2147483648.0", "4294967296.0",
                                     "9223372036854775808.0", "18446744073709551616.0" };
    int i = e == 7 ? 0 : e == 8 ? 1 : e == 15 ? 2 : e == 16 ? 3 : e == 31 ? 4 : e == 32 ? 5 : e == 63 ? 6 : 7;
    strcpy(out, p[i]);
}

static void emit_conv(IrIns *in)
{
    U32 d = in->dst, a = in->a, dt = RT(d), st = RT(a), tb = type_base(dt);
    int sc = ir_class(st), dc = ir_class(dt);
    const char *cd = R(d), *ca = R(a);
    char m[400];
    if (is_zero_size(dt))
        return;
    if (sc == RC_AGG || dc == RC_AGG) {
        if (strcmp(ct(st), ct(dt)) == 0)
            line("%s = %s;", cd, ca);
        else
            line("memcpy(&%s, &%s, %lu);", cd, ca,
                 (unsigned long)(ir_size(st) < ir_size(dt) ? ir_size(st) : ir_size(dt)));
        return;
    }
    if (is_pointerish(st) || is_pointerish(dt)) {
        /* rawptr / fn value bits */
        if (strcmp(ct(st), ct(dt)) == 0)
            line("%s = %s;", cd, ca);
        else if (tkind(dt) == TY_RAWPTR && is_int(st))
            line("%s = w_bitsptr(%s);", cd, U64V(a));
        else if (tkind(st) == TY_RAWPTR && is_int(dt)) {
            Buf b;
            char e[200];
            b.p = 0;
            b.n = b.cap = 0;
            sprintf(e, "w_ptrbits(%s)", ca);
            conv_int(&b, TID_U64, dt, e);
            line("%s = %s;", cd, b.p);
            buf_free(&b);
        } else {
            line("memcpy(&%s, &%s, 8);", cd, ca);
        }
        return;
    }
    if (in->op == IR_BITCAST) {
        if (sc == RC_INT && dc == RC_FLOAT) {
            if (fbits(dt) == 64) {
                line("%s = w_f64_of_bits(%s);", cd, U64V(a));
            } else {
                Buf b;
                b.p = 0;
                b.n = b.cap = 0;
                conv_int(&b, st, TID_U32, ca);
                line("%s = w_f32_of_bits(%s);", cd, b.p);
                buf_free(&b);
            }
            return;
        }
        if (sc == RC_FLOAT && dc == RC_INT) {
            char e[100];
            Buf b;
            b.p = 0;
            b.n = b.cap = 0;
            if (fbits(st) == 64) {
                sprintf(e, "w_bits_of_f64(%s)", ca);
                conv_int(&b, TID_U64, dt, e);
            } else {
                sprintf(e, "w_bits_of_f32(%s)", ca);
                conv_int(&b, TID_U32, dt, e);
            }
            line("%s = %s;", cd, b.p);
            buf_free(&b);
            return;
        }
        if (sc == RC_FLOAT && dc == RC_FLOAT) {
            line("%s = %s;", cd, ca);
            return;
        }
        /* int -> int: as truncate */
    }
    if (in->op == IR_TRUNC || in->op == IR_BITCAST) {
        Buf b;
        b.p = 0;
        b.n = b.cap = 0;
        conv_int(&b, st, dt, ca);
        line("%s = %s;", cd, b.p);
        buf_free(&b);
        return;
    }
    /* IR_CAST */
    if (sc == RC_INT && dc == RC_INT) {
        int sb = ibits(st), ss = isgn(st), db = ibits(dt), ds = isgn(dt);
        Buf cond, cv;
        cond.p = cv.p = 0;
        cond.n = cond.cap = cv.n = cv.cap = 0;
        if (TKIND(tb) == TY_RUNE) {
            db = 32;
            ds = 0;
        }
        /* fits(v, from, to) */
        if (ss && ds && db < sb) {
            Buf lo, hi;
            lo.p = hi.p = 0;
            lo.n = lo.cap = hi.n = hi.cap = 0;
            if (sb == 64) {
                kint(&lo, st, db == 32 ? u64_make(0xFFFFFFFFUL, 0x80000000UL) : i64_from_l(-(1L << (db - 1))));
                kint(&hi, st, u64_from_ul((1UL << (db - 1)) - 1));
                pf(&cond, "W_LT_S(%s, %s) || W_GT_S(%s, %s)", ca, lo.p, ca, hi.p);
            } else {
                pf(&cond, "%s < %ld || %s > %ld", ca, -(1L << (db - 1)), ca, (long)((1UL << (db - 1)) - 1));
            }
            buf_free(&lo);
            buf_free(&hi);
        } else if (ss && !ds) {
            if (sb == 64)
                pf(&cond, "W_ISNEG(%s)", ca);
            else
                pf(&cond, "%s < 0", ca);
            if (db < sb) {
                if (sb == 64) {
                    Buf hi;
                    hi.p = 0;
                    hi.n = hi.cap = 0;
                    kint(&hi, st, db == 32 ? u64_make(0, 0xFFFFFFFFUL) : u64_from_ul((1UL << db) - 1));
                    pf(&cond, " || W_GT_S(%s, %s)", ca, hi.p);
                    buf_free(&hi);
                } else {
                    pf(&cond, " || %s > %ld", ca, (long)((1UL << db) - 1));
                }
            }
        } else if (!ss && ds && db <= sb) {
            if (sb == 64) {
                Buf hi;
                hi.p = 0;
                hi.n = hi.cap = 0;
                kint(&hi, st, db == 64 ? u64_make(0x7FFFFFFFUL, 0xFFFFFFFFUL) : u64_from_ul((1UL << (db - 1)) - 1));
                pf(&cond, "W_GT_U(%s, %s)", ca, hi.p);
                buf_free(&hi);
            } else {
                pf(&cond, "%s > %luU", ca, (1UL << (db - 1)) - 1);
            }
        } else if (!ss && !ds && db < sb) {
            if (sb == 64) {
                Buf hi;
                hi.p = 0;
                hi.n = hi.cap = 0;
                kint(&hi, st, db == 32 ? u64_make(0, 0xFFFFFFFFUL) : u64_from_ul((1UL << db) - 1));
                pf(&cond, "W_GT_U(%s, %s)", ca, hi.p);
                buf_free(&hi);
            } else {
                pf(&cond, "%s > %luU", ca, (1UL << db) - 1);
            }
        }
        conv_int(&cv, st, dt, ca);
        if (TKIND(tb) == TY_ENUM) {
            enum_helpers(tb, 0);
            line("if (%s%s!w_enum%lu(%s))", cond.p ? cond.p : "", cond.p ? " || " : "", (unsigned long)tb, cv.p);
            {
                const char *tn = type_str(tb);
                char nm[210];
                sprintf(nm, "%.200s", tn);
                sprintf(m, "cast: \001 is not a value of enum %s", nm);
            }
            line("    w_trap1(%lu, %lu, %s, %d);", (unsigned long)site(in->site), (unsigned long)msg(m), U64V(a), ss);
        } else if (TKIND(tb) == TY_RUNE) {
            Buf c32;
            c32.p = 0;
            c32.n = c32.cap = 0;
            conv_int(&c32, st, TID_U32, ca);
            line("if (%s%s%s > 0x10FFFFUL || (%s >= 0xD800 && %s <= 0xDFFF))", cond.p ? cond.p : "",
                 cond.p ? " || " : "", c32.p, c32.p, c32.p);
            line("    w_trap1(%lu, %lu, %s, %d);", (unsigned long)site(in->site),
                 (unsigned long)msg("cast: \001 is not a Unicode scalar value"), U64V(a), ss);
            buf_free(&c32);
        } else if (cond.p) {
            line("if (%s)", cond.p);
            sprintf(m, "cast: \001 does not fit in %s", kname(dt));
            line("    w_trap1(%lu, %lu, %s, %d);", (unsigned long)site(in->site), (unsigned long)msg(m), U64V(a), ss);
        }
        line("%s = %s;", cd, cv.p);
        buf_free(&cond);
        buf_free(&cv);
        return;
    }
    if (sc == RC_INT) {     /* int -> float */
        int sb = ibits(st), f32 = fbits(dt) == 32;
        if (sb == 64)
            line("%s = W_F%s_OF_%s(%s);", cd, f32 ? "32" : "64", isgn(st) ? "S" : "U", ca);
        else
            line("%s = (%s)%s;", cd, f32 ? "float" : "double", ca);
        return;
    }
    if (dc == RC_INT) {     /* float -> int */
        int db = ibits(dt), ds = isgn(dt);
        char lo[64], hi[40], e[400];
        if (ds) {
            fpow2(hi, db - 1);
            sprintf(lo, "(-%s)", hi);
        } else {
            fpow2(hi, db);
            strcpy(lo, "0.0");
        }
        sprintf(e, "(%s >= %s && %s < %s ? (double)%s : w_fcast(%s, %s, %s, %lu, %d, \"%s\"))", ca, lo, ca, hi, ca, ca,
                lo, hi, (unsigned long)site(in->site), fbits(st), kname(dt));
        if (db == 64)
            line("%s = W_%s_OF_F(%s);", cd, ds ? "S" : "U", e);
        else
            line("%s = (%s)%s;", cd, ct(dt), e);
        return;
    }
    /* float -> float */
    if (fbits(dt) == 32 && fbits(st) == 64)
        line("%s = W_F32(%s);", cd, ca);
    else
        line("%s = %s;", cd, ca);
}

static void emit_extract(IrIns *in)
{
    U32 d = in->dst, a = in->a, dt = RT(d), at = RT(a), ft = 0;
    int conv = 0;
    Buf p;
    if (is_zero_size(dt))
        return;
    if (F->direct[a]) {
        line("memcpy(&%s, w_b%lu + %lu, %lu);", R(d), (unsigned long)(F->blob[a] - 1), (unsigned long)in->b,
             (unsigned long)ir_size(dt));
        return;
    }
    p.p = 0;
    p.n = p.cap = 0;
    buf_puts(&p, R(a));
    if (cpath(at, in->b, dt, &p, &ft, &conv)) {
        if (conv) {
            Buf c;
            c.p = 0;
            c.n = c.cap = 0;
            conv_int(&c, ft, dt, p.p);
            line("%s = %s;", R(d), c.p);
            buf_free(&c);
        } else {
            line("%s = %s;", R(d), p.p);
        }
    } else {
        line("memcpy(&%s, (unsigned char *)&%s + %lu, %lu);", R(d), R(a), (unsigned long)in->b,
             (unsigned long)ir_size(dt));
    }
    buf_free(&p);
}

static void emit_insert(IrIns *in)
{
    U32 d = in->dst, a = in->a, dt = RT(d), vt = RT(a), ft = 0;
    int conv = 0;
    Buf p;
    if (is_zero_size(vt))
        return;
    p.p = 0;
    p.n = p.cap = 0;
    buf_puts(&p, R(d));
    if (cpath(dt, in->b, vt, &p, &ft, &conv)) {
        if (conv) {
            Buf c;
            c.p = 0;
            c.n = c.cap = 0;
            conv_int(&c, vt, ft, R(a));
            line("%s = %s;", p.p, c.p);
            buf_free(&c);
        } else {
            line("%s = %s;", p.p, R(a));
        }
    } else {
        line("memcpy((unsigned char *)&%s + %lu, &%s, %lu);", R(d), (unsigned long)in->b, R(a),
             (unsigned long)ir_size(vt));
    }
    buf_free(&p);
}

static int is_blob(U32 t)
{
    U32 b = type_base(t);
    (void)ct(b);
    ensure_types();
    return G.tblob[b];
}

static const char *size_expr(U32 r)
{
    static char b[4][120];
    static int k;
    U32 t = RT(r);
    k = (k + 1) & 3;
    if (ibits(t) == 64)
        sprintf(b[k], "W_SIZE(%s)", R(r));
    else
        sprintf(b[k], "(size_t)%s", R(r));
    return b[k];
}

static void emit_elem(IrIns *in)
{
    U32 et = in->type, d = in->dst, a = in->a, at, es = ir_size(et);
    const char *cnt;
    if (!es)
        return;
    cnt = size_expr(in->b);
    if (in->op == IR_EXTRACTI && F->direct[a]) {
        line("memcpy(&%s, w_b%lu + %s * %lu, %lu);", R(d), (unsigned long)(F->blob[a] - 1), cnt,
             (unsigned long)es, (unsigned long)es);
    } else if (in->op == IR_EXTRACTI) {
        at = RT(a);
        if (!is_blob(at) && TKIND(type_base(at)) == TY_ARRAY && strcmp(ct(RT(d)), ct(et)) == 0)
            line("%s = %s.a[%s];", R(d), R(a), cnt);
        else
            line("memcpy(&%s, (unsigned char *)&%s + %s * %lu, %lu);", R(d), R(a), cnt, (unsigned long)es,
                 (unsigned long)es);
    } else {
        at = RT(d);
        if (!is_blob(at) && TKIND(type_base(at)) == TY_ARRAY && strcmp(ct(RT(a)), ct(et)) == 0)
            line("%s.a[%s] = %s;", R(d), cnt, R(a));
        else
            line("memcpy((unsigned char *)&%s + %s * %lu, &%s, %lu);", R(d), cnt, (unsigned long)es, R(a),
                 (unsigned long)es);
    }
}

static void emit_trap_ins(IrIns *in)
{
    IrSite *s = &irm.sites[in->site];
    U32 l = in->a, na = l ? IR_LIST_LEN(l) : 0, i, next = 0, start;
    const char *f = (const char *)irm.data + s->fmt, *kind = site_kind_name(s->kind);
    U32 ds = site(in->site);
    int simple = na == 0;
    if (simple) {
        /* the whole message is known now */
        Buf t;
        int nul = 0;
        t.p = 0;
        t.n = t.cap = 0;
        pf(&t, "%s: ", kind);
        start = t.n;
        for (i = 0; i < s->fmt_len; i++) {
            if (f[i] != '%') {
                if (!f[i])
                    nul = 1;
                buf_putc(&t, f[i]);
            } else if (i + 1 < s->fmt_len && f[i + 1] == '%') {
                buf_putc(&t, '%');
                i++;
            }
        }
        if (t.n - start > 500)
            t.n = start + 500;
        if (!nul && !memchr(t.p ? t.p : "", 1, t.n)) {
            if (!t.p)
                buf_puts(&t, "");
            t.p[t.n] = 0;
            if (s->kind == SITE_REQUIRES)
                line("w_trap_cs(%lu, %lu, w_cs0);", (unsigned long)ds, (unsigned long)msg(t.p));
            else
                line("w_trap(%lu, %lu);", (unsigned long)ds, (unsigned long)msg(t.p));
            buf_free(&t);
            return;
        }
        buf_free(&t);
    }
    line("w_mb_begin();");
    start = 0;
    for (i = 0; i < s->fmt_len; i++) {
        if (f[i] != '%')
            continue;
        if (i > start)
            line("w_mb_data(%lu, %lu);", (unsigned long)(s->fmt + start), (unsigned long)(i - start));
        if (i + 1 < s->fmt_len && f[i + 1] == '%') {
            line("w_mb_cstr(\"%%\");");
            i++;
        } else if (next < na) {
            U32 r = IR_LIST_AT(l, next), t = RT(r), b = type_base(t);
            switch (TKIND(b)) {
            case TY_STRING:
                line("w_mb_str(%s, %lu);", R(r), (unsigned long)ds);
                break;
            case TY_INT:
                if (isgn(t))
                    line("w_mb_s(%s);", I64V(r));
                else
                    line("w_mb_u(%s);", U64V(r));
                break;
            case TY_BOOL:
                line("w_mb_bool(%s);", R(r));
                break;
            case TY_RUNE:
                line("w_mb_rune(%s);", R(r));
                break;
            case TY_FLOAT:
                line("w_mb_f(%s, %d);", R(r), fbits(t));
                break;
            case TY_ERROR:
                line("w_mb_err(%s);", R(r));
                break;
            case TY_ENUM:
                enum_helpers(b, 1);
                line("if (w_ename%lu(%s)) w_mb_cstr(w_ename%lu(%s));", (unsigned long)b, R(r), (unsigned long)b, R(r));
                if (isgn(t))
                    line("else w_mb_s(%s);", I64V(r));
                else
                    line("else w_mb_u(%s);", U64V(r));
                break;
            default: {
                Buf tn;
                tn.p = 0;
                tn.n = tn.cap = 0;
                buf_putc(&tn, '<');
                buf_puts(&tn, type_str(t));
                buf_putc(&tn, '>');
                buf_puts(O, "    w_mb_cstr(");
                c_str(O, tn.p, tn.n);
                buf_puts(O, ");\n");
                buf_free(&tn);
            }
            }
            next++;
        }
        start = i + 1;
    }
    if (s->fmt_len > start)
        line("w_mb_data(%lu, %lu);", (unsigned long)(s->fmt + start), (unsigned long)(s->fmt_len - start));
    line("w_trap_mb(%lu, \"%s\", %s);", (unsigned long)ds, kind, s->kind == SITE_REQUIRES ? "w_cs0" : "0");
}

/* results of a call: assignments after the call; out-parameter args */
static void emit_call(IrIns *in)
{
    U32 al = in->b, rl = in->dst, na = al ? IR_LIST_LEN(al) : 0, nr = rl ? IR_LIST_LEN(rl) : 0, i;
    U32 ftype, nres;
    const char *callee;
    Buf args, pre;
    U32 rtypes[16];
    U32 ds = site(in->site);
    args.p = pre.p = 0;
    args.n = args.cap = pre.n = pre.cap = 0;
    if (in->op == IR_CALL) {
        IrFunc *g = &irm.funcs[in->a];
        ftype = g->type;
        nres = g->nres;
        callee = G.fname[in->a];
        line("if (w_deep) w_trap_stack(%lu);", (unsigned long)ds);
        if (G.fneedcs[in->a])
            line("w_cs = %lu;", (unsigned long)ds);
    } else {
        U32 fv = in->a;
        ftype = type_base(RT(fv));
        nres = LIST_LEN(TYPE(ftype)->b);
        line("if (w_deep) w_trap_stack(%lu);", (unsigned long)ds);
        line("if (%s == 0 || %s == (w_fnptr)w_poison)", R(fv), R(fv));
        line("    w_trap(%lu, %lu);", (unsigned long)ds, (unsigned long)msg("poison: call of a poison function"));
        line("w_cs = %lu;", (unsigned long)ds);
        callee = 0;
    }
    if (F->user)
        line("w_us = %lu;", (unsigned long)ds);
    for (i = 0; i < nres && i < 16; i++)
        rtypes[i] = ftype ? LIST_AT(TYPE(ftype)->b, i) : RT(IR_LIST_AT(rl, i));
    for (i = 0; i < na; i++) {
        U32 r = IR_LIST_AT(al, i);
        U32 pt = ftype ? fn_param_type(ftype, i) : RT(r);
        if (i)
            buf_puts(&args, ", ");
        buf_puts(&args, arg_expr(r, pt));
    }
    {
        Buf post;
        post.p = 0;
        post.n = post.cap = 0;
        for (i = 1; i < nres; i++) {
            U32 r = i < nr ? IR_LIST_AT(rl, i) : 0;
            if (na || i > 1)
                buf_puts(&args, ", ");
            if (r && strcmp(ct(RT(r)), ct(rtypes[i])) == 0) {
                pf(&args, "&%s", R(r));
            } else {
                const char *t = temp(ct(rtypes[i]));
                pf(&args, "&%s", t);
                if (r) {
                    char tt2[32];
                    strcpy(tt2, t);
                    pf(&post, "%lu %s\n", (unsigned long)r, tt2);
                }
            }
        }
        if (detail_slot(ftype)) {
            /* spec 10.5: the detail slot */
            if (na || nres > 1)
                buf_puts(&args, ", ");
            if (in->flags & IRI_DETAIL) {
                U32 dr = IR_LIST_AT(rl, nr - 1);
                line("memset(&%s, 0, sizeof %s);", R(dr), R(dr));
                pf(&args, "&%s", R(dr));
            } else if (in->flags & IRI_DFWD) {
                buf_puts(&args, "w_ds");
            } else {
                buf_puts(&args, "0");
            }
        }
        {
            U32 r0 = nr ? IR_LIST_AT(rl, 0) : 0;
            Buf call;
            call.p = 0;
            call.n = call.cap = 0;
            if (callee)
                pf(&call, "%s(%s)", callee, args.p ? args.p : "");
            else
                pf(&call, "((%s)%s)(%s)", fn_ptr_type(ftype), R(in->a), args.p ? args.p : "");
            if (r0 && nres && !is_zero_size(RT(r0)))
                assign_expr(r0, rtypes[0], call.p);
            else
                line("%s;", call.p);
            buf_free(&call);
        }
        /* converted out results */
        if (post.p) {
            char *p = post.p;
            while (*p) {
                unsigned long r = strtoul(p, &p, 10);
                char tn[32];
                int k = 0;
                while (*p == ' ')
                    p++;
                while (*p && *p != '\n' && k < 31)
                    tn[k++] = *p++;
                tn[k] = 0;
                if (*p == '\n')
                    p++;
                for (i = 1; i < nres; i++)
                    if (i < nr && IR_LIST_AT(rl, i) == r)
                        break;
                assign_expr((U32)r, rtypes[i < nres ? i : 0], tn);
            }
        }
        buf_free(&post);
    }
    buf_free(&args);
    buf_free(&pre);
}

static int foreign_has_struct(U32 al, U32 rl)
{
    U32 i;
    for (i = 0; al && i < IR_LIST_LEN(al); i++)
        if (ir_class(RT(IR_LIST_AT(al, i))) == RC_AGG)
            return 1;
    return rl && IR_LIST_LEN(rl) && ir_class(RT(IR_LIST_AT(rl, 0))) == RC_AGG;
}

static void emit_callf(IrIns *in)
{
    U32 al = in->b, rl = in->dst, na = al ? IR_LIST_LEN(al) : 0, nr = rl ? IR_LIST_LEN(rl) : 0, i;
    const char *nm = (const char *)irm.data + in->a;
    U32 len = in->c, k;
    Buf name, args, call;
    U32 r0 = nr ? IR_LIST_AT(rl, 0) : 0;
    for (k = 0; k < len; k++)
        if (nm[k] == ':') {
            len -= k + 1;
            nm += k + 1;
            k = 0;
        }
    name.p = args.p = call.p = 0;
    name.n = name.cap = args.n = args.cap = call.n = call.cap = 0;
    buf_putn(&name, nm, len);
    if (!name.p)
        buf_puts(&name, "");
    if (!c_lib_declared(nm, len) && nameset_add(&G.foreign, name.p)) {
        pf(&G.fwd, "extern %s %s(", r0 ? foreign_ct(RT(r0)) : "void", name.p);
        for (i = 0; i < na; i++)
            pf(&G.fwd, "%s%s", i ? ", " : "", foreign_ct(RT(IR_LIST_AT(al, i))));
        if (!na)
            buf_puts(&G.fwd, "void");
        buf_puts(&G.fwd, ");\n");
    }
    for (i = 0; i < na; i++) {
        U32 r = IR_LIST_AT(al, i), t = RT(r);
        if (i)
            buf_puts(&args, ", ");
        if (is_int(t) && ibits(t) == 64)
            pf(&args, "(%s)W_TOC64(%s)", foreign_ct(t), R(r));
        else
            buf_puts(&args, R(r));
    }
    if (c_lib_declared(nm, len) && foreign_has_struct(al, rl)) {
        /* a C library function declared by a header with a struct type
         * (div_t): called through a pointer to the W view of its type,
         * whose layout is the same (ffi.ctype.def) */
        Buf ft;
        ft.p = 0;
        ft.n = ft.cap = 0;
        pf(&ft, "(*)(");
        for (i = 0; i < na; i++)
            pf(&ft, "%s%s", i ? ", " : "", foreign_ct(RT(IR_LIST_AT(al, i))));
        if (!na)
            buf_puts(&ft, "void");
        buf_puts(&ft, ")");
        if (nameset_add(&G.foreign, name.p))
            pf(&G.fwd, "static w_fnptr volatile w_fp_%s = (w_fnptr)%s;\n", name.p, name.p);
        pf(&call, "((%s %s)w_fp_%s)(%s)", r0 ? foreign_ct(RT(r0)) : "void", ft.p, name.p,
           args.p ? args.p : "");
        buf_free(&ft);
    } else
        pf(&call, "%s(%s)", name.p, args.p ? args.p : "");
    if (r0 && !is_int(RT(r0)) && !is_float(RT(r0)) && TKIND(type_base(RT(r0))) != TY_RAWPTR) {
        line("%s = %s;", R(r0), call.p);
    } else if (r0) {
        U32 t = RT(r0);
        if (is_int(t) && ibits(t) == 64)
            line("%s = W_OFC_%s64(%s);", R(r0), isgn(t) ? "S" : "U", call.p);
        else
            line("%s = (%s)%s;", R(r0), ct(t), call.p);
    } else {
        line("%s;", call.p);
    }
    buf_free(&name);
    buf_free(&args);
    buf_free(&call);
}

static U32 lat(U32 l, U32 i)
{
    return l && i < IR_LIST_LEN(l) ? IR_LIST_AT(l, i) : 0;
}

static void emit_intrin(IrIns *in)
{
    U32 al = in->b, rl = in->dst, ty = in->type;
    U32 a0 = lat(al, 0), a1 = lat(al, 1), a2 = lat(al, 2), a3 = lat(al, 3), r0 = lat(rl, 0), r1 = lat(rl, 1);
    U32 ds = site(in->site);
    switch (in->a) {
    case IN_RAW_OFFSET:
        line("%s = w_bitsptr(W_ADDW_U(w_ptrbits(%s), %s));", R(r0), R(a0), U64V(a1));
        break;
    case IN_RAW_DIFF:
        line("%s = W_U2S(W_SUBW_U(w_ptrbits(%s), w_ptrbits(%s)));", R(r0), R(a0), R(a1));
        break;
    case IN_RAW_LOAD:
        if (r0 && ir_size(ty))
            line("memcpy(&%s, %s, %lu);", R(r0), R(a0), (unsigned long)ir_size(ty));
        break;
    case IN_RAW_STORE:
        if (ir_size(ty))
            line("memcpy(%s, &%s, %lu);", R(a0), R(a1), (unsigned long)ir_size(ty));
        break;
    case IN_RAW_COPY:
        line("w_raw_copy(%s, %s, %s, %lu);", R(a0), R(a1), I64V(a2), (unsigned long)ds);
        break;
    case IN_RAW_FILL:
        line("w_raw_fill(%s, (w_u8)%s, %s, %lu);", R(a0), R(a1), I64V(a2), (unsigned long)ds);
        break;
    case IN_RAW_INIT_HEADER:
        line("w_wr32((unsigned char *)%s, %s);", R(a0), R(a1));
        line("w_wr32((unsigned char *)%s + 4, %s);", R(a0), R(a2));
        line("w_wr64((unsigned char *)%s + 8, %s);", R(a0), U64V(a3));
        break;
    case IN_RAW_HEADER_GEN:
        line("%s = w_rd32((unsigned char *)%s);", R(r0), R(a0));
        break;
    case IN_RAW_HEADER_FLAGS:
        line("%s = w_rd32((unsigned char *)%s + 4);", R(r0), R(a0));
        break;
    case IN_RAW_HEADER_SIZE:
        line("%s = W_U2S(w_rd64((unsigned char *)%s + 8));", R(r0), R(a0));
        break;
    case IN_RAW_BUMP_GEN:
        if (r0)
            line("%s = w_bump_gen(%s);", R(r0), R(a0));
        else
            line("(void)w_bump_gen(%s);", R(a0));
        break;
    case IN_RAW_MAKE_PTR: case IN_RAW_MAKE_SLICE: case IN_RAW_MAKE_STRING: {
        const char *t = temp("w_ref");
        line("%s = w_make_ref(%s, %lu);", t, R(a0), (unsigned long)ds);
        if (r0) {
            line("%s.addr = %s.addr;", R(r0), t);
            line("%s.gen = %s.gen;", R(r0), t);
            line("%s.hoff = %s.hoff;", R(r0), t);
            if (in->a != IN_RAW_MAKE_PTR)
                line("%s.len = %s;", R(r0), U64V(a1));
        }
        break;
    }
    case IN_RAW_BLOCK_OF:
        line("W_CHKGEN(%s, %lu);", R(a0), (unsigned long)ds);
        if (r0) {
            line("%s.addr = %s.addr;", R(r0), R(a0));
            line("%s.header = %s.addr - %s.hoff;", R(r0), R(a0), R(a0));
            line("%s.size = W_KS(%lu);", R(r0), (unsigned long)ir_size(ty));
        }
        break;
    case IN_RAW_SLICE_BLOCK: case IN_RAW_STRING_BLOCK: {
        U32 es = in->a == IN_RAW_STRING_BLOCK ? 1 : ir_size(ty);
        if (in->a == IN_RAW_SLICE_BLOCK)
            line("if (!W_ISZ(%s.len)) W_CHKGEN(%s, %lu);", R(a0), R(a0), (unsigned long)ds);
        if (r0) {
            line("%s.addr = %s.addr;", R(r0), R(a0));
            line("%s.header = w_raw_header(%s.addr, %s.hoff);", R(r0), R(a0), R(a0));
            line("%s.size = W_U2S(W_MULW_U(%s.len, W_KU(%lu)));", R(r0), R(a0), (unsigned long)es);
        }
        break;
    }
    case IN_TYPE_NAME:
        line("%s = w_type_name(%s);", R(r0), R(a0));
        break;
    case IN_ERROR_NAME:
        line("%s = w_error_name(%s, 0);", R(r0), R(a0));
        break;
    case IN_ERROR_MESSAGE:
        line("%s = w_error_name(%s, 1);", R(r0), R(a0));
        break;
    case IN_UTF8_DECODE: {
        const char *p0 = r0 ? 0 : temp("w_u32"), *p1 = r1 ? 0 : temp("w_i64");
        char b0[32], b1[32];
        sprintf(b0, "&%s", r0 ? R(r0) : p0);
        sprintf(b1, "&%s", r1 ? R(r1) : p1);
        line("w_utf8_decode(%s, %s, %lu, %s, %s);", R(a0), I64V(a1), (unsigned long)ds, b0, b1);
        break;
    }
    case IN_FMT_F64:
        if (r0)
            line("%s = w_fmt_f64(%s, %s, %lu);", R(r0), R(a0), R(a1), (unsigned long)ds);
        else
            line("(void)w_fmt_f64(%s, %s, %lu);", R(a0), R(a1), (unsigned long)ds);
        break;
    default:
        line("w_trap_internal(\"unknown intrinsic\");");
    }
}

/* ---- constants ---- */

static U32 blob_c(U32 bi)
{
    grow_u32(&G.blobid, &G.capblob, irm.nblobs + 1);
    G.blobid[bi] = 1;
    return bi;
}

/* value of a scalar blob without relocations */
static U64 blob_u64(U32 bi, U32 size)
{
    IrBlob *b = &irm.blobs[bi];
    const U8 *p = irm.blobdata + b->off;
    unsigned long lo = 0, hi = 0;
    U32 i;
    for (i = 0; i < size && i < 4; i++)
        lo |= (unsigned long)p[i] << (8 * i);
    for (i = 4; i < size && i < 8; i++)
        hi |= (unsigned long)p[i] << (8 * (i - 4));
    return u64_make(hi, lo);
}

static void emit_konst_blob(U32 d, U32 bi)
{
    U32 dt = RT(d);
    IrBlob *b = &irm.blobs[bi];
    int c = ir_class(dt);
    if (is_zero_size(dt))
        return;
    if (c == RC_INT && !b->nrelocs) {
        U64 v = blob_u64(bi, ir_size(dt));
        Buf k;
        k.p = 0;
        k.n = k.cap = 0;
        kint(&k, dt, v);
        line("%s = %s;", R(d), k.p);
        buf_free(&k);
        return;
    }
    if (c == RC_FLOAT && !b->nrelocs) {
        U64 v = blob_u64(bi, ir_size(dt));
        Buf k;
        double x;
        k.p = 0;
        k.n = k.cap = 0;
        if (ir_size(dt) == 4) {
            float fl;
            unsigned char t[4];
            unsigned long lo = u64lo(v);
            int i;
            for (i = 0; i < 4; i++)
                t[i] = (unsigned char)((lo >> (8 * i)) & 0xFF);
            memcpy(&fl, t, 4);
            x = fl;
            kflt(&k, x, v);
        } else {
            x = dbl_of_bits(v);
            kflt(&k, x, v);
        }
        line("%s = %s;", R(d), k.p);
        buf_free(&k);
        return;
    }
    if (c != RC_AGG && b->nrelocs == 1 && irm.relocs[b->reloc0].at == 0) {
        IrReloc *r = &irm.relocs[b->reloc0];
        if (r->kind == RELOC_FN) {
            line("%s = (w_fnptr)%s;", R(d), G.fname[r->target]);
            return;
        }
        if (r->kind == RELOC_POISON_FN) {
            line("%s = (w_fnptr)w_poison;", R(d));
            return;
        }
    }
    blob_c(bi);
    line("memcpy(&%s, w_b%lu, %lu);", R(d), (unsigned long)bi, (unsigned long)ir_size(dt));
}

static void emit_const(IrIns *in)
{
    U32 d = in->dst, dt = RT(d);
    U64 v = irm.consts[in->a];
    Buf k;
    if (is_zero_size(dt))
        return;
    k.p = 0;
    k.n = k.cap = 0;
    if (is_float(dt)) {
        double x = dbl_of_bits(v);
        if (fbits(dt) == 32)
            x = f32_round(x);
        if (x != x)
            kflt(&k, x, v);
        else
            kflt(&k, x, v);
    } else {
        int bits = ibits(dt);
        if (bits < 64 && tkind(dt) != TY_RAWPTR && tkind(dt) != TY_FN && tkind(dt) != TY_BOOL) {
            /* normalise (wnorm) */
            unsigned long lo = u64lo(v), m = bits == 32 ? 0xFFFFFFFFUL : (1UL << bits) - 1;
            lo &= m;
            v = u64_make(0, lo);
        }
        kint(&k, dt, v);
    }
    line("%s = %s;", R(d), k.p);
    buf_free(&k);
}

static void emit_zero(U32 d)
{
    U32 dt = RT(d);
    if (is_zero_size(dt))
        return;
    if (ir_class(dt) != RC_AGG) {
        Buf k;
        k.p = 0;
        k.n = k.cap = 0;
        if (is_float(dt))
            buf_puts(&k, "0.0");
        else
            kint(&k, dt, U64_ZERO);
        line("%s = %s;", R(d), k.p);
        buf_free(&k);
    } else if (ir_zero_is_bytes(dt)) {
        line("memset(&%s, 0, sizeof %s);", R(d), R(d));
    } else {
        emit_konst_blob(d, ir_zero_blob(dt));
    }
}

static void emit_mov(IrIns *in)
{
    U32 d = in->dst, a = in->a, dt = RT(d), st = RT(a);
    if (is_zero_size(dt) || d == a)
        return;
    if (strcmp(ct(st), ct(dt)) == 0)
        line("%s = %s;", R(d), R(a));
    else if (is_int(st) && is_int(dt)) {
        Buf b;
        b.p = 0;
        b.n = b.cap = 0;
        conv_int(&b, st, dt, R(a));
        line("%s = %s;", R(d), b.p);
        buf_free(&b);
    } else
        line("memcpy(&%s, &%s, %lu);", R(d), R(a),
             (unsigned long)(ir_size(st) < ir_size(dt) ? ir_size(st) : ir_size(dt)));
}

static void goto_block(U32 b)
{
    if (b != F->next) {
        line("goto b%lu;", (unsigned long)b);
        F->label[b] = 2;
    }
}

static void emit_ret(IrIns *in)
{
    U32 l = in->a, n = l ? IR_LIST_LEN(l) : 0, i, nres = F->fn->nres;
    U32 rl = F->fn->type ? TYPE(F->fn->type)->b : 0;
    if (F->user && F->calls)
        line("w_us = w_us0;");
    for (i = 1; i < n && i < nres; i++) {
        U32 r = IR_LIST_AT(l, i), want = rl ? LIST_AT(rl, i) : RT(r);
        if (is_zero_size(want))
            continue;
        line("*w_o%lu = %s;", (unsigned long)(i + 1), arg_expr(r, want));
        if (i + 1 < 32)
            F->oused |= (U32)1 << (i + 1);
    }
    if (nres && n) {
        U32 r = IR_LIST_AT(l, 0), want = rl ? LIST_AT(rl, 0) : RT(r);
        line("return %s;", arg_expr(r, want));
    } else if (nres) {
        line("return 0;");
    } else {
        line("return;");
    }
}

static void emit_ins_1(IrIns *in);
static int gen_kill(const IrIns *in);

static void emit_ins(IrIns *in)
{
    emit_ins_1(in);
    if (F->gw && gen_kill(in))
        memset(F->gcur, 0, F->gw * sizeof(U32));
}

static void emit_ins_1(IrIns *in)
{
    switch (in->op) {
    case IR_NOP:
        break;
    case IR_CONST:
        emit_const(in);
        break;
    case IR_BLOB:
        if (!F->direct[in->dst])
            emit_konst_blob(in->dst, in->a);
        break;
    case IR_STR:
        line("W_STR(%s, %lu, %lu);", R(in->dst), (unsigned long)in->a, (unsigned long)in->b);
        break;
    case IR_ZERO:
        emit_zero(in->dst);
        break;
    case IR_FUNC:
        line("%s = (w_fnptr)%s;", R(in->dst), G.fname[in->a]);
        break;
    case IR_MOV:
        emit_mov(in);
        break;
    case IR_ADD: case IR_SUB: case IR_MUL: case IR_DIV: case IR_REM: case IR_NEG:
    case IR_ADDW: case IR_SUBW: case IR_MULW: case IR_AND: case IR_OR: case IR_XOR:
    case IR_SHL: case IR_SHR: case IR_NOT: case IR_LNOT: case IR_ABS: case IR_MIN: case IR_MAX:
        emit_arith(in);
        break;
    case IR_ADDC: case IR_SUBC: case IR_MULC: {
        const char *k = in->op == IR_ADDC ? "ADD" : in->op == IR_SUBC ? "SUB" : "MUL";
        line("%s = !W_CK_%s_%s(%s, %s, %s);", R(in->c), k, ck_name(in->type), R(in->dst), R(in->a), R(in->b));
        break;
    }
    case IR_EQ: case IR_NE: case IR_LT: case IR_LE: case IR_GT: case IR_GE:
        emit_cmp(in);
        break;
    case IR_CAST: case IR_TRUNC: case IR_BITCAST:
        emit_conv(in);
        break;
    case IR_EXTRACT:
        emit_extract(in);
        break;
    case IR_INSERT:
        emit_insert(in);
        break;
    case IR_EXTRACTI: case IR_INSERTI:
        emit_elem(in);
        break;
    case IR_CHKGEN: {
        U32 k = F->gw && in->a ? F->gkey[in->a] : 0;
        if (k) {
            U32 bit = (U32)1 << ((k - 1) % 32);
            if (F->gcur[(k - 1) / 32] & bit)
                break;      /* passed on every path, nothing in between (opt.check.dominated) */
            F->gcur[(k - 1) / 32] |= bit;
        }
        line("W_CHKGEN(%s, %lu);", R(in->a), (unsigned long)site(in->site));
        break;
    }
    case IR_LOAD: {
        U32 dt = RT(in->dst);
        if (!is_zero_size(dt))
            line("memcpy(&%s, %s.addr + %lu, %lu);", R(in->dst), R(in->a), (unsigned long)in->b,
                 (unsigned long)ir_size(dt));
        break;
    }
    case IR_STORE: {
        U32 sz = ir_size(in->type);
        if (!sz)
            break;
        if (!in->c)
            line("memset(%s.addr + %lu, 0, %lu);", R(in->a), (unsigned long)in->b, (unsigned long)sz);
        else
            line("memcpy(%s.addr + %lu, &%s, %lu);", R(in->a), (unsigned long)in->b, R(in->c), (unsigned long)sz);
        break;
    }
    case IR_REFOFF:
        line("%s.addr = %s.addr + %lu;", R(in->dst), R(in->a), (unsigned long)in->b);
        line("%s.gen = %s.gen;", R(in->dst), R(in->a));
        line("%s.hoff = %s.hoff + %luU;", R(in->dst), R(in->a), (unsigned long)in->b);
        break;
    case IR_REFIDX: {
        U32 es = ir_size(TYPE(type_base(RT(in->dst)))->a);
        F->need_sz = 1;
        line("w_sz = %s * %lu;", size_expr(in->b), (unsigned long)es);
        line("%s.addr = %s.addr + w_sz;", R(in->dst), R(in->a));
        line("%s.gen = %s.gen;", R(in->dst), R(in->a));
        line("%s.hoff = %s.hoff + (w_u32)w_sz;", R(in->dst), R(in->a));
        break;
    }
    case IR_SUBSLICE: {
        U32 db = type_base(RT(in->dst)), es = TKIND(db) == TY_STRING ? 1 : ir_size(TYPE(db)->a);
        F->need_sz = 1;
        line("w_sz = %s * %lu;", size_expr(in->b), (unsigned long)es);
        line("%s.addr = W_PADD(%s.addr, w_sz);", R(in->dst), R(in->a));
        line("%s.gen = %s.gen;", R(in->dst), R(in->a));
        line("%s.hoff = %s.hoff + (w_u32)w_sz;", R(in->dst), R(in->a));
        line("%s.len = W_S2U(W_SUBW_S(%s, %s));", R(in->dst), I64V(in->c), I64V(in->b));
        break;
    }
    case IR_FRAMEREF:
        line("%s.addr = w_fbox + %lu;", R(in->dst), (unsigned long)in->a);
        line("%s.gen = w_fgen;", R(in->dst));
        line("%s.hoff = (w_u32)(w_fbox + %lu - w_fhdr);", R(in->dst), (unsigned long)in->a);
        break;
    case IR_MKANY:
        line("%s.addr = %s.addr;", R(in->dst), R(in->a));
        line("%s.gen = %s.gen;", R(in->dst), R(in->a));
        line("%s.hoff = %s.hoff;", R(in->dst), R(in->a));
        line("%s.tid = %luU;", R(in->dst), (unsigned long)in->b);
        line("%s.pad = 0;", R(in->dst));
        break;
    case IR_CHKBOUNDS:
        line("if (!W_LT_U(%s, %s))", U64V(in->a), U64V(in->b));
        line("    w_trap2(%lu, %lu, %s, %s);", (unsigned long)site(in->site),
             (unsigned long)msg("bounds: index \001 out of range for length \001"), I64V(in->a), I64V(in->b));
        break;
    case IR_CHKSLICE: {
        char lo[160], hi[160], n[160];
        strcpy(lo, I64V(in->a));
        strcpy(hi, I64V(in->b));
        strcpy(n, I64V(in->c));
        line("if (W_ISNEG(%s) || W_LT_S(%s, %s) || W_LT_S(%s, %s))", lo, hi, lo, n, hi);
        line("    w_trap3(%lu, %lu, %s, %s, %s);", (unsigned long)site(in->site),
             (unsigned long)msg("bounds: slice \001..\001 out of range for length \001"), lo, hi, n);
        break;
    }
    case IR_CHKSTRB: {
        char iv[160];
        strcpy(iv, U64V(in->b));
        line("if (W_LT_U(%s, %s.len)) {", iv, R(in->a));
        line("    W_CHKGEN(%s, %lu);", R(in->a), (unsigned long)site(in->site));
        line("    if ((%s.addr[W_SIZE(%s)] & 0xC0) == 0x80)", R(in->a), iv);
        line("        w_trap_strb(%lu, %s);", (unsigned long)site(in->site), iv);
        line("}");
        break;
    }
    case IR_CHK: {
        int sk = irm.sites[in->site].kind;
        const char *m = sk == SITE_ASSERT ? "assertion failed"
                      : sk == SITE_AUDIT ? "audit failed"
                      : sk == SITE_REQUIRES ? "precondition failed"
                      : sk == SITE_ENSURES ? "postcondition failed"
                      : sk == SITE_UNWRAP ? "unwrap of none"
                      : sk == SITE_PLACEHOLDER ? "return with _ and an ok error"
                      : "check failed";
        char t[200];
        trap_msg(t, site_kind_name(sk), m);
        line("if (!%s)", R(in->a));
        if (sk == SITE_REQUIRES)
            line("    w_trap_cs(%lu, %lu, w_cs0);", (unsigned long)site(in->site), (unsigned long)msg(t));
        else
            line("    w_trap(%lu, %lu);", (unsigned long)site(in->site), (unsigned long)msg(t));
        break;
    }
    case IR_CHKTID:
        line("if (%s.tid != %luU)", R(in->a), (unsigned long)in->b);
        line("    w_trap_tid(%lu, %s.tid, %luU);", (unsigned long)site(in->site), R(in->a), (unsigned long)in->b);
        break;
    case IR_TRAP:
        emit_trap_ins(in);
        break;
    case IR_CALL: case IR_CALLI:
        emit_call(in);
        break;
    case IR_CALLF:
        emit_callf(in);
        break;
    case IR_INTRIN:
        emit_intrin(in);
        break;
    case IR_DSTORE:
        line("if (w_ds)");
        line("    *w_ds = %s;", arg_expr(in->a, in->type));
        break;
    case IR_FRAME_ENTER:
        line("w_fbox = w_frame_enter(%luU, &w_fhdr, &w_fgen, w_cs0);", (unsigned long)in->a);
        break;
    case IR_FRAME_EXIT:
        line("w_frame_exit(w_fbox, w_fhdr);");
        break;
    case IR_ZONE_BEGIN:
        line("w_zone_begin(%luU, %luU);", (unsigned long)in->a, (unsigned long)in->b);
        break;
    case IR_ZONE_END:
        line("w_zone_end();");
        break;
    case IR_COUNT:
        if (in->c)
            line("w_count(%luU, %luU, %s);", (unsigned long)in->a, (unsigned long)in->b, I64V(in->c));
        else
            line("w_count(%luU, %luU, W_KS(1));", (unsigned long)in->a, (unsigned long)in->b);
        break;
    case IR_JMP:
        goto_block(in->a);
        break;
    case IR_BR:
        if (in->b == F->next) {
            line("if (!%s) goto b%lu;", R(in->a), (unsigned long)in->c);
            F->label[in->c] = 2;
        } else if (in->c == F->next) {
            line("if (%s) goto b%lu;", R(in->a), (unsigned long)in->b);
            F->label[in->b] = 2;
        } else {
            line("if (%s) goto b%lu;", R(in->a), (unsigned long)in->b);
            line("goto b%lu;", (unsigned long)in->c);
            F->label[in->b] = 2;
            F->label[in->c] = 2;
        }
        break;
    case IR_SWITCH: {
        U32 l = in->b, np = l ? IR_LIST_LEN(l) / 2 : 0, k, st = RT(in->a);
        if (ibits(st) < 64 && is_int(st)) {
            line("switch (%s) {", R(in->a));
            for (k = 0; k < np; k++) {
                Buf c;
                U64 v = irm.consts[IR_LIST_AT(l, 2 * k)];
                unsigned long lo = u64lo(v), m = ibits(st) == 32 ? 0xFFFFFFFFUL : (1UL << ibits(st)) - 1;
                c.p = 0;
                c.n = c.cap = 0;
                kint(&c, st, u64_make(0, lo & m));
                line("case %s: goto b%lu;", c.p, (unsigned long)IR_LIST_AT(l, 2 * k + 1));
                F->label[IR_LIST_AT(l, 2 * k + 1)] = 2;
                buf_free(&c);
            }
            line("default: goto b%lu;", (unsigned long)in->c);
            F->label[in->c] = 2;
            line("}");
        } else {
            for (k = 0; k < np; k++) {
                Buf c;
                c.p = 0;
                c.n = c.cap = 0;
                kint(&c, st, irm.consts[IR_LIST_AT(l, 2 * k)]);
                line("if (W_EQ(%s, %s)) goto b%lu;", R(in->a), c.p, (unsigned long)IR_LIST_AT(l, 2 * k + 1));
                F->label[IR_LIST_AT(l, 2 * k + 1)] = 2;
                buf_free(&c);
            }
            goto_block(in->c);
        }
        break;
    }
    case IR_RET:
        emit_ret(in);
        break;
    case IR_UNREACHABLE: {
        IrFunc *fn = F->fn;
        Buf t;
        t.p = 0;
        t.n = t.cap = 0;
        buf_puts(&t, "reached unreachable code in ");
        buf_putn(&t, (const char *)irm.data + fn->name, fn->name_len);
        buf_puts(O, "    w_trap_internal(");
        c_str(O, t.p, t.n);
        buf_puts(O, ");\n");
        buf_free(&t);
        break;
    }
    default:
        line("w_trap_internal(\"unknown instruction\");");
    }
}

/* marks register uses of in */
static void uses(IrIns *in)
{
    U32 l, i, n;
#define RD(x) do { if (x) { F->rd[x] = 1; F->nrd[x]++; } } while (0)
#define WR(x) do { if (x) { F->wr[x] = 1; F->nwr[x]++; } } while (0)
    switch (in->op) {
    case IR_CONST: case IR_BLOB: case IR_STR: case IR_ZERO: case IR_FUNC: case IR_FRAMEREF:
        WR(in->dst);
        if (in->op == IR_BLOB && in->dst)
            F->blob[in->dst] = in->a + 1;
        break;
    case IR_MOV: case IR_NEG: case IR_NOT: case IR_LNOT: case IR_ABS: case IR_CAST: case IR_TRUNC:
    case IR_BITCAST: case IR_EXTRACT: case IR_LOAD: case IR_REFOFF: case IR_MKANY:
        WR(in->dst);
        RD(in->a);
        if (in->op == IR_EXTRACT && in->a)
            F->nxs[in->a]++;
        break;
    case IR_ADD: case IR_SUB: case IR_MUL: case IR_DIV: case IR_REM: case IR_ADDW: case IR_SUBW:
    case IR_MULW: case IR_AND: case IR_OR: case IR_XOR: case IR_SHL: case IR_SHR: case IR_MIN: case IR_MAX:
    case IR_EQ: case IR_NE: case IR_LT: case IR_LE: case IR_GT: case IR_GE: case IR_REFIDX: case IR_EXTRACTI:
        WR(in->dst);
        RD(in->a);
        RD(in->b);
        if (in->op == IR_EXTRACTI && in->a)
            F->nxs[in->a]++;
        break;
    case IR_ADDC: case IR_SUBC: case IR_MULC:
        WR(in->dst);
        WR(in->c);
        RD(in->a);
        RD(in->b);
        break;
    case IR_INSERT:
        WR(in->dst);
        RD(in->dst);
        RD(in->a);
        break;
    case IR_INSERTI:
        WR(in->dst);
        RD(in->dst);
        RD(in->a);
        RD(in->b);
        break;
    case IR_SUBSLICE:
        WR(in->dst);
        RD(in->a);
        RD(in->b);
        RD(in->c);
        break;
    case IR_STORE: case IR_CHKSLICE:
        RD(in->a);
        RD(in->c);
        if (in->op == IR_CHKSLICE)
            RD(in->b);
        break;
    case IR_CHKGEN: case IR_CHK: case IR_CHKTID: case IR_BR: case IR_SWITCH:
        RD(in->a);
        break;
    case IR_CHKBOUNDS: case IR_CHKSTRB:
        RD(in->a);
        RD(in->b);
        break;
    case IR_COUNT:
        RD(in->c);
        break;
    case IR_DSTORE:
        RD(in->a);
        break;
    case IR_TRAP: case IR_RET:
        l = in->a;
        n = l ? IR_LIST_LEN(l) : 0;
        for (i = 0; i < n; i++)
            RD(IR_LIST_AT(l, i));
        break;
    case IR_CALL: case IR_CALLI: case IR_CALLF: case IR_INTRIN:
        if (in->op == IR_CALLI)
            RD(in->a);
        l = in->b;
        n = l ? IR_LIST_LEN(l) : 0;
        for (i = 0; i < n; i++)
            RD(IR_LIST_AT(l, i));
        l = in->dst;
        n = l ? IR_LIST_LEN(l) : 0;
        for (i = 0; i < n; i++)
            WR(IR_LIST_AT(l, i));
        if (in->op == IR_CALL || in->op == IR_CALLI)
            F->calls = 1;
        break;
    default:
        break;
    }
#undef RD
#undef WR
}

static int is_user_fn(U32 f)
{
    U32 fu = irm.funcs[f].func;
    return opt->test && fu && !prog.mods[prog.funcs[fu].module].is_std && !(irm.funcs[f].flags & IRF_THUNK);
}

/* ---- redundant generation checks (spec 7.13 opt.check.dominated) ----
 *
 * A generation check of a reference is left out when, on every path to it,
 * a check of a reference with the same header and generation has passed
 * and nothing that can change a generation came between: a call that may
 * free (G.mayfree), a call through a function value, a foreign call, a raw
 * memory intrinsic, or a frame exit.  References with the same header and
 * generation are found syntactically: a *key* is a register whose value is
 * fixed for the whole call (a parameter that is never written, or a
 * register written once, in the entry block, which no jump re-enters), and
 * a register all of whose writes derive it from a key (MOV, REFOFF, REFIDX,
 * SUBSLICE, MKANY keep the header and the generation) has that key. */

static int intrin_may_free(U32 k)
{
    return k == IN_RAW_STORE || k == IN_RAW_COPY || k == IN_RAW_FILL || k == IN_RAW_INIT_HEADER ||
           k == IN_RAW_BUMP_GEN;
}

/* G.mayfree for every reached function (a fixed point over the calls) */
static void compute_mayfree(void)
{
    U32 w, b, i;
    int changed = 1;
    ensure_funcs();
    G.mayfree = (U8 *)xrealloc(G.mayfree, G.capf);
    G.nmayfree = G.capf;
    memset(G.mayfree, 0, G.capf);
    while (changed) {
        changed = 0;
        for (w = 0; w < G.nwork; w++) {
            U32 f = G.work[w];
            IrFunc *fn = &irm.funcs[f];
            if (G.mayfree[f])
                continue;
            for (b = 0; b < fn->nblocks && !G.mayfree[f]; b++) {
                IrBlock *bl = &irm.blocks[fn->block0 + b];
                for (i = 0; i < bl->n; i++) {
                    IrIns *in = &irm.ins[bl->first + i];
                    if (in->op == IR_CALLI || in->op == IR_CALLF ||
                        (in->op == IR_INTRIN && intrin_may_free(in->a)) ||
                        (in->op == IR_CALL && (in->a >= G.nmayfree || G.mayfree[in->a] || !G.fstate[in->a]))) {
                        G.mayfree[f] = 1;
                        changed = 1;
                        break;
                    }
                }
            }
        }
    }
}

/* does in end the validity of every passed generation check? */
static int gen_kill(const IrIns *in)
{
    switch (in->op) {
    case IR_CALL: return in->a >= G.nmayfree || G.mayfree[in->a];
    case IR_CALLI: case IR_CALLF: case IR_FRAME_EXIT: return 1;
    case IR_INTRIN: return intrin_may_free(in->a);
    default: return 0;
    }
}

static int is_derive(const IrIns *in)
{
    return in->op == IR_MOV || in->op == IR_REFOFF || in->op == IR_REFIDX || in->op == IR_SUBSLICE ||
           in->op == IR_MKANY;
}

static void gen_analyse(FnCtx *c)
{
    IrFunc *fn = c->fn;
    U32 nregs = fn->nregs, nb = fn->nblocks, b, i, r, k, *src, *ndw, *ew, *work;
    int entry_target = 0, changed;
    src = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    ndw = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    ew = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    memset(src, 0, (nregs + 1) * sizeof(U32));
    memset(ndw, 0, (nregs + 1) * sizeof(U32));
    memset(ew, 0, (nregs + 1) * sizeof(U32));
    c->gkey = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    memset(c->gkey, 0, (nregs + 1) * sizeof(U32));
    /* derivations; writes in the entry block; jumps to the entry block */
    for (b = 0; b < nb; b++) {
        IrBlock *bl = &irm.blocks[fn->block0 + b];
        for (i = 0; i < bl->n; i++) {
            IrIns *in = &irm.ins[bl->first + i];
            if (is_derive(in) && in->dst && in->a) {
                if (ndw[in->dst]++ == 0)
                    src[in->dst] = in->a;
                else if (src[in->dst] != in->a)
                    src[in->dst] = U32_MAX;
            }
            if (b == 0 && in->dst && in->op != IR_CALL && in->op != IR_CALLI && in->op != IR_CALLF &&
                in->op != IR_INTRIN)
                ew[in->dst]++;
            if ((in->op == IR_JMP && in->a == 0) || (in->op == IR_BR && (in->b == 0 || in->c == 0)) ||
                (in->op == IR_SWITCH && in->c == 0))
                entry_target = 1;
            if (in->op == IR_SWITCH) {
                U32 l = in->b, np = l ? IR_LIST_LEN(l) / 2 : 0;
                for (k = 0; k < np; k++)
                    if (IR_LIST_AT(l, 2 * k + 1) == 0)
                        entry_target = 1;
            }
        }
    }
    /* keys of the registers that are checked */
    c->ngkeys = 0;
    for (b = 0; b < nb && !entry_target; b++) {
        IrBlock *bl = &irm.blocks[fn->block0 + b];
        for (i = 0; i < bl->n; i++) {
            IrIns *in = &irm.ins[bl->first + i];
            U32 x, depth = 0, root = 0;
            if (in->op != IR_CHKGEN || !in->a || c->gkey[in->a])
                continue;
            for (x = in->a; x && depth < 64; depth++) {
                if (x <= fn->nparams && c->nwr[x] == 0) {
                    root = x;
                    break;
                }
                if (c->nwr[x] && ndw[x] == c->nwr[x] && src[x] != U32_MAX) {
                    x = src[x];
                    continue;
                }
                if (c->nwr[x] == 1 && ew[x] == 1)
                    root = x;
                break;
            }
            if (root)
                c->gkey[in->a] = root + 1;   /* the root for now; numbered below */
        }
    }
    /* number the distinct roots */
    {
        U32 *num = (U32 *)xmalloc((nregs + 2) * sizeof(U32));
        memset(num, 0, (nregs + 2) * sizeof(U32));
        for (r = 1; r <= nregs; r++)
            if (c->gkey[r]) {
                U32 root = c->gkey[r] - 1;
                if (!num[root])
                    num[root] = ++c->ngkeys;
                c->gkey[r] = num[root];
            }
        free(num);
    }
    c->gw = (c->ngkeys + 31) / 32;
    if (c->gw == 0) {
        free(src);
        free(ndw);
        free(ew);
        return;
    }
    c->gin = (U32 *)xmalloc((size_t)nb * c->gw * sizeof(U32));
    c->gcur = (U32 *)xmalloc(c->gw * sizeof(U32));
    work = (U32 *)xmalloc((size_t)nb * c->gw * sizeof(U32));   /* out sets */
    for (i = 0; i < nb * c->gw; i++) {
        c->gin[i] = 0xFFFFFFFFUL;
        work[i] = 0xFFFFFFFFUL;
    }
    for (i = 0; i < c->gw; i++)
        c->gin[i] = 0;
    /* forward "must" dataflow: in[b] = intersection of out[p]; iterate */
    changed = 1;
    while (changed) {
        changed = 0;
        for (b = 0; b < nb; b++) {
            IrBlock *bl = &irm.blocks[fn->block0 + b];
            U32 *in_b = c->gin + (size_t)b * c->gw, *out = work + (size_t)b * c->gw, w;
            for (w = 0; w < c->gw; w++)
                c->gcur[w] = in_b[w];
            for (i = 0; i < bl->n; i++) {
                IrIns *in = &irm.ins[bl->first + i];
                if (gen_kill(in))
                    for (w = 0; w < c->gw; w++)
                        c->gcur[w] = 0;
                else if (in->op == IR_CHKGEN && in->a && c->gkey[in->a])
                    c->gcur[(c->gkey[in->a] - 1) / 32] |= (U32)1 << ((c->gkey[in->a] - 1) % 32);
            }
            for (w = 0; w < c->gw; w++)
                if (out[w] != c->gcur[w]) {
                    out[w] = c->gcur[w];
                    changed = 1;
                }
            /* propagate to the successors */
            if (bl->n) {
                IrIns *t = &irm.ins[bl->first + bl->n - 1];
                U32 ts[3], nt = 0, j;
                if (t->op == IR_JMP)
                    ts[nt++] = t->a;
                else if (t->op == IR_BR) {
                    ts[nt++] = t->b;
                    ts[nt++] = t->c;
                }
                for (j = 0; j < nt; j++)
                    if (ts[j] != 0 && ts[j] < nb)
                        for (w = 0; w < c->gw; w++) {
                            U32 v = c->gin[(size_t)ts[j] * c->gw + w] & out[w];
                            if (v != c->gin[(size_t)ts[j] * c->gw + w]) {
                                c->gin[(size_t)ts[j] * c->gw + w] = v;
                                changed = 1;
                            }
                        }
                if (t->op == IR_SWITCH) {
                    U32 l = t->b, np = l ? IR_LIST_LEN(l) / 2 : 0;
                    for (j = 0; j <= np; j++) {
                        U32 tb = j < np ? IR_LIST_AT(l, 2 * j + 1) : t->c;
                        if (tb != 0 && tb < nb)
                            for (w = 0; w < c->gw; w++) {
                                U32 v = c->gin[(size_t)tb * c->gw + w] & out[w];
                                if (v != c->gin[(size_t)tb * c->gw + w]) {
                                    c->gin[(size_t)tb * c->gw + w] = v;
                                    changed = 1;
                                }
                            }
                    }
                }
            }
        }
    }
    free(work);
    free(src);
    free(ndw);
    free(ew);
}

static void emit_function(U32 f)
{
    FnCtx ctx;
    IrFunc *fn = &irm.funcs[f];
    U32 b, i, r, nregs = fn->nregs;
    Buf body, sig;
    memset(&ctx, 0, sizeof ctx);
    ctx.f = f;
    ctx.fn = fn;
    ctx.rd = (U8 *)xmalloc(nregs + 1);
    ctx.wr = (U8 *)xmalloc(nregs + 1);
    ctx.nrd = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    ctx.nwr = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    ctx.nxs = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    ctx.blob = (U32 *)xmalloc((nregs + 1) * sizeof(U32));
    ctx.direct = (U8 *)xmalloc(nregs + 1);
    memset(ctx.nrd, 0, (nregs + 1) * sizeof(U32));
    memset(ctx.nwr, 0, (nregs + 1) * sizeof(U32));
    memset(ctx.nxs, 0, (nregs + 1) * sizeof(U32));
    memset(ctx.blob, 0, (nregs + 1) * sizeof(U32));
    memset(ctx.direct, 0, nregs + 1);
    ctx.label = (U8 *)xmalloc(fn->nblocks + 1);
    memset(ctx.rd, 0, nregs + 1);
    memset(ctx.wr, 0, nregs + 1);
    memset(ctx.label, 0, fn->nblocks + 1);
    F = &ctx;
    ctx.user = is_user_fn(f);
    body.p = sig.p = 0;
    body.n = body.cap = sig.n = sig.cap = 0;
    /* pass 1: register uses and jump targets */
    for (b = 0; b < fn->nblocks; b++) {
        IrBlock *bl = &irm.blocks[fn->block0 + b];
        for (i = 0; i < bl->n; i++) {
            IrIns *in = &irm.ins[bl->first + i];
            uses(in);
            if (in->op == IR_JMP && in->a != b + 1)
                ctx.label[in->a] = 1;
            if (in->op == IR_BR) {
                ctx.label[in->b] = 1;
                ctx.label[in->c] = 1;
            }
            if (in->op == IR_SWITCH) {
                U32 l = in->b, np = l ? IR_LIST_LEN(l) / 2 : 0, k;
                for (k = 0; k < np; k++)
                    ctx.label[IR_LIST_AT(l, 2 * k + 1)] = 1;
                ctx.label[in->c] = 1;
            }
        }
    }
    ctx.user = ctx.user && ctx.calls;
    /* constant tables (a constant array or struct indexed in a loop): read
     * the elements from the static blob instead of copying the whole value
     * into a register first */
    for (r = fn->nparams + 1; r <= nregs; r++)
        if (ctx.blob[r] && ctx.nwr[r] == 1 && ctx.nrd[r] && ctx.nrd[r] == ctx.nxs[r] &&
            ir_class(IR_REGTYPE(f, r)) == RC_AGG) {
            ctx.direct[r] = 1;
            ctx.rd[r] = ctx.wr[r] = 0;
            blob_c(ctx.blob[r] - 1);
        }
    gen_analyse(&ctx);
    /* pass 2: the body */
    ctx.o = &body;
    for (b = 0; b < fn->nblocks; b++) {
        IrBlock *bl = &irm.blocks[fn->block0 + b];
        ctx.cur = b;
        ctx.next = b + 1;
        if (ctx.label[b])
            pf(&body, "\001%lu\n", (unsigned long)b);
        if (ctx.gw)
            memcpy(ctx.gcur, ctx.gin + (size_t)b * ctx.gw, ctx.gw * sizeof(U32));
        for (i = 0; i < bl->n; i++)
            emit_ins(&irm.ins[bl->first + i]);
    }
    /* assemble */
    signature(&sig, f, G.fname[f], 1);
    pf(&G.protos, "W_FN ");
    signature(&G.protos, f, G.fname[f], 0);
    buf_puts(&G.protos, ";\n");
    pf(&G.code, "\n/* %.*s */\nW_FN %s\n{\n", (int)fn->name_len, (const char *)irm.data + fn->name, sig.p);
    if (G.fneedcs[f])
        buf_puts(&G.code, "    w_u32 w_cs0 = w_cs;\n");
    if (ctx.user)
        buf_puts(&G.code, "    w_u32 w_us0 = w_us;\n");
    if (fn->flags & IRF_FRAME)
        buf_puts(&G.code, "    unsigned char *w_fbox = 0, *w_fhdr = 0;\n    w_u32 w_fgen = 0;\n");
    if (ctx.calls)
        buf_puts(&G.code, "    char w_pr = 0;\n    int w_deep;\n");
    if (ctx.need_ft)
        buf_puts(&G.code, "    double w_ft;\n");
    if (ctx.need_sz)
        buf_puts(&G.code, "    size_t w_sz;\n");
    for (r = fn->nparams + 1; r <= nregs; r++) {
        U32 t = IR_REGTYPE(f, r);
        const char *c;
        if (!ctx.rd[r] && !ctx.wr[r])
            continue;
        c = ct(t);
        if (ir_class(t) != RC_AGG || is_zero_size(t)) {
            if (is_int(t) && ibits(t) == 64)
                pf(&G.code, "    %s r%lu = W_Z64;\n", c, (unsigned long)r);
            else
                pf(&G.code, "    %s r%lu = 0;\n", c, (unsigned long)r);
        } else {
            pf(&G.code, "    %s r%lu;\n", c, (unsigned long)r);
        }
    }
    if (ctx.temps.p)
        buf_puts(&G.code, ctx.temps.p);
    /* statements */
    if (ctx.calls)
        buf_puts(&G.code, "    w_deep = W_PROBE(&w_pr);\n");
    for (r = fn->nparams + 1; r <= nregs; r++) {
        U32 t = IR_REGTYPE(f, r);
        if (!ctx.rd[r] && !ctx.wr[r])
            continue;
        if (ir_class(t) == RC_AGG && !is_zero_size(t))
            pf(&G.code, "    memset(&r%lu, 0, sizeof r%lu);\n", (unsigned long)r, (unsigned long)r);
    }
    for (r = 1; r <= nregs; r++)
        if ((r <= fn->nparams && !ctx.rd[r]) || (r > fn->nparams && ctx.wr[r] && !ctx.rd[r]))
            pf(&G.code, "    (void)r%lu;\n", (unsigned long)r);
    for (r = 2; r <= fn->nres; r++)
        if (r >= 32 || !(ctx.oused & ((U32)1 << r)))
            pf(&G.code, "    (void)w_o%lu;\n", (unsigned long)r);
    if (detail_slot(fn->type))
        buf_puts(&G.code, "    (void)w_ds;\n");
    if (body.p) {
        /* block labels that some goto uses */
        char *p = body.p, *q;
        while ((q = strchr(p, '\001')) != 0) {
            unsigned long bn;
            char *e;
            buf_putn(&G.code, p, (U32)(q - p));
            bn = strtoul(q + 1, &e, 10);
            if (ctx.label[bn] == 2)
                pf(&G.code, "b%lu:\n", bn);
            p = e + 1;
        }
        buf_puts(&G.code, p);
    }
    buf_puts(&G.code, "}\n");
    buf_free(&body);
    buf_free(&sig);
    buf_free(&ctx.temps);
    free(ctx.rd);
    free(ctx.wr);
    free(ctx.nrd);
    free(ctx.nwr);
    free(ctx.nxs);
    free(ctx.blob);
    free(ctx.direct);
    free(ctx.gkey);
    free(ctx.gin);
    free(ctx.gcur);
    free(ctx.label);
    F = 0;
}

/* ---- tables ---- */

static void emit_bytes(Buf *b, const U8 *p, U32 n)
{
    U32 i;
    for (i = 0; i < n; i++) {
        pf(b, "%u,", (unsigned)p[i]);
        if (i % 24 == 23)
            buf_putc(b, '\n');
    }
}

static void put_le(U8 *p, unsigned long v, int n)
{
    int i;
    for (i = 0; i < n; i++)
        p[i] = (U8)((v >> (8 * i)) & 0xFF);
}

static void file_display(Buf *b, U32 file)
{
    File *f = prog.files[file];
    if (prog.mods[prog.file_module[file]].is_std) {
        const char *base = strrchr(f->path, '/');
        buf_puts(b, prog.mods[prog.file_module[file]].path);
        buf_putc(b, '/');
        buf_puts(b, base ? base + 1 : f->path);
    } else {
        buf_puts(b, FILE_DPATH(f));
    }
}

static U32 err_id(const char *name)
{
    U32 i, n = (U32)strlen(name);
    for (i = 1; i < irm.nerr; i++)
        if (irm.err_name_len[i] == n && memcmp(irm.data + irm.err_name[i], name, n) == 0)
            return i;
    return 0;
}

static void emit_tables(void)
{
    Buf *t = &G.tables;
    U32 i, total;
    U8 hdr[96];
    static const char *const core_errs[] = {
        "std/core.OutOfMemory", "std/core.NotFound", "std/core.PermissionDenied", "std/core.IsDirectory",
        "std/core.NotDirectory", "std/core.InvalidArgument", "std/core.IoFailure", "std/core.Unsupported"
    };
    /* the static segment */
    total = 96 + irm.ndata;
    memset(hdr, 0, sizeof hdr);
    put_le(hdr + 4, 1 | 4, 4);          /* poison header: STATIC | POISON */
    put_le(hdr + 8, 64, 4);
    put_le(hdr + 84, 1, 4);             /* static header: STATIC */
    put_le(hdr + 88, (unsigned long)irm.ndata, 4);
    pf(&G.data, "/* the static segment: poison header (0), 64 zero bytes, static header (80), string data (96) */\n");
    pf(&G.data, "static union { w_u8 b[%lu]; w_u64 al; } w_sd = {{\n", (unsigned long)total);
    emit_bytes(&G.data, hdr, 96);
    buf_putc(&G.data, '\n');
    emit_bytes(&G.data, irm.data, irm.ndata);
    buf_puts(&G.data, "\n}};\n#define W_SD (w_sd.b)\n#define W_NDATA ");
    pf(&G.data, "%lu\n", (unsigned long)irm.ndata);
    /* sites */
    buf_puts(t, "\nstatic const char *const w_files[] = {\n    \"\",\n");
    for (i = 0; i < G.nfiles; i++) {
        Buf d;
        d.p = 0;
        d.n = d.cap = 0;
        file_display(&d, G.files[i]);
        buf_puts(t, "    ");
        c_str(t, d.p, d.n);
        buf_puts(t, ",\n");
        buf_free(&d);
    }
    buf_puts(t, "};\n\n/* file (w_files index), line, column, function name and condition (static data), kind */\n");
    buf_puts(t, "static const w_site w_sites[] = {\n    {0, 0, 0, 0, 0, 0, 0, 0},\n");
    for (i = 1; i < G.ndsites; i++) {
        DSite *s = &G.dsites[i];
        U32 line_ = 0, col = 0, fi = 0;
        if (s->file) {
            file_linecol(prog.files[s->file], s->off, &line_, &col);
            fi = file_index(s->file) + 1;
        }
        pf(t, "    {%lu, %lu, %lu, %lu, %lu, %lu, %lu, %u},\n", (unsigned long)fi, (unsigned long)line_,
           (unsigned long)col, (unsigned long)irm.funcs[s->irf].name, (unsigned long)irm.funcs[s->irf].name_len,
           (unsigned long)s->cond, (unsigned long)s->cond_len, (unsigned)s->kind);
    }
    buf_puts(t, "};\n\nstatic const char *const w_msgs[] = {\n");
    for (i = 0; i < G.nmsgs; i++) {
        buf_puts(t, "    ");
        c_str(t, G.msgs[i], (U32)strlen(G.msgs[i]));
        buf_puts(t, ",\n");
    }
    if (!G.nmsgs)
        buf_puts(t, "    \"\",\n");
    buf_puts(t, "};\n\n/* type names and error names / messages: offset and length in the static data */\n");
    pf(t, "#define W_NTID %lu\nstatic const w_u32 w_tnames[%lu][2] = {\n", (unsigned long)irm.ntid,
       (unsigned long)irm.ntid);
    for (i = 0; i < irm.ntid; i++)
        pf(t, "    {%lu, %lu},\n", (unsigned long)(irm.tname ? irm.tname[i] : 0),
           (unsigned long)(irm.tname ? irm.tname_len[i] : 0));
    pf(t, "};\n#define W_NERR %lu\nstatic const w_u32 w_errs[%lu][4] = {\n", (unsigned long)irm.nerr,
       (unsigned long)irm.nerr);
    for (i = 0; i < irm.nerr; i++)
        pf(t, "    {%lu, %lu, %lu, %lu},\n", (unsigned long)irm.err_name[i], (unsigned long)irm.err_name_len[i],
           (unsigned long)irm.err_msg[i], (unsigned long)irm.err_msg_len[i]);
    pf(t, "};\n#define W_HOST_STR %lu\n", (unsigned long)ir_data_str("host", 4));
    buf_puts(t, "static const w_u32 w_err_core[8] = {");
    for (i = 0; i < 8; i++)
        pf(t, "%s%lu", i ? ", " : "", (unsigned long)err_id(core_errs[i]));
    buf_puts(t, "};\n");
}

static void emit_blobs(void)
{
    U32 i, k;
    Buf init;
    init.p = 0;
    init.n = init.cap = 0;
    for (i = 1; i < G.capblob && i < irm.nblobs; i++) {
        IrBlob *b;
        if (!G.blobid[i])
            continue;
        b = &irm.blobs[i];
        pf(&G.data, "static w_u8 w_b%lu[%lu] = {   /* %s */\n", (unsigned long)i, (unsigned long)(b->size ? b->size : 1),
           cmt(type_str(b->type)));
        if (b->size)
            emit_bytes(&G.data, irm.blobdata + b->off, b->size);
        else
            buf_puts(&G.data, "0");
        buf_puts(&G.data, "\n};\n");
        for (k = 0; k < b->nrelocs; k++) {
            IrReloc *r = &irm.relocs[b->reloc0 + k];
            switch (r->kind) {
            case RELOC_STR:
                pf(&init, "    s.addr = W_SD + %lu;\n    s.gen = 0;\n    s.hoff = %luU;\n    s.len = W_KU(%lu);\n",
                   (unsigned long)(96 + r->target), (unsigned long)(16 + r->target), (unsigned long)r->len);
                pf(&init, "    memcpy(w_b%lu + %lu, &s, 24);\n", (unsigned long)i, (unsigned long)r->at);
                break;
            case RELOC_FN:
                pf(&init, "    f = (w_fnptr)%s;\n    memcpy(w_b%lu + %lu, &f, 8);\n", G.fname[r->target],
                   (unsigned long)i, (unsigned long)r->at);
                break;
            case RELOC_POISON_PTR:
                pf(&init, "    p.addr = W_SD + 16;\n    p.gen = 0xFFFFFFFFUL;\n    p.hoff = 16;\n");
                pf(&init, "    memcpy(w_b%lu + %lu, &p, 16);\n", (unsigned long)i, (unsigned long)r->at);
                break;
            default:
                pf(&init, "    f = (w_fnptr)w_poison;\n    memcpy(w_b%lu + %lu, &f, 8);\n", (unsigned long)i,
                   (unsigned long)r->at);
            }
        }
    }
    buf_puts(&G.init, "\n/* relocations of the constant blobs (addresses known at run time) */\n");
    buf_puts(&G.init, "static void w_init_data(void)\n{\n    w_slice s;\n    w_ref p;\n    w_fnptr f;\n");
    buf_puts(&G.init, "    memset(&s, 0, sizeof s);\n    memset(&p, 0, sizeof p);\n    f = 0;\n");
    if (init.p)
        buf_puts(&G.init, init.p);
    buf_puts(&G.init, "    (void)s;\n    (void)p;\n    (void)f;\n}\n");
    buf_free(&init);
}

/* ---- entry points ---- */

static U32 find_main(void)
{
    U32 s = mod_lookup(0, intern_cstr(&prog.ctx.names, "main"));
    Val *v;
    if (!s || !prog.syms[s].val || VAL_IS_TYPE(prog.syms[s].val))
        return 0;
    v = VAL(prog.syms[s].val);
    if (v->kind != VK_FN)
        return 0;
    return v->u.r.a;
}

static U32 test_func(U32 sym)
{
    U32 i;
    for (i = 1; i < prog.nfuncs; i++)
        if ((prog.funcs[i].flags & FN_F_TEST) && prog.funcs[i].node == prog.syms[sym].node &&
            prog.funcs[i].file == prog.syms[sym].file)
            return i;
    return 0;
}

static int cmp_test_order(const void *a, const void *b)
{
    U32 x = *(const U32 *)a, y = *(const U32 *)b;
    U32 mx = prog.syms[prog.tests[x]].module, my = prog.syms[prog.tests[y]].module;
    if (mx != my) {
        int c = strcmp(module_display(mx), module_display(my));
        if (c)
            return c;
        return mx < my ? -1 : 1;
    }
    return x < y ? -1 : x > y ? 1 : 0;
}

static void emit_rt(Buf *out, const char *const *lines, int fltfmt)
{
    U32 i;
    for (i = 0; lines[i]; i++) {
        if (fltfmt && strncmp(lines[i], "#include \"", 10) == 0)
            continue;
        buf_puts(out, lines[i]);
    }
}

static void put_path_macro(Buf *b, const char *name, const char *path)
{
    pf(b, "#define %s ", name);
    if (path)
        c_str(b, path, (U32)strlen(path));
    else
        buf_puts(b, "0");
    buf_putc(b, '\n');
}

int cgen_program(const CgenOptions *o, Buf *out)
{
    U32 mainf = 0, mainirf = 0, i, exit_site = 0, *order = 0, ntests = 0, *tests = 0;
    Buf entry;
    opt = o;
    memset(&G, 0, sizeof G);
    entry.p = 0;
    entry.n = entry.cap = 0;
    intern_cstr(&prog.ctx.names, "main");
    (void)ir_data_str("host", 4);
    if (o->test) {
        order = (U32 *)xmalloc((prog.ntests + 1) * sizeof(U32));
        tests = (U32 *)xmalloc((prog.ntests + 1) * sizeof(U32));
        for (i = 0; i < prog.ntests; i++)
            order[i] = i;
        if (o->all)
            qsort(order, prog.ntests, sizeof(U32), cmp_test_order);
        for (i = 0; i < prog.ntests; i++) {
            U32 sym = prog.tests[order[i]], func = test_func(sym);
            if (!func || (o->all ? prog.mods[prog.syms[sym].module].is_std : prog.syms[sym].module != 0))
                continue;
            tests[ntests++] = ir_func_of(func);
            reach(tests[ntests - 1]);
        }
    } else if (o->lib) {
        for (i = 1; i < prog.nfuncs; i++)
            if (prog.funcs[i].module == 0 && (prog.funcs[i].flags & FN_F_CHECKED))
                reach(ir_func_of(i));
    } else {
        mainf = find_main();
        if (!mainf) {
            cg_fail("no main function", 0);
            return 0;
        }
        mainirf = ir_func_of(mainf);
        reach(mainirf);
    }
    if (!lower_reachable())
        return 0;
    name_funcs();
    compute_mayfree();
    for (i = 0; i < G.nwork && !G.error; i++)
        emit_function(G.work[i]);
    if (G.error)
        return 0;
    if (o->lib) {
        pf(&entry, "/* library build: no entry point (w_lib_init, w_lib_exit) */\n");
    } else if (!o->test) {
        Func *fu = &prog.funcs[mainf];
        File *f = prog.files[fu->file];
        U32 off = fu->sym ? f->toks[prog.syms[fu->sym].tok].off : f->toks[f->ast.nodes[fu->node].tok].off;
        exit_site = new_dsite(fu->file, off, mainirf, 0, 0, 0);
        pf(&entry, "#define W_ENTRY %s\n#define W_EXIT_SITE %lu\n#define W_EXIT_MSG %lu\n", G.fname[mainirf],
           (unsigned long)exit_site, (unsigned long)msg("exit code: main returned \001, outside 0...255"));
    } else {
        pf(&entry, "#define W_NTESTS %lu\nstatic const w_test w_tests[%lu] = {\n", (unsigned long)ntests,
           (unsigned long)(ntests ? ntests : 1));
        for (i = 0; i < ntests; i++) {
            IrFunc *fn = &irm.funcs[tests[i]];
            pf(&entry, "    {%lu, %lu, (w_fnptr)%s, %d},\n", (unsigned long)fn->name, (unsigned long)fn->name_len,
               G.fname[tests[i]], fn->nparams > 0);
        }
        if (!ntests)
            buf_puts(&entry, "    {0, 0, 0, 0},\n");
        buf_puts(&entry, "};\n");
    }
    emit_blobs();
    emit_tables();
    /* assemble */
    buf_puts(out, "/* Generated by stage0 `w build --target=c` (spec 14.11-14.13).  Strict C89:\n");
    buf_puts(out, " *     cc -std=c89 -pedantic-errors -O2 -o prog prog.c -lm\n");
    buf_puts(out, " * See the runtime notes below for -DW_EMULATE_I64, -DW_NO_BUILTINS, -DW_NO_POSIX. */\n");
    pf(out, "#define W_TEST %d\n#define W_INSTR %d\n", o->test ? 1 : 0, o->instr.enabled ? 1 : 0);
    if (o->lib)
        buf_puts(out, "#define W_LIB 1\n");
    put_path_macro(out, "W_TRACE_OUT", o->instr.trace_out);
    put_path_macro(out, "W_SUMMARY_OUT", o->instr.summary_out);
    emit_rt(out, cg_rt_head, 0);
    buf_puts(out, "\n/* ==== the program ==== */\n#if W_NATIVE64\n#define W_Z64 0\n#else\n#define W_Z64 {{0, 0}}\n#endif\n");
    buf_puts(out, "\n/* ---- types (layouts checked against W's, spec 14.2) ---- */\n");
    if (G.types.p)
        buf_puts(out, G.types.p);
    buf_puts(out, "\n/* ---- static data ---- */\n");
    if (G.data.p)
        buf_puts(out, G.data.p);
    if (G.tables.p)
        buf_puts(out, G.tables.p);
    buf_puts(out, "\n/* ---- functions ---- */\n");
    if (G.protos.p)
        buf_puts(out, G.protos.p);
    if (G.fwd.p)
        buf_puts(out, G.fwd.p);
    if (G.code.p)
        buf_puts(out, G.code.p);
    buf_puts(out, "\n");
    if (G.init.p)
        buf_puts(out, G.init.p);
    if (entry.p)
        buf_puts(out, entry.p);
    buf_puts(out, "\n/* ==== runtime: float formatting (stage0/src/fltfmt.c) ==== */\n");
    buf_puts(out, "#define flt_format w_flt_format\nstatic unsigned w_flt_format(char *out, double d, int bits);\n");
    emit_rt(out, cg_rt_fltfmt, 1);
    emit_rt(out, cg_rt_body, 0);
    buf_free(&entry);
    free(order);
    free(tests);
    nameset_free(&G.names);
    nameset_free(&G.msgset);
    nameset_free(&G.fts);
    nameset_free(&G.foreign);
    return !G.error;
}
