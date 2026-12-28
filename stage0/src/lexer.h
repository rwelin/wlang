/* lexer.h - spec section 2.
 *
 * lex_file tokenises a whole file into f->toks (T_BOF first, T_EOF last),
 * inserting automatic semicolons (2.11), decoding literals into f->ints /
 * f->strs and interning identifiers in ctx->names.  It stops at the first
 * lexical error, reports it through diag_error and returns 0; returns 1 on
 * success.
 */
#ifndef W_LEXER_H
#define W_LEXER_H

#include "file.h"

int lex_file(Ctx *ctx, File *f);

#endif
