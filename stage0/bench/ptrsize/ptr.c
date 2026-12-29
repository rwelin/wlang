/* Pointer-size experiment (docs/design.md, open question "checked
 * reference size"): the hot loops of binary_trees.w, linked_list.w and
 * tree_map.w, graph.w written by hand in C with three reference representations,
 * selected at compile time by REP:
 *
 *   REP=1  16-byte checked reference {addr, gen, hoff} (the v0 layout):
 *          header at addr - hoff, generation compared on every access
 *   REP=2  8-byte checked reference: 48-bit address | 16-bit generation;
 *          the header is found by masking: blocks of a size class S (a
 *          power of two) are S-aligned inside 64 KiB-aligned pages whose
 *          first word holds S, so header = addr & ~(S - 1); blocks over
 *          32 KiB live in a separate region with a page map (one range
 *          compare decides which lookup applies)
 *   REP=5  like REP=2, but size classes are multiples of 16 up to 1 KiB
 *          (no power-of-two rounding): header = page + (offset / S) * S,
 *          the division by a reciprocal stored in the page
 *   REP=3  raw C pointers, no checks, malloc/free
 *   REP=4  raw C pointers, no checks, the free-list allocator of REP 1
 *          without headers (sized free)
 *
 * REP 1 and 2 use the same kind of allocator (16-byte header in front of
 * the payload, per-class free lists, generation bumped on free, free
 * checks the generation) and the same checks (generation on every
 * dereference, overflow-checked arithmetic); only the reference size and
 * the header lookup differ.  Usage: ptr binary_trees|linked_list|tree_map|graph
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef unsigned int u32;
typedef unsigned long u64;      /* LP64 */
typedef long i64;

static void trap(const char *what)
{
    fflush(stdout);
    fprintf(stderr, "trap: %s\n", what);
    abort();
}

#if REP == 3
#define CK_ADD(d, a, b) ((d) = (a) + (b))
#else
#define CK_ADD(d, a, b) do { if (__builtin_add_overflow((a), (b), &(d))) trap("overflow"); } while (0)
#endif

/* ---------------- references and the allocator ---------------- */
#if REP == 1
typedef struct ref { unsigned char *addr; u32 gen, hoff; } ref;
static const ref NIL = {0, 0, 0};
#define IS_NIL(r) ((r).addr == 0)
#define HDR(r) ((r).addr - (r).hoff)
#define CHECK(r) do { if (*(u32 *)HDR(r) != (r).gen) trap("stale reference"); } while (0)
#define PTR(T, r) ((T *)(r).addr)
/* blocks: [gen u32, flags u32, size u64][payload], classes of 16 bytes */
static unsigned char *freel[64];
static unsigned char *chunk, *chunk_end;
static ref alloc_ref(size_t n)
{
    size_t b = (n + 16 + 15) & ~(size_t)15, c = b / 16;
    unsigned char *h;
    ref r;
    if (c >= 64) {
        /* large: its own malloc, never reused */
        h = (unsigned char *)calloc(1, n + 16);
        if (!h) trap("out of memory");
        *(u32 *)h = 1;
        *(u32 *)(h + 4) = 2 | 8;
        *(u64 *)(h + 8) = n;
        r.addr = h + 16;
        r.gen = 1;
        r.hoff = 16;
        return r;
    }
    h = freel[c];
    if (h) {
        freel[c] = *(unsigned char **)(h + 16);
    } else {
        if (!chunk || (size_t)(chunk_end - chunk) < b) {
            chunk = (unsigned char *)malloc(1 << 20);
            if (!chunk) trap("out of memory");
            chunk_end = chunk + (1 << 20);
        }
        h = chunk;
        chunk += b;
        *(u32 *)h = 1;
    }
    *(u32 *)(h + 4) = 2;
    *(u64 *)(h + 8) = n;
    memset(h + 16, 0, n);
    r.addr = h + 16;
    r.gen = *(u32 *)h;
    r.hoff = 16;
    return r;
}
static void free_ref(ref r)
{
    unsigned char *h = HDR(r);
    size_t c = ((size_t)*(u64 *)(h + 8) + 16 + 15) / 16;
    CHECK(r);
    if (r.hoff != 16) trap("bad free");
    *(u32 *)h += 1;
    if (c >= 64)
        return;
    *(unsigned char **)(h + 16) = freel[c];
    freel[c] = h;
}
#elif REP == 2 || REP == 5
typedef u64 ref;
#define NIL ((ref)0)
#define IS_NIL(r) ((r) == 0)
#define ADDR(r) ((unsigned char *)((r) & 0xFFFFFFFFFFFFUL))
#define PAGE(p) ((unsigned char *)((u64)(p) & ~(u64)0xFFFF))
/* large blocks (> 32 KiB) live in their own region, 64 KiB-aligned, with
 * a map from each of its pages to the block's first page */
