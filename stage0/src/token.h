/* token.h - token kinds and the token record.
 *
 * The lexer produces a flat array of Token for a whole file, preceded by a
 * T_BOF token (index 0, so that token index 0 can mean "none" elsewhere) and
 * terminated by T_EOF.
 */
#ifndef W_TOKEN_H
#define W_TOKEN_H

#include "base.h"

enum TokKind {
    T_EOF,
    T_BOF,
    T_IDENT,        /* aux = interned name id */
    T_INT,          /* aux = index into File.ints */
    T_FLOAT,        /* aux unused; the value is the source text */
    T_CHAR,         /* aux = Unicode code point */
    T_STRING,       /* aux = index into File.strs (decoded value); raw strings too */
    T_SEMI,         /* flags & TF_AUTO if inserted automatically */

    /* punctuation */
    T_LPAREN, T_RPAREN, T_LBRACK, T_RBRACK, T_LBRACE, T_RBRACE,
    T_COMMA, T_COLON, T_COLON2, T_DEFINE, T_ASSIGN, T_DOLLAR,
    T_DOT, T_DOTDOT, T_DOTSTAR, T_DOTBRACE, T_ARROW, T_QUESTION,

    /* operators */
    T_PLUS, T_MINUS, T_STAR, T_SLASH, T_PERCENT,
    T_PLUSPCT, T_MINUSPCT, T_STARPCT,
    T_AMP, T_PIPE, T_CARET, T_TILDE, T_BANG,
    T_SHL, T_SHR, T_ANDAND, T_OROR,
    T_EQ, T_NE, T_LT, T_LE, T_GT, T_GE,

    /* compound assignment (keep in this order; see ASSIGN_OP_BASE) */
    T_PLUS_ASSIGN, T_MINUS_ASSIGN, T_STAR_ASSIGN, T_SLASH_ASSIGN, T_PERCENT_ASSIGN,
    T_PLUSPCT_ASSIGN, T_MINUSPCT_ASSIGN, T_STARPCT_ASSIGN,
    T_AMP_ASSIGN, T_PIPE_ASSIGN, T_CARET_ASSIGN, T_SHL_ASSIGN, T_SHR_ASSIGN,

    /* keywords: alphabetical, same order as keyword_names[]; interned
     * identifier id i (1-based) is keyword T_KW_FIRST + i - 1 */
    T_ASSERT, T_AUDIT, T_BREAK, T_CASE, T_CONTINUE, T_DEFER, T_DISTINCT,
    T_ELSE, T_ENSURES, T_ENUM, T_ERROR, T_FALSE, T_FN, T_FOR,
    T_IF, T_IMPORT, T_IN, T_NONE, T_PARALLEL, T_PUB, T_REDUCE,
    T_REQUIRES, T_RETURN, T_STRUCT, T_SWITCH, T_TEST, T_TRUE, T_UNION,
    T_UNSAFE, T_WHILE, T_WORKER,

    /* directives */
    T_HASH_RUN, T_HASH_UNCHECKED, T_HASH_INSERT, T_HASH_SYSTEM,
    T_HASH_FOREIGN, T_HASH_EXPORT, T_HASH_ZONE, T_HASH_COUNT,

    T_COUNT
};

#define T_KW_FIRST T_ASSERT
#define T_KW_LAST T_WORKER
#define NUM_KEYWORDS (T_KW_LAST - T_KW_FIRST + 1)

/* Token.flags */
#define TF_AUTO 1   /* automatic semicolon */

typedef struct Token {
    U32 off;    /* byte offset of the first byte in the file */
    U32 len;    /* length in bytes (0 for automatic ';' and EOF) */
    U32 aux;    /* kind-specific payload, see enum TokKind */
    U8 kind;
    U8 flags;
} Token;

/* Spelling of a token kind: "(" for T_LPAREN, "while" for T_WHILE,
 * "identifier" for T_IDENT, ... */
extern const char *const tok_names[];
/* Keyword spellings, index 0 = T_KW_FIRST. */
extern const char *const keyword_names[];

#endif
