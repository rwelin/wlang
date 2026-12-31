/* host.c - the System of `w run` and `w test` (spec 18.2, 18.3), and the
 * fixed table of #foreign functions the interpreter can call.
 *
 * Capabilities are W structs in the host segment whose function fields
 * are host function values (HOSTBIT | index) and whose `data: any` points
 * at a small host object { kind: u32, value: u32 } with type id TID_HOST.
 * Everything uses C89 stdio; directory listing and clocks go through
 * osdir.h (the POSIX hook).
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "interpint.h"
#include "check.h"
#include "osdir.h"

enum { HO_STDOUT = 1, HO_STDERR, HO_STDIN, HO_ALLOC, HO_FS, HO_CLOCK, HO_PROC };

/* ---- errors ---- */

enum { E_OOM, E_NOTFOUND, E_PERM, E_ISDIR, E_NOTDIR, E_INVAL, E_IO, E_UNSUP, E_COUNT };
static const char *const err_names[] = {
    "std/core.OutOfMemory", "std/core.NotFound", "std/core.PermissionDenied", "std/core.IsDirectory",
    "std/core.NotDirectory", "std/core.InvalidArgument", "std/core.IoFailure", "std/core.Unsupported"
};

static U32 err_id(int e)
{
    U32 i, n = (U32)strlen(err_names[e]);
    for (i = 1; i < irm.nerr; i++)
        if (irm.err_name_len[i] == n && memcmp(irm.data + irm.err_name[i], err_names[e], n) == 0)
            return i;
    return 0;
}

static void set_err(U8 *r, int e)
{
    set_reg_w(r, w_k(e < 0 ? 0 : (unsigned long)err_id(e)));
}

/* core.fs.errors: the core error of a failed OS call with errno e */
static int errno_err(int e)
{
#ifdef ENOENT
    if (e == ENOENT)
        return E_NOTFOUND;
#endif
#ifdef EACCES
    if (e == EACCES)
        return E_PERM;
#endif
#ifdef EPERM
    if (e == EPERM)
        return E_PERM;
#endif
#ifdef EISDIR
    if (e == EISDIR)
        return E_ISDIR;
#endif
#ifdef ENOTDIR
    if (e == ENOTDIR)
        return E_NOTDIR;
#endif
#ifdef EINVAL
    if (e == EINVAL)
        return E_INVAL;
#endif
#ifdef ENOMEM
    if (e == ENOMEM)
        return E_OOM;
#endif
    return E_IO;
}

/* ---- argument helpers ---- */

static U32 host_kind(Interp *I, const U8 *any, U32 *val)
{
    U8 *m = ref_mem(I, any, 8, I->cur_site);
    if (rd32(any + 16) != TID_HOST)
        itrap(I, "any type", I->cur_site, "capability data is not a host object");
    *val = rd32(m + 4);
    return rd32(m);
}

static U8 *slice_mem(Interp *I, const U8 *s, U32 *n)
{
    W64 len = rd64(s + 16);
    if (w_hi(len))
        itrap(I, "invalid access", I->cur_site, "slice longer than 4 GiB");
    *n = w_lo(len);
    if (!*n)
        return 0;
    return ref_mem(I, s, *n, I->cur_site);
}