#define LSIZE ((size_t)1 << 30)
static unsigned char *lbase, *lcur;
static u32 *lmap;
#define HDR(r) hdr_of(ADDR(r))
static unsigned char *hdr_of(unsigned char *p)
{
    if ((size_t)(p - lbase) < LSIZE)
        return lbase + ((size_t)lmap[(size_t)(p - lbase) >> 16] << 16);
#if REP == 2
    return (unsigned char *)((u64)p & ~(u64)(*(u32 *)PAGE(p) - 1));
#else
    {
        unsigned char *pg = PAGE(p);
        u64 off = (u64)(p - pg);
        return pg + ((off * ((u32 *)pg)[1]) >> 32) * ((u32 *)pg)[0];
    }
#endif
}
#define CHECK(r) do { if ((*(u32 *)HDR(r) & 0xFFFF) != (u32)((r) >> 48)) trap("stale reference"); } while (0)
#define PTR(T, r) ((T *)ADDR(r))
/* 64 KiB pages of one class S (32 ... 32768): the first block holds the
 * page's S; blocks: [gen u32, flags u32, size u64][payload] */
static unsigned char *freel[80], *pagecur[80], *pageend[80];
/* class c and its block size: REP 2 powers of two from 32; REP 5
 * multiples of 16 from 32 to 1024, then powers of two */
