/* C side of tests/c_interop/layout.w (C89). */
#include <stddef.h>
#include <stdio.h>

struct inner { unsigned char tag; float v; };
struct rec {
    unsigned char a;
    long b;
    unsigned short c;
    short d[3];
    struct inner e;
    unsigned char f;            /* W bool: one byte, 0 or 1 */
    double g;
    unsigned char h;            /* enum u8 */
    void *i;
    int j;
};
struct pair { int x; double y; };

#define CHECK(c) do { if (!(c)) { printf("harness: %s failed\n", #c); return __LINE__; } } while (0)

int h_check_layout(void *p, size_t size, size_t align)
{
    struct rec *r = (struct rec *)p;
    struct { char c; struct rec r; } al;
    CHECK(size == sizeof(struct rec));
    CHECK(align == offsetof(struct { char c; struct rec r; }, r));
    (void)al;
    CHECK(offsetof(struct rec, b) == 8 && offsetof(struct rec, c) == 16 && offsetof(struct rec, d) == 18);
    CHECK(offsetof(struct rec, e) == 24 && offsetof(struct rec, f) == 32 && offsetof(struct rec, g) == 40);
    CHECK(offsetof(struct rec, h) == 48 && offsetof(struct rec, i) == 56 && offsetof(struct rec, j) == 64);
    CHECK(r->a == 200 && r->b == -5000000000L && r->c == 65000);
    CHECK(r->d[0] == -1 && r->d[1] == 2 && r->d[2] == -3);
    CHECK(r->e.tag == 9 && r->e.v == 0.5f && r->f == 1 && r->g == 2.75 && r->h == 2);
    CHECK(r->i == p && r->j == -77);
    return 0;
}

double h_sum_pair(struct pair p) { return p.x + p.y; }

struct pair h_make_pair(int x, double y)
{
    struct pair p;
    p.x = x;
    p.y = y;
    return p;
}

long h_rec_by_value(struct rec r) { return r.b + r.j + r.d[2] + r.a; }
