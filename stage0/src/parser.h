/* parser.h - spec section 3.
 *
 * parse_file builds f->ast from f->toks (lex_file must have succeeded).
 * It is a recursive-descent LL(1) parser with no symbol table.  It accepts
 * the whole grammar of spec 3 (rejecting [later] features is the checker's
 * job), applies the type-context rules of 3.4 and checks the SimpleStmt
 * shape restrictions of 3.2.  It stops at the first syntax error, reports it
 * through diag_error and returns 0; returns 1 on success.
 */
#ifndef W_PARSER_H
#define W_PARSER_H

#include "file.h"

int parse_file(Ctx *ctx, File *f);

/* First token of the expression or statement rooted at node n (the node's
 * own tok is the operator for binary/postfix nodes). */
U32 ast_first_tok(const Ast *ast, U32 n);

#endif