static size_t cls_size(int c)
{
#if REP == 5
    if (c < 63) return 32 + 16 * (size_t)c;
    return (size_t)2048 << (c - 63);
#else
    return (size_t)32 << c;
#endif
}
static unsigned char *pages, *pages_end;
static unsigned char *new_page(void)
{
    if (pages == pages_end) {
        /* 63 aligned pages per 4 MiB malloc */
        unsigned char *raw = (unsigned char *)malloc((size_t)64 << 16);
        if (!raw) trap("out of memory");
        pages = PAGE(raw + 65535);
        pages_end = pages + ((size_t)63 << 16);
    }
    pages += 65536;
    return pages - 65536;
}
static ref alloc_ref(size_t n)
{
    size_t s = 32;
    int c = 0;
    unsigned char *h;
    if (n + 16 > 32768) {
        size_t np = (n + 16 + 65535) >> 16, k;
        if (!lbase) {
            unsigned char *raw = (unsigned char *)malloc(LSIZE + 65536);
            lmap = (u32 *)calloc(LSIZE >> 16, sizeof(u32));
            if (!raw || !lmap) trap("out of memory");
            lbase = lcur = PAGE(raw + 65535);
        }
        if ((size_t)(lcur - lbase) + (np << 16) > LSIZE) trap("out of memory");
        h = lcur;
        for (k = 0; k < np; k++)
            lmap[((size_t)(h - lbase) >> 16) + k] = (u32)((size_t)(h - lbase) >> 16);
        lcur += np << 16;
        *(u32 *)h = 1;
        *(u32 *)(h + 4) = 2 | 8;
        *(u64 *)(h + 8) = n;
        memset(h + 16, 0, n);
        return (u64)(h + 16) | ((u64)1 << 48);
    }
    while ((s = cls_size(c)) < n + 16) c++;
    h = freel[c];
    if (h) {
        freel[c] = *(unsigned char **)(h + 16);
    } else {
        if (pagecur[c] == pageend[c]) {
            unsigned char *pg = new_page();
            *(u32 *)pg = (u32)s;
            ((u32 *)pg)[1] = (u32)(0xFFFFFFFFUL / s + 1);   /* reciprocal: exact for offsets < 64 KiB */
            pagecur[c] = pg + s;
            pageend[c] = pg + s * (65536 / s);
        }
        h = pagecur[c];
        pagecur[c] += s;
        *(u32 *)h = 1;
    }
    *(u32 *)(h + 4) = 2;
    *(u64 *)(h + 8) = n;
    memset(h + 16, 0, n);
    return (u64)(h + 16) | ((u64)(*(u32 *)h & 0xFFFF) << 48);
}
static void free_ref(ref r)
{
    unsigned char *h = HDR(r);
    u32 s;
    int c = 0;
    CHECK(r);
    s = *(u32 *)PAGE(h);
    if (ADDR(r) != h + 16) trap("bad free");
    if ((size_t)(h - lbase) < LSIZE) {
        *(u32 *)h += 1;
        return;     /* large: never reused */
    }
    while (cls_size(c) < s) c++;
    *(u32 *)h = (*(u32 *)h + 1) & 0xFFFF ? *(u32 *)h + 1 : 1;
    *(unsigned char **)(h + 16) = freel[c];
    freel[c] = h;
}
#elif REP == 4
typedef void *ref;
#define NIL ((ref)0)
#define IS_NIL(r) ((r) == 0)
#define CHECK(r) ((void)0)
#define PTR(T, r) ((T *)(r))
/* the free-list allocator of REP 1 without headers (sized free) */
static unsigned char *freel[64];
static unsigned char *chunk, *chunk_end;
static ref alloc_ref(size_t n)
{
    size_t b = (n + 15) & ~(size_t)15, c = b / 16;
    unsigned char *h;
    if (c >= 64) {
        h = (unsigned char *)calloc(1, n);
        if (!h) trap("out of memory");
        return h;
    }
    h = freel[c];
    if (h) {
        freel[c] = *(unsigned char **)h;
    } else {
        if (!chunk || (size_t)(chunk_end - chunk) < b) {
            chunk = (unsigned char *)malloc(1 << 20);
            if (!chunk) trap("out of memory");
            chunk_end = chunk + (1 << 20);
        }
        h = chunk;
        chunk += b;
    }
    memset(h, 0, n);
    return h;
}
#define free_ref(r) free_sized(r, sizeof *PTR(FREE_T, r))
static void free_sized(ref r, size_t n)
{
    size_t c = ((n + 15) & ~(size_t)15) / 16;
    if (c >= 64) {
        free(r);
        return;
    }
    *(unsigned char **)r = freel[c];
    freel[c] = (unsigned char *)r;
}
#else
typedef void *ref;
#define NIL ((ref)0)
#define IS_NIL(r) ((r) == 0)
#define CHECK(r) ((void)0)
#define PTR(T, r) ((T *)(r))
static ref alloc_ref(size_t n)
{
    void *p = calloc(1, n);
    if (!p) trap("out of memory");
    return p;
}
static void free_ref(ref r) { free(r); }
#endif

/* ---------------- binary_trees ---------------- */
typedef struct tnode { ref left, right; } tnode;

static ref bt_make(int d)
{
    ref n = alloc_ref(sizeof(tnode));
    if (d > 0) {
        ref l = bt_make(d - 1), r = bt_make(d - 1);
        CHECK(n);
        PTR(tnode, n)->left = l;
        PTR(tnode, n)->right = r;
    }
    return n;
}

static i64 bt_check(ref n)
{
    i64 c = 1, x;
    ref l, r;
    CHECK(n);
    l = PTR(tnode, n)->left;
    if (!IS_NIL(l)) { x = bt_check(l); CK_ADD(c, c, x); }
    CHECK(n);
    r = PTR(tnode, n)->right;
    if (!IS_NIL(r)) { x = bt_check(r); CK_ADD(c, c, x); }
    return c;
}

#define FREE_T tnode
static void bt_release(ref n)
{
    ref l, r;
    CHECK(n);
    l = PTR(tnode, n)->left;
    if (!IS_NIL(l)) bt_release(l);
    CHECK(n);
    r = PTR(tnode, n)->right;
    if (!IS_NIL(r)) bt_release(r);
    free_ref(n);
}

