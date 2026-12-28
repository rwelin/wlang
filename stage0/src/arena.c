/* arena.c - chunked bump allocator. */
#include <string.h>
#include <stdlib.h>
#include "arena.h"

/* Header of a chunk; the union forces maximal alignment of the data that
 * follows it. */
union ArenaAlign {
    long l;
    double d;
    void *p;
};

struct ArenaChunk {
    ArenaChunk *next;
    size_t size, used;
    union ArenaAlign align[1];  /* data starts here */
};

#define ALIGN_UP(n) (((n) + sizeof(union ArenaAlign) - 1) & ~(sizeof(union ArenaAlign) - 1))

void *arena_alloc(Arena *a, size_t n)
{
    ArenaChunk *c = a->head;
    void *p;
    n = ALIGN_UP(n);
    if (!c || c->size - c->used < n) {
        size_t sz = a->chunk_size ? a->chunk_size : 65536;
        if (sz < n)
            sz = n;
        c = (ArenaChunk *)xmalloc(sizeof(ArenaChunk) + sz);
        c->size = sz;
        c->used = 0;
        c->next = a->head;
        a->head = c;
    }
    p = (char *)c->align + c->used;
    c->used += n;
    return p;
}

char *arena_dup(Arena *a, const char *s, size_t n)
{
    char *d = (char *)arena_alloc(a, n + 1);
    memcpy(d, s, n);
    d[n] = 0;
    return d;
}

void arena_free(Arena *a)
{
    ArenaChunk *c = a->head, *next;
    while (c) {
        next = c->next;
        free(c);
        c = next;
    }
    a->head = 0;
}
