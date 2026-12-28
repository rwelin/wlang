/* intern.h - identifier interning.
 *
 * Every distinct byte string gets a dense id starting at 1 (0 means "no
 * name").  Ids 1..NUM_KEYWORDS are the keywords, in the order of the keyword
 * token kinds (see token.h), so the lexer turns an interned identifier into a
 * keyword with one comparison.  Interned strings live in an arena and are
 * NUL-terminated.
 */
#ifndef W_INTERN_H
#define W_INTERN_H

#include "base.h"
#include "arena.h"

typedef struct Interner {
    Str *strs;      /* strs[id], id 0 unused */
    U32 *hashes;    /* hashes[id] */
    U32 n, cap;     /* n = next id */
    U32 *table;     /* open addressing: 0 = empty, else id */
    U32 tmask;      /* table size - 1 (power of two) */
    Arena arena;
} Interner;

void intern_init(Interner *in);
void intern_free(Interner *in);

/* FNV-1a over the bytes; exposed so the lexer can hash while scanning. */
#define INTERN_HASH_INIT 2166136261UL
#define INTERN_HASH_STEP(h, c) ((((h) ^ (U32)(c)) * 16777619UL) & 0xFFFFFFFFUL)

U32 intern_hashed(Interner *in, const char *s, U32 len, U32 hash);
U32 intern(Interner *in, const char *s, U32 len);
U32 intern_cstr(Interner *in, const char *s);

#define intern_str(in, id) ((in)->strs[(id)])

#endif