static i64 binary_trees(void)
{
    int max_depth = 16, d;
    ref long_lived = bt_make(max_depth);
    i64 total = 0, x;
    for (d = 4; d <= max_depth; d += 2) {
        long iters = 1L << (max_depth - d + 4), i;
        for (i = 0; i < iters; i++) {
            ref t = bt_make(d);
            x = bt_check(t);
            CK_ADD(total, total, x);
            bt_release(t);
        }
    }
    x = bt_check(long_lived);
    CK_ADD(total, total, x);
    bt_release(long_lived);
    return total;
}

/* ---------------- linked_list ---------------- */
typedef struct lnode { i64 value; ref next; } lnode;

#undef FREE_T
#define FREE_T lnode
static i64 linked_list(void)
{
    ref head = NIL, cur;
    i64 total = 0, i, round;
    for (i = 0; i < 1000000; i++) {
        ref p = alloc_ref(sizeof(lnode));
        CHECK(p);
        PTR(lnode, p)->value = i & 1023;
        PTR(lnode, p)->next = head;
        head = p;
    }
    for (round = 0; round < 50; round++) {
        for (cur = head; !IS_NIL(cur);) {
            i64 v;
            CHECK(cur);
            CK_ADD(v, PTR(lnode, cur)->value, round);
            CK_ADD(total, total, v);
            CHECK(cur);
            cur = PTR(lnode, cur)->next;
        }
    }
    for (cur = head; !IS_NIL(cur);) {
        ref p = cur;
        CHECK(cur);
        cur = PTR(lnode, cur)->next;
        free_ref(p);
    }
    return total;
}

/* ---------------- tree_map ---------------- */
typedef struct mnode { u64 key; i64 value; ref left, right; } mnode;

static void tm_insert(ref *root, u64 key, i64 value)
{
    ref *link = root, p;
    while (!IS_NIL(*link)) {
        ref n = *link;
        CHECK(n);
        if (key == PTR(mnode, n)->key) { PTR(mnode, n)->value = value; return; }
        CHECK(n);
        link = key < PTR(mnode, n)->key ? &PTR(mnode, n)->left : &PTR(mnode, n)->right;
    }
    p = alloc_ref(sizeof(mnode));
    CHECK(p);
    PTR(mnode, p)->key = key;
    PTR(mnode, p)->value = value;
    *link = p;
}

static i64 tm_lookup(ref cur, u64 key)
{
    while (!IS_NIL(cur)) {
        CHECK(cur);
        if (key == PTR(mnode, cur)->key) return PTR(mnode, cur)->value;
        CHECK(cur);
        cur = key < PTR(mnode, cur)->key ? PTR(mnode, cur)->left : PTR(mnode, cur)->right;
    }
    return -1;
}

static i64 tm_sum(ref t)
{
    i64 s, x;
    if (IS_NIL(t)) return 0;
    CHECK(t);
    x = tm_sum(PTR(mnode, t)->left);
    CK_ADD(s, PTR(mnode, t)->value, x);
    CHECK(t);
    x = tm_sum(PTR(mnode, t)->right);
    CK_ADD(s, s, x);
    return s;
}

#undef FREE_T
#define FREE_T mnode
static void tm_release(ref t)
{
    if (IS_NIL(t)) return;
    CHECK(t);
    tm_release(PTR(mnode, t)->left);
    CHECK(t);
    tm_release(PTR(mnode, t)->right);
    free_ref(t);
}

static void tree_map(void)
{
    ref root = NIL;
    u64 x = 88172645463325252UL;
    long n = 300000, i, found = 0, r;
    i64 s = 0, y;
    for (i = 0; i < n; i++) {
        x ^= x << 13; x ^= x >> 7; x ^= x << 17;
        tm_insert(&root, x % 1000000, i);
    }
    for (i = 0; i < 2 * n; i++) {
        x ^= x << 13; x ^= x >> 7; x ^= x << 17;
        if (tm_lookup(root, x % 1000000) >= 0) found++;
    }
    for (r = 0; r < 10; r++) { y = tm_sum(root); CK_ADD(s, s, y); }
    tm_release(root);
    printf("%ld %ld\n", found, s);
}

