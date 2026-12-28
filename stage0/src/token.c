/* token.c - token kind names. */
#include "token.h"

const char *const tok_names[] = {
    "end of file", "beginning of file", "identifier", "integer literal",
    "float literal", "character literal", "string literal", ";",
    "(", ")", "[", "]", "{", "}",
    ",", ":", "::", ":=", "=", "$",
    ".", "..", ".*", ".{", "->", "?",
    "+", "-", "*", "/", "%",
    "+%", "-%", "*%",
    "&", "|", "^", "~", "!",
    "<<", ">>", "&&", "||",
    "==", "!=", "<", "<=", ">", ">=",
    "+=", "-=", "*=", "/=", "%=",
    "+%=", "-%=", "*%=",
    "&=", "|=", "^=", "<<=", ">>=",
    "assert", "audit", "break", "case", "continue", "defer", "distinct",
    "else", "ensures", "enum", "error", "false", "fn", "for",
    "if", "import", "in", "none", "parallel", "pub", "reduce",
    "requires", "return", "struct", "switch", "test", "true", "union",
    "unsafe", "while", "worker",
    "#run", "#unchecked", "#insert", "#system",
    "#foreign", "#export", "#zone", "#count"
};

const char *const keyword_names[] = {
    "assert", "audit", "break", "case", "continue", "defer", "distinct",
    "else", "ensures", "enum", "error", "false", "fn", "for",
    "if", "import", "in", "none", "parallel", "pub", "reduce",
    "requires", "return", "struct", "switch", "test", "true", "union",
    "unsafe", "while", "worker"
};

/* Compile-time check that the tables match the enum. */
typedef char tok_names_size_check[(sizeof tok_names / sizeof tok_names[0] == T_COUNT) ? 1 : -1];
typedef char keyword_names_size_check[(sizeof keyword_names / sizeof keyword_names[0] == NUM_KEYWORDS) ? 1 : -1];