/* NUL-terminated copy of a string argument (0 if it contains NUL). */
static char *cstr(Interp *I, const U8 *s)
{
    U32 n, i;
    U8 *m = slice_mem(I, s, &n);
    char *r = (char *)xmalloc(n + 1);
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

static void out_bytes(Interp *I, U32 fd, const U8 *p, U32 n, U8 *res)
{
    FILE *f = fd == HO_STDERR ? stderr : stdout;
    if (I->capture) {
        buf_putn(&I->cap_out, (const char *)p, n);
        set_err(res, -1);
        return;
    }
    if (fd == HO_STDERR)
        fflush(stdout);
    set_err(res, n && fwrite(p, 1, n, f) != n ? E_IO : -1);
    if (fd == HO_STDERR)
        fflush(stderr);
}

/* ---- Writer, Reader ---- */

static void h_write(Interp *I, U8 **a, U8 **r)
{
    U32 v, k = host_kind(I, a[0], &v), n;
    U8 *m = slice_mem(I, a[1], &n);
    if (k != HO_STDOUT && k != HO_STDERR)
        itrap(I, "any type", I->cur_site, "writer data is not a host stream");
    out_bytes(I, k, m, n, r[0]);
}

static void h_read(Interp *I, U8 **a, U8 **r)
{
    U32 v, n, got = 0;
    U8 *m;
    (void)host_kind(I, a[0], &v);
    m = slice_mem(I, a[1], &n);
    if (n && !I->capture)
        got = (U32)fread(m, 1, n, stdin);
    set_reg_w(r[0], w_k(got));
    set_err(r[1], got == 0 && n && !I->capture && ferror(stdin) ? E_IO : -1);
}

/* ---- Allocator ---- */

static void h_alloc(Interp *I, U8 **a, U8 **r)
{
    U32 owner, k = host_kind(I, a[0], &owner);
    if (k != HO_ALLOC)
        itrap(I, "any type", I->cur_site, "allocator data is not a host allocator");
    if (w_is_neg(reg_w(a[1])))
        itrap(I, "requires", I->cur_site, "allocator: negative size");
    if (heap_alloc(I, owner, reg_w(a[1]), reg_w(a[2]), r[0])) {
        set_err(r[1], -1);
    } else {
        memset(r[0], 0, 24);
        set_err(r[1], E_OOM);
    }
}

static void h_free(Interp *I, U8 **a, U8 **r)
{
    U32 owner, k = host_kind(I, a[0], &owner);
    (void)r;
    if (k != HO_ALLOC)
        itrap(I, "any type", I->cur_site, "allocator data is not a host allocator");
    heap_free(I, owner, a[1]);
}

/* ---- Fs ---- */

static FILE *file_of(Interp *I, const U8 *f, U32 *slot)
{
    W64 h = rd64(f);
    U32 i = w_lo(h);
    if (w_hi(h) || i == 0 || i >= 64 || !I->files[i])
        return 0;
    *slot = i;
    return (FILE *)I->files[i];
}

static void h_open(Interp *I, U8 **a, U8 **r)
{
    char *path = cstr(I, a[1]);
    U32 mode = w_lo(reg_w(a[2])), i;
    FILE *f;
    memset(r[0], 0, 8);
    if (!path) {
        set_err(r[1], E_INVAL);
        return;
    }
    if (os_is_dir(path)) {
        free(path);
        set_err(r[1], E_ISDIR);
        return;
    }
    for (i = 1; i < 64 && I->files[i]; i++)
        ;
    if (i == 64) {
        free(path);
        set_err(r[1], E_IO);
        return;
    }
    errno = 0;
    f = fopen(path, mode == 0 ? "rb" : mode == 2 ? "ab" : "wb");
    if (!f) {
        set_err(r[1], errno_err(errno));
        free(path);
        return;
    }
    if (mode == 3)
        os_make_executable(path);
    free(path);
    I->files[i] = f;
    wr64(r[0], w_k(i));
    set_err(r[1], -1);
}

static void h_close(Interp *I, U8 **a, U8 **r)
{
    U32 s;
    FILE *f = file_of(I, a[1], &s);
    if (!f) {
        set_err(r[0], E_INVAL);
        return;
    }
    I->files[s] = 0;
    set_err(r[0], fclose(f) ? E_IO : -1);
}

static void h_fread(Interp *I, U8 **a, U8 **r)
{
    U32 s, n, got = 0;
    FILE *f = file_of(I, a[1], &s);
    U8 *m;
    if (!f) {
        set_reg_w(r[0], w_k(0));
        set_err(r[1], E_INVAL);
        return;
    }
    m = slice_mem(I, a[2], &n);
    if (n)
        got = (U32)fread(m, 1, n, f);
    set_reg_w(r[0], w_k(got));
    set_err(r[1], got == 0 && n && ferror(f) ? E_IO : -1);
}

static void h_fwrite(Interp *I, U8 **a, U8 **r)
{
    U32 s, n;
    FILE *f = file_of(I, a[1], &s);
    U8 *m;
    if (!f) {
        set_err(r[0], E_INVAL);
        return;
    }
    m = slice_mem(I, a[2], &n);
    set_err(r[0], n && fwrite(m, 1, n, f) != n ? E_IO : -1);
}

static void h_size(Interp *I, U8 **a, U8 **r)
{
    U32 s;
    FILE *f = file_of(I, a[1], &s);
    long pos, end;
    set_reg_w(r[0], w_k(0));
    if (!f) {
        set_err(r[1], E_INVAL);
        return;
    }
    pos = ftell(f);
    if (pos < 0 || fseek(f, 0, SEEK_END) != 0 || (end = ftell(f)) < 0 || fseek(f, pos, SEEK_SET) != 0) {
        set_err(r[1], E_IO);
        return;
    }
    set_reg_w(r[0], w_k((unsigned long)end));
    set_err(r[1], -1);
}

static void h_remove(Interp *I, U8 **a, U8 **r)
{
    char *path = cstr(I, a[1]);
    if (!path) {
        set_err(r[0], E_INVAL);
        return;
    }
    errno = 0;
    set_err(r[0], remove(path) ? errno_err(errno) : -1);
    free(path);
}

/* Calls the W allocator *Allocator (reference bytes) for size bytes. */
static int call_alloc(Interp *I, const U8 *aref, U32 size, U32 align, U8 *block)
{
    U8 st[40], data[24], sz[16], al[16], err[16];
    U8 *args[3], *res[2];
    memcpy(st, ref_mem(I, aref, 40, I->cur_site), 40);
    memcpy(data, st, 24);
    set_reg_w(sz, w_k(size));
    set_reg_w(al, w_k(align));
    args[0] = data;
    args[1] = sz;
    args[2] = al;
    res[0] = block;
    res[1] = err;
    interp_invoke(I, rd64(st + 24), args, res);
    return w_lo(reg_w(err)) == 0;
}

static void call_free(Interp *I, const U8 *aref, U8 *block)
{
    U8 st[40], data[24];
    U8 *args[2];
    memcpy(st, ref_mem(I, aref, 40, I->cur_site), 40);
    memcpy(data, st, 24);
    args[0] = data;
    args[1] = block;
    interp_invoke(I, rd64(st + 32), args, 0);
}

static void block_ref(Interp *I, const U8 *block, U8 *ref)
{
    W64 addr = rd64(block), hdr = rd64(block + 8);
    make_ref(ref, addr, rd32(vptr(I, hdr, 16)), w_lo(w_sub(addr, hdr)));
}

static void h_list_dir(Interp *I, U8 **a, U8 **r)
{
    char *path = cstr(I, a[2]), **names;
    U32 n, i, site = I->cur_site;
    U8 aref[16], arr[24], *blocks;
    memset(r[0], 0, 24);
    if (!path) {
        set_err(r[1], E_INVAL);
        return;
    }
    if (!os_is_dir(path)) {
        FILE *f;
        errno = 0;
        f = fopen(path, "rb");
        set_err(r[1], f ? E_NOTDIR : errno_err(errno));
        if (f)
            fclose(f);
        free(path);
        return;
    }
    if (!os_list_dir(path, &names, &n)) {
        set_err(r[1], E_IO);
        free(path);
        return;
    }
    free(path);
    memcpy(aref, a[1], 16);
    if (n == 0) {
        os_free_list(names, n);
        set_err(r[1], -1);
        return;
    }
    blocks = (U8 *)xmalloc((n + 1) * 24);
    if (!call_alloc(I, aref, n * 24, 8, arr)) {
        os_free_list(names, n);
        free(blocks);
        set_err(r[1], E_OOM);
        return;
    }
    for (i = 0; i < n; i++) {
        U32 len = (U32)strlen(names[i]);
        U8 ref[24];
        I->cur_site = site;
        if (len == 0) {
            memset(blocks + 24 * i, 0, 24);
            memset(ref, 0, 24);
        } else {
            if (!call_alloc(I, aref, len, 1, blocks + 24 * i)) {
                U32 j;
                for (j = 0; j < i; j++)
                    if (!w_is_neg(rd64(blocks + 24 * j + 16)) && w_lo(rd64(blocks + 24 * j + 16)))
                        call_free(I, aref, blocks + 24 * j);
                call_free(I, aref, arr);
                os_free_list(names, n);
                free(blocks);
                set_err(r[1], E_OOM);
                return;
            }
            memcpy(vptr(I, rd64(blocks + 24 * i), len), names[i], len);
            block_ref(I, blocks + 24 * i, ref);
            wr64(ref + 16, w_k(len));
        }
        memcpy(vptr(I, w_add(rd64(arr), w_k(24 * i)), 24), ref, 24);
    }
    block_ref(I, arr, r[0]);
    wr64(r[0] + 16, w_k(n));
    os_free_list(names, n);
    free(blocks);
    set_err(r[1], -1);
}

/* ---- Clock, Process ---- */

static void h_mono(Interp *I, U8 **a, U8 **r)
{
    (void)I;
    (void)a;
    set_reg_w(r[0], w_from_u64(os_monotonic_ns()));
}

static void h_wall(Interp *I, U8 **a, U8 **r)
{
    (void)I;
    (void)a;
    set_reg_w(r[0], w_from_u64(os_wall_ns()));
}

static void h_env(Interp *I, U8 **a, U8 **r)
{
    char *name = cstr(I, a[1]);
    const char *v = name ? getenv(name) : 0;
    free(name);
    if (!v) {
        memset(r[0], 0, 24);
        wr64(r[0] + 16, w_from_u64(U64_MAX));
        return;
    }
    {
        U32 n = (U32)strlen(v), off = host_alloc(I, n ? n : 1);
        memcpy(I->segs[SEG_HOST].mem + off, v, n);
        host_ref(r[0], off);
        wr64(r[0] + 16, w_k(n));
    }
}

/* ---- Fs error details (spec 10.5, core.fs.detail) ----
 * r[nres] is the caller's std/core.FsDetail slot {op u32 @0, path string
 * @8, os int @32} or 0.  The interpreter has no OS error numbers: os = 0. */

enum { FS_OPEN, FS_CLOSE, FS_READ, FS_WRITE, FS_SIZE, FS_REMOVE, FS_LIST_DIR };

static void fs_detail(U8 *err, U8 *slot, U32 op, const U8 *path)
{
    if (!slot || w_lo(reg_w(err)) == 0)
        return;
    memset(slot, 0, 40);
    wr32(slot, op);
    if (path)
        memcpy(slot + 8, path, 24);
}

static void hd_open(Interp *I, U8 **a, U8 **r)
{
    h_open(I, a, r);
    fs_detail(r[1], r[2], FS_OPEN, a[1]);
}

static void hd_close(Interp *I, U8 **a, U8 **r)
{
    h_close(I, a, r);
    fs_detail(r[0], r[1], FS_CLOSE, 0);
}

static void hd_fread(Interp *I, U8 **a, U8 **r)
{
    h_fread(I, a, r);
    fs_detail(r[1], r[2], FS_READ, 0);
}

static void hd_fwrite(Interp *I, U8 **a, U8 **r)
{
    h_fwrite(I, a, r);
    fs_detail(r[0], r[1], FS_WRITE, 0);
}

static void hd_size(Interp *I, U8 **a, U8 **r)
{
    h_size(I, a, r);
    fs_detail(r[1], r[2], FS_SIZE, 0);
}

static void hd_remove(Interp *I, U8 **a, U8 **r)
{
    h_remove(I, a, r);
    fs_detail(r[0], r[1], FS_REMOVE, a[1]);
}

static void hd_list_dir(Interp *I, U8 **a, U8 **r)
{
    h_list_dir(I, a, r);
    fs_detail(r[1], r[2], FS_LIST_DIR, a[2]);
}

const HostFn host_fns[] = {
    h_write, h_write, h_read, h_alloc, h_free, hd_open, hd_close, hd_fread, hd_fwrite, hd_size, hd_remove,
    hd_list_dir, h_mono, h_wall, h_env
};
const U32 host_nfns = sizeof host_fns / sizeof host_fns[0];
enum { HFN_WRITE, HFN_WRITE_STR, HFN_READ, HFN_ALLOC, HFN_FREE, HFN_OPEN, HFN_CLOSE, HFN_FREAD, HFN_FWRITE, HFN_SIZE,
       HFN_REMOVE, HFN_LIST_DIR, HFN_MONO, HFN_WALL, HFN_ENV };

/* ---- the System ---- */

static void put_fn(U8 *at, int k)
{
    wr64(at, vaddr(SEG_CODE, HOSTBIT | (U32)k));
}

/* A host object and an any referring to it, at offset at of mem. */
static void put_data(Interp *I, U32 cap, U32 kind, U32 val)
{
    U32 o = host_alloc(I, 8);
    U8 *m = I->segs[SEG_HOST].mem;
    wr32(m + o, kind);
    wr32(m + o + 4, val);
    host_ref(m + cap, o);
    wr32(m + cap + 16, TID_HOST);
}

static U32 cap_new(Interp *I, U32 size, U32 sys, U32 field)
{
    U32 c = host_alloc(I, size);
    host_ref(I->segs[SEG_HOST].mem + sys + field, c);
    return c;
}

void host_system(Interp *I, int argc, char **argv, int test, U8 *sysref)
{
    U32 sys = host_alloc(I, 152), c, i;     /* random (offset 136) stays 0: stage0 is frozen */
    U8 *m;
    /* args */
    if (!test && argc > 0) {
        U32 arr = host_alloc(I, (U32)argc * 24);
        for (i = 0; i < (U32)argc; i++) {
            U32 n = (U32)strlen(argv[i]), s = host_alloc(I, n ? n : 1);
            m = I->segs[SEG_HOST].mem;
            memcpy(m + s, argv[i], n);
            host_ref(m + arr + 24 * i, s);
            wr64(m + arr + 24 * i + 16, w_k(n));
        }
        m = I->segs[SEG_HOST].mem;
        host_ref(m + sys, arr);
        wr64(m + sys + 16, w_k((unsigned long)argc));
    }
    c = cap_new(I, 48, sys, 24);     /* resize (offset 40) stays none */
    put_data(I, c, HO_ALLOC, test ? I->owner : 0);
    m = I->segs[SEG_HOST].mem;
    put_fn(m + c + 24, HFN_ALLOC);
    put_fn(m + c + 32, HFN_FREE);
    c = cap_new(I, 32, sys, 40);
    put_data(I, c, HO_STDIN, 0);
    put_fn(I->segs[SEG_HOST].mem + c + 24, HFN_READ);
    c = cap_new(I, 40, sys, 56);
    put_data(I, c, HO_STDOUT, 0);
    m = I->segs[SEG_HOST].mem;
    put_fn(m + c + 24, HFN_WRITE);
    put_fn(m + c + 32, HFN_WRITE_STR);
    c = cap_new(I, 40, sys, 72);
    put_data(I, c, HO_STDERR, 0);
    m = I->segs[SEG_HOST].mem;
    put_fn(m + c + 24, HFN_WRITE);
    put_fn(m + c + 32, HFN_WRITE_STR);
    c = cap_new(I, 104, sys, 88);     /* stat, mkdir, rename stay none */
    put_data(I, c, HO_FS, 0);
    m = I->segs[SEG_HOST].mem;
    for (i = 0; i < 7; i++)
        put_fn(m + c + 24 + 8 * i, HFN_OPEN + (int)i);
    c = cap_new(I, 48, sys, 104);     /* sleep stays none */
    put_data(I, c, HO_CLOCK, 0);
    m = I->segs[SEG_HOST].mem;
    put_fn(m + c + 24, HFN_MONO);
    put_fn(m + c + 32, HFN_WALL);
    c = cap_new(I, 48, sys, 120);     /* spawn, wait stay none */
    put_data(I, c, HO_PROC, 0);
    put_fn(I->segs[SEG_HOST].mem + c + 24, HFN_ENV);
    host_ref(sysref, sys);
}

void host_close_files(Interp *I)
{
    U32 i;
    for (i = 1; i < 64; i++)
        if (I->files[i]) {
            fclose((FILE *)I->files[i]);
            I->files[i] = 0;
        }
}

/* ---- #foreign ---- */

static const char *const foreign_names[] = { "strlen", "memcpy", "memset", "puts", "putchar", "abs" };

int host_foreign_index(const char *name, U32 len)
{
    U32 i;
    const char *colon = 0;
    for (i = 0; i < len; i++)
        if (name[i] == ':')
            colon = name + i;
    if (colon) {
        len -= (U32)(colon + 1 - name);
        name = colon + 1;
    }
    for (i = 0; i < sizeof foreign_names / sizeof foreign_names[0]; i++)
        if (strlen(foreign_names[i]) == len && memcmp(foreign_names[i], name, len) == 0)
            return (int)i;
    return -1;
}

static U32 c_strlen(Interp *I, W64 p)
{
    U32 n = 0;
    while (*vptr(I, w_add(p, w_k(n)), 1))
        n++;
    return n;
}

void host_foreign_call(Interp *I, int idx, U8 **a, U8 *res)
{
    switch (idx) {
    case 0:
        set_reg_w(res, w_k(c_strlen(I, reg_w(a[0]))));
        break;
    case 1: case 2: {
        W64 n = reg_w(a[2]);
        U32 len = w_lo(n);
        if (w_hi(n))
            itrap(I, "invalid access", I->cur_site, "%s of more than 4 GiB", idx == 1 ? "memcpy" : "memset");
        if (len) {
            if (idx == 1)
                memmove(vptr(I, reg_w(a[0]), len), vptr(I, reg_w(a[1]), len), len);
            else
                memset(vptr(I, reg_w(a[0]), len), (int)(w_lo(reg_w(a[1])) & 0xFF), len);
        }
        if (res)
            set_reg_w(res, reg_w(a[0]));
        break;
    }
    case 3: {
        U32 n = c_strlen(I, reg_w(a[0]));
        U8 nl[1], e[16];
        nl[0] = '\n';
        out_bytes(I, HO_STDOUT, n ? vptr(I, reg_w(a[0]), n) : nl, n, e);
        out_bytes(I, HO_STDOUT, nl, 1, e);
        if (res)
            set_reg_w(res, w_k(1));
        break;
    }
    case 4: {
        U8 ch[1], e[16];
        ch[0] = (U8)(w_lo(reg_w(a[0])) & 0xFF);
        out_bytes(I, HO_STDOUT, ch, 1, e);
        if (res)
            set_reg_w(res, reg_w(a[0]));
        break;
    }
    default: {
        W64 v = reg_w(a[0]);
        if (res)
            set_reg_w(res, w_is_neg(v) ? w_sub(w_k(0), v) : v);
    }
    }
}