/* ---------------- graph ---------------- */
#if REP == 1
typedef struct slice { unsigned char *addr; u32 gen, hoff; u64 len; } slice;
#define SL_REF(r, n) slice_of(r, n)
static slice slice_of(ref r, u64 n) { slice s; s.addr = r.addr; s.gen = r.gen; s.hoff = r.hoff; s.len = n; return s; }
static ref sl_ref(slice s) { ref r; r.addr = s.addr; r.gen = s.gen; r.hoff = s.hoff; return r; }
#else
typedef struct slice { ref p; u64 len; } slice;
static slice slice_of(ref r, u64 n) { slice s; s.p = r; s.len = n; return s; }
static ref sl_ref(slice s) { return s.p; }
#endif
#if REP == 4
#define FREE_N(r, n) free_sized(r, n)
#else
#define FREE_N(r, n) free_ref(r)
#endif
typedef struct gnode { i64 mark; slice edges; } gnode;
/* element i of a slice of references: bounds and generation checks */
static ref sl_at(slice s, u64 i)
{
    ref r = sl_ref(s);
#if REP != 3 && REP != 4
    if (i >= s.len) trap("bounds");
    CHECK(r);
#endif
    return PTR(ref, r)[i];
}
static void sl_set(slice s, u64 i, ref v)
{
    ref r = sl_ref(s);
#if REP != 3 && REP != 4
    if (i >= s.len) trap("bounds");
    CHECK(r);
#endif
    PTR(ref, r)[i] = v;
}

static i64 graph(void)
{
    long n = 200000, deg = 8, i, j, round;
    slice nodes = slice_of(alloc_ref(n * sizeof(ref)), n), queue;
    u64 x = 88172645463325252UL;
    i64 total = 0;
    for (i = 0; i < n; i++)
        sl_set(nodes, i, alloc_ref(sizeof(gnode)));
    for (i = 0; i < n; i++) {
        slice e = slice_of(alloc_ref(deg * sizeof(ref)), deg);
        ref p;
        for (j = 0; j < deg; j++) {
            x ^= x << 13; x ^= x >> 7; x ^= x << 17;
            sl_set(e, j, sl_at(nodes, x % (u64)n));
        }
        p = sl_at(nodes, i);
        CHECK(p);
        PTR(gnode, p)->edges = e;
    }
    queue = slice_of(alloc_ref(n * sizeof(ref)), n);
    for (round = 0; round < 20; round++) {
        ref start = sl_at(nodes, round * 7);
        long head = 0, tail = 1;
        CHECK(start);
        PTR(gnode, start)->mark = round + 1;
        sl_set(queue, 0, start);
        while (head < tail) {
            ref p = sl_at(queue, head);
            slice e;
            u64 k;
            head++;
            CHECK(p);
            e = PTR(gnode, p)->edges;
            for (k = 0; k < e.len; k++) {
                ref q = sl_at(e, k);
                CHECK(q);
                if (PTR(gnode, q)->mark != round + 1) {
                    PTR(gnode, q)->mark = round + 1;
                    sl_set(queue, tail, q);
                    tail++;
                }
            }
        }
        CK_ADD(total, total, tail);
    }
    for (i = 0; i < n; i++) {
        ref p = sl_at(nodes, i);
        CHECK(p);
        FREE_N(sl_ref(PTR(gnode, p)->edges), deg * sizeof(ref));
        FREE_N(p, sizeof(gnode));
    }
    FREE_N(sl_ref(nodes), n * sizeof(ref));
    FREE_N(sl_ref(queue), n * sizeof(ref));
    return total;
}

int main(int argc, char **argv)
{
    if (argc < 2) return 2;
    if (strcmp(argv[1], "binary_trees") == 0) printf("%ld\n", binary_trees());
    else if (strcmp(argv[1], "linked_list") == 0) printf("%ld\n", linked_list());
    else if (strcmp(argv[1], "tree_map") == 0) tree_map();
    else if (strcmp(argv[1], "graph") == 0) printf("%ld\n", graph());
    else return 2;
    return 0;
}
