/* intern.c - open-addressing hash table of identifiers. */
#include <string.h>
#include <stdlib.h>
#include "intern.h"

void intern_init(Interner *in)
{
    U32 size = 4096;
    in->n = 1;
    in->cap = 1024;
    in->strs = (Str *)xmalloc(in->cap * sizeof(Str));
    in->hashes = (U32 *)xmalloc(in->cap * sizeof(U32));
    in->strs[0].p = "";
    in->strs[0].len = 0;
    in->hashes[0] = 0;
    in->table = (U32 *)xmalloc(size * sizeof(U32));
    memset(in->table, 0, size * sizeof(U32));
    in->tmask = size - 1;
    in->arena.head = 0;
    in->arena.chunk_size = 0;
}

void intern_free(Interner *in)
{
    free(in->strs);
    free(in->hashes);
    free(in->table);
    arena_free(&in->arena);
}

static void rehash(Interner *in)
{
    U32 size = (in->tmask + 1) * 2, i, id;
    U32 *t = (U32 *)xmalloc(size * sizeof(U32));
    memset(t, 0, size * sizeof(U32));
    for (id = 1; id < in->n; id++) {
        i = in->hashes[id] & (size - 1);
        while (t[i])
            i = (i + 1) & (size - 1);
        t[i] = id;
    }
    free(in->table);
    in->table = t;
    in->tmask = size - 1;
}

U32 intern_hashed(Interner *in, const char *s, U32 len, U32 hash)
{
    U32 i = hash & in->tmask, id;
    for (;;) {
        id = in->table[i];
        if (!id)
            break;
        if (in->hashes[id] == hash && in->strs[id].len == len &&
            memcmp(in->strs[id].p, s, len) == 0)
            return id;
        i = (i + 1) & in->tmask;
    }
    /* insert */
    if (in->n == in->cap) {
        U32 c = in->cap;
        in->strs = (Str *)grow_array(in->strs, &c, in->n + 1, sizeof(Str));
        c = in->cap;
        in->hashes = (U32 *)grow_array(in->hashes, &c, in->n + 1, sizeof(U32));
        in->cap = c;
    }
    id = in->n++;
    in->strs[id].p = arena_dup(&in->arena, s, len);
    in->strs[id].len = len;
    in->hashes[id] = hash;
    in->table[i] = id;
    if (in->n * 2 > in->tmask + 1)
        rehash(in);
    return id;
}

U32 intern(Interner *in, const char *s, U32 len)
{
    U32 h = INTERN_HASH_INIT, i;
    for (i = 0; i < len; i++)
        h = INTERN_HASH_STEP(h, (U8)s[i]);
    return intern_hashed(in, s, len, h);
}

U32 intern_cstr(Interner *in, const char *s)
{
    return intern(in, s, (U32)strlen(s));
}
