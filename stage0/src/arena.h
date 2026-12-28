/* arena.h - bump allocator.  Memory is released all at once by arena_free.
 * Pointers into an arena are stable (chunks never move). */
#ifndef W_ARENA_H
#define W_ARENA_H

#include "base.h"

typedef struct ArenaChunk ArenaChunk;

typedef struct Arena {
    ArenaChunk *head;   /* current chunk (most recent) */
    size_t chunk_size;  /* default size of new chunks; 0 means 64 KiB */
} Arena;

/* Returns n bytes aligned for any basic C type. Never fails (fatal on OOM). */
void *arena_alloc(Arena *a, size_t n);
/* Copies n bytes into the arena. */
char *arena_dup(Arena *a, const char *s, size_t n);
void arena_free(Arena *a);

#endif
