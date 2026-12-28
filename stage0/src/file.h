/* file.h - per-file compilation state and the shared context.
 *
 * A File owns everything derived from one source file: the bytes, the token
 * array, literal tables and the AST.  Everything is stored in flat arrays and
 * referenced by 32-bit indices.  The Ctx holds state shared by all files of a
 * compilation (currently the identifier interner).
 */
#ifndef W_FILE_H
#define W_FILE_H

#include "base.h"
#include "arena.h"
#include "intern.h"
#include "token.h"
#include "u64.h"
#include "ast.h"

typedef struct Ctx {
    Interner names;   /* ids 1..NUM_KEYWORDS are the keywords */
} Ctx;

typedef struct File {
    const char *path;
    const char *dpath;  /* display path (spec diag.loc.path); 0: path */
    const U8 *src;    /* source bytes; src[len] == 0 (sentinel) */
    U32 len;

    U32 *lines;       /* lines[i] = offset of the start of line i+1; lazy */
    U32 nlines;

    Token *toks;      /* toks[0] is T_BOF, toks[ntoks-1] is T_EOF */
    U32 ntoks, captoks;
    U64 *ints;        /* values of integer literals (T_INT aux) */
    U32 nints, capints;
    Str *strs;        /* decoded string literals (T_STRING aux).  A literal
                       * without escapes points into src; others into arena. */
    U32 nstrs, capstrs;
    Arena arena;      /* per-file allocations (decoded strings) */

    Ast ast;

    /* Checker annotations, parallel to ast.nodes (see check.h); allocated
     * by the checker, 0 before. */
    U32 *ann_type, *ann_val, *ann_ref;
    U8 *ann_kind, *ann_conv;
    U32 ann;          /* id of the base annotation set (check.h) */
    int broken;       /* lexing or parsing failed */
    U32 id;           /* position in the program's file list (sorts diagnostics) */
} File;

/* The display path of a file (diagnostics and traps). */
#define FILE_DPATH(f) ((f)->dpath ? (f)->dpath : (f)->path)

void ctx_init(Ctx *ctx);
void ctx_free(Ctx *ctx);

/* Initialises f over the given buffer (which must have src[len] == 0 and
 * outlive f).  Does not take ownership of path or src. */
void file_init(File *f, const char *path, const U8 *src, U32 len);
void file_free(File *f);

/* 1-based line and byte column of a byte offset. */
void file_linecol(File *f, U32 off, U32 *line, U32 *col);

#endif
