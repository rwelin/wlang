/* lexer.c - see lexer.h.
 *
 * The source buffer is guaranteed to have a NUL byte at src[len], so the
 * scanner can always look one byte ahead without bounds checks; a NUL before
 * the end is an error.  Errors longjmp out of the scanner.
 */
#include <string.h>
#include <setjmp.h>
#include "lexer.h"
#include "diag.h"

/* Character classes. */
#define C_ALPHA 1   /* A-Z a-z _ */
#define C_DIGIT 2   /* 0-9 */
#define C_HEX 4     /* 0-9 a-f A-F */
#define C_IDENT (C_ALPHA | C_DIGIT)

static U8 cls[256];
/* asi[k]: an automatic ';' is inserted at a newline after token kind k. */
static U8 asi[T_COUNT];
static int tables_ready;

static void init_tables(void)
{
    int c;
    for (c = 'a'; c <= 'z'; c++)
        cls[c] = C_ALPHA;
    for (c = 'A'; c <= 'Z'; c++)
        cls[c] = C_ALPHA;
    cls['_'] = C_ALPHA;
    for (c = '0'; c <= '9'; c++)
        cls[c] = C_DIGIT | C_HEX;
    for (c = 'a'; c <= 'f'; c++)
        cls[c] |= C_HEX;
    for (c = 'A'; c <= 'F'; c++)
        cls[c] |= C_HEX;
    asi[T_IDENT] = asi[T_INT] = asi[T_FLOAT] = asi[T_CHAR] = asi[T_STRING] = 1;
    asi[T_BREAK] = asi[T_CONTINUE] = asi[T_RETURN] = 1;
    asi[T_TRUE] = asi[T_FALSE] = asi[T_NONE] = 1;
    asi[T_RPAREN] = asi[T_RBRACK] = asi[T_RBRACE] = asi[T_DOTSTAR] = 1;
    asi[T_HASH_SYSTEM] = 1;     /* an operand; see spec 2.11 */
    tables_ready = 1;
}

typedef struct Lexer {
    Ctx *ctx;
    File *f;
    const U8 *src, *end;
    U8 last;            /* kind of the last token emitted */
    jmp_buf jb;
} Lexer;

static void lex_fail(Lexer *L, const U8 *at, int code, const char *msg)
{
    diag_error(L->f, (U32)(at - L->src), code, "%s", msg);
    longjmp(L->jb, 1);
}

static void lex_failc(Lexer *L, const U8 *at, int code, const char *fmt, int c)
{
    diag_error(L->f, (U32)(at - L->src), code, fmt, c);
    longjmp(L->jb, 1);
}

static void emit(Lexer *L, int kind, const U8 *start, U32 len, U32 aux, int flags)
{
    File *f = L->f;
    Token *t;
    if (f->ntoks == f->captoks)
        f->toks = (Token *)grow_array(f->toks, &f->captoks, f->ntoks + 1, sizeof(Token));
    t = &f->toks[f->ntoks++];
    t->off = (U32)(start - L->src);
    t->len = len;
    t->aux = aux;
    t->kind = (U8)kind;
    t->flags = (U8)flags;
    L->last = (U8)kind;
}

/* An automatic ';' is positioned just after the last byte of the token
 * that caused it (lex.semi.position). */
static void emit_auto_semi(Lexer *L)
{
    const Token *last = &L->f->toks[L->f->ntoks - 1];
    emit(L, T_SEMI, L->src + last->off + last->len, 0, 0, TF_AUTO);
}

/* Decodes one UTF-8 sequence at p (p < end).  Returns its length (1-4) and
 * the code point, or 0 if the sequence is invalid: truncated, overlong,
 * a surrogate, or above U+10FFFF. */
static int utf8_decode(const U8 *p, const U8 *end, U32 *cp)
{
    U32 c = p[0], v;
    int n, i;
    if (c < 0x80) {
        *cp = c;
        return 1;
    } else if (c >= 0xC2 && c <= 0xDF) {
        n = 2;
        v = c & 0x1F;
    } else if (c >= 0xE0 && c <= 0xEF) {
        n = 3;
        v = c & 0x0F;
    } else if (c >= 0xF0 && c <= 0xF4) {
        n = 4;
        v = c & 0x07;
    } else {
        return 0;
    }
    if (end - p < n)
        return 0;
    for (i = 1; i < n; i++) {
        if ((p[i] & 0xC0) != 0x80)
            return 0;
        v = (v << 6) | (p[i] & 0x3F);
    }
    if ((n == 3 && v < 0x800) || (n == 4 && (v < 0x10000 || v > 0x10FFFF)))
        return 0;
    if (v >= 0xD800 && v <= 0xDFFF)
        return 0;
    *cp = v;
    return n;
}

static int utf8_encode(U32 cp, U8 *out)
{
    if (cp < 0x80) {
        out[0] = (U8)cp;
        return 1;
    }
    if (cp < 0x800) {
        out[0] = (U8)(0xC0 | (cp >> 6));
        out[1] = (U8)(0x80 | (cp & 0x3F));
        return 2;
    }
    if (cp < 0x10000) {
        out[0] = (U8)(0xE0 | (cp >> 12));
        out[1] = (U8)(0x80 | ((cp >> 6) & 0x3F));
        out[2] = (U8)(0x80 | (cp & 0x3F));
        return 3;
    }
    out[0] = (U8)(0xF0 | (cp >> 18));
    out[1] = (U8)(0x80 | ((cp >> 12) & 0x3F));
    out[2] = (U8)(0x80 | ((cp >> 6) & 0x3F));
    out[3] = (U8)(0x80 | (cp & 0x3F));
    return 4;
}

/* Validates one non-ASCII sequence inside a comment or literal. */
static const U8 *skip_utf8(Lexer *L, const U8 *p)
{
    U32 cp;
    int n = utf8_decode(p, L->end, &cp);
    if (!n)
        lex_fail(L, p, 101, "invalid UTF-8 sequence");
    return p + n;
}

static int hexval(int c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    return c - 'A' + 10;
}

/* Parses an escape sequence; p points at the backslash.  Stores the code
 * point and returns the position after the escape. */
static const U8 *lex_escape(Lexer *L, const U8 *p, U32 *cp)
{
    const U8 *q = p + 1;
    U32 v;
    int n;
    switch (*q) {
    case 'n': *cp = '\n'; return q + 1;
    case 'r': *cp = '\r'; return q + 1;
    case 't': *cp = '\t'; return q + 1;
    case '0': *cp = 0; return q + 1;
    case '\\': *cp = '\\'; return q + 1;
    case '\'': *cp = '\''; return q + 1;
    case '"': *cp = '"'; return q + 1;
    case 'x':
        if (!(cls[q[1]] & C_HEX) || !(cls[q[2]] & C_HEX))
            lex_fail(L, p, 125, "\\x escape needs exactly two hex digits");
        v = (U32)(hexval(q[1]) * 16 + hexval(q[2]));
        if (v > 0x7F)
            lex_fail(L, p, 125, "\\x escape must be at most \\x7F (use \\u{...} for non-ASCII)");
        *cp = v;
        return q + 3;
    case 'u':
        if (q[1] != '{')
            lex_fail(L, p, 126, "\\u escape must have the form \\u{XXXX}");
        q += 2;
        v = 0;
        n = 0;
        while (cls[*q] & C_HEX) {
            if (++n > 6)
                lex_fail(L, p, 126, "\\u{...} escape has more than 6 hex digits");
            v = v * 16 + (U32)hexval(*q);
            q++;
        }
        if (n == 0 || *q != '}')
            lex_fail(L, p, 126, "\\u escape must have the form \\u{XXXX} with 1 to 6 hex digits");
        if (v > 0x10FFFF || (v >= 0xD800 && v <= 0xDFFF))
            lex_fail(L, p, 126, "\\u{...} escape is not a Unicode scalar value");
        *cp = v;
        return q + 1;
    default:
        if (*q == '\n' || (q >= L->end))
            lex_fail(L, p, 124, "unterminated escape sequence");
        if (*q >= 0x20 && *q < 0x7F)
            lex_failc(L, p, 124, "unknown escape sequence '\\%c'", *q);
        lex_fail(L, p, 124, "unknown escape sequence");
    }
    return q; /* not reached */
}

static void add_str(Lexer *L, const U8 *tokstart, U32 toklen, const char *val, U32 vlen)
{
    File *f = L->f;
    if (f->nstrs == f->capstrs)
        f->strs = (Str *)grow_array(f->strs, &f->capstrs, f->nstrs + 1, sizeof(Str));
    f->strs[f->nstrs].p = val;
    f->strs[f->nstrs].len = vlen;
    emit(L, T_STRING, tokstart, toklen, f->nstrs, 0);
    f->nstrs++;
}

/* "..." string literal; p at the opening quote.  Returns the end.
 * Errors are reported in source order: an unterminated literal at its
 * opening quote (E0120) before anything inside it. */
static const U8 *lex_string(Lexer *L, const U8 *p)
{
    const U8 *q = p + 1, *body = q, *r;
    int escapes = 0;
    U32 cp;
    /* pass 1: find the closing quote */
    for (;;) {
        U8 c = *q;
        if (c == '"')
            break;
        if (c == '\\') {
            escapes = 1;
            if (q[1] == '\n' || q + 1 >= L->end)
                lex_fail(L, p, 120, "unterminated string literal");
            q += 2;
            continue;
        }
        if (c == '\n' || (c == '\r' && q[1] == '\n'))
            lex_fail(L, p, 120, "unterminated string literal (a string may not contain a newline; use \\n or a raw string)");
        if (c == 0 && q >= L->end)
            lex_fail(L, p, 120, "unterminated string literal");
        q++;
    }
    /* pass 2: validate the contents */
    for (r = body; r < q;) {
        U8 c = *r;
        if (c == '\\')
            r = lex_escape(L, r, &cp);
        else if (c == 0)
            lex_fail(L, r, 103, "NUL byte in source");
        else if (c == '\r')
            lex_fail(L, r, 104, "carriage return not followed by line feed");
        else if (c >= 0x80)
            r = skip_utf8(L, r);
        else
            r++;
    }
    if (!escapes) {
        add_str(L, p, (U32)(q + 1 - p), (const char *)body, (U32)(q - body));
    } else {
        /* pass 3: decode; the value is never longer than the source text */
        U8 *out = (U8 *)arena_alloc(&L->f->arena, (size_t)(q - body) + 1), *o = out;
        r = body;
        while (r < q) {
            if (*r == '\\') {
                r = lex_escape(L, r, &cp);
                o += utf8_encode(cp, o);
            } else {
                *o++ = *r++;
            }
        }
        *o = 0;
        add_str(L, p, (U32)(q + 1 - p), (const char *)out, (U32)(o - out));
    }
    return q + 1;
}

/* `...` raw string; p at the opening backtick. */
static const U8 *lex_raw_string(Lexer *L, const U8 *p)
{
    const U8 *q = p + 1, *body = q, *r;
    int crs = 0;
    for (;;) {
        U8 c = *q;
        if (c == '`')
            break;
        if (c == 0 && q >= L->end)
            lex_fail(L, p, 121, "unterminated raw string literal");
        q++;
    }
    for (r = body; r < q;) {
        U8 c = *r;
        if (c == 0)
            lex_fail(L, r, 103, "NUL byte in source");
        if (c == '\r') {
            if (r[1] != '\n')
                lex_fail(L, r, 104, "carriage return not followed by line feed");
            crs = 1;
        }
        if (c >= 0x80)
            r = skip_utf8(L, r);
        else
            r++;
    }
    if (!crs) {
        add_str(L, p, (U32)(q + 1 - p), (const char *)body, (U32)(q - body));
    } else {
        U8 *out = (U8 *)arena_alloc(&L->f->arena, (size_t)(q - body) + 1), *o = out;
        for (r = body; r < q; r++)
            if (!(*r == '\r' && r[1] == '\n'))
                *o++ = *r;
        *o = 0;
        add_str(L, p, (U32)(q + 1 - p), (const char *)out, (U32)(o - out));
    }
    return q + 1;
}

/* 'c' character literal; p at the opening quote.  Errors in the order of
 * spec lex.literal.order: unterminated (E0123, at the quote), then the first
 * bad escape or byte of the contents, then the count (E0122). */
static const U8 *lex_char(Lexer *L, const U8 *p)
{
    const U8 *q = p + 1, *body = q, *r;
    U32 cp = 0, n = 0;
    /* pass 1: find the closing quote */
    for (;;) {
        U8 c = *q;
        if (c == '\'')
            break;
        if (c == '\\') {
            if (q[1] == '\n' || (q[1] == '\r' && q[2] == '\n') || q + 1 >= L->end)
                lex_fail(L, p, 123, "unterminated character literal");
            q += 2;
            continue;
        }
        if (c == '\n' || (c == '\r' && q[1] == '\n') || (c == 0 && q >= L->end))
            lex_fail(L, p, 123, "unterminated character literal");
        q++;
    }
    /* pass 2: validate the contents, counting the characters */
    for (r = body; r < q; n++) {
        U8 c = *r;
        if (c == '\\') {
            r = lex_escape(L, r, &cp);
        } else if (c == 0) {
            lex_fail(L, r, 103, "NUL byte in source");
        } else if (c == '\r') {
            lex_fail(L, r, 104, "carriage return not followed by line feed");
        } else if (c >= 0x80) {
            int k = utf8_decode(r, L->end, &cp);
            if (!k)
                lex_fail(L, r, 101, "invalid UTF-8 sequence");
            r += k;
        } else {
            cp = c;
            r++;
        }
    }
    if (n == 0)
        lex_fail(L, p, 122, "empty character literal");
    if (n > 1)
        lex_fail(L, p, 122, "character literal must contain exactly one character");
    emit(L, T_CHAR, p, (U32)(q + 1 - p), cp, 0);
    return q + 1;
}

/* Scans digits of the given class allowing single '_' between digits.
 * p points at the first digit (already known to be valid). */
static const U8 *scan_digits(Lexer *L, const U8 *start, const U8 *p, int base)
{
    for (;;) {
        int c = *p, ok;
        if (c == '_') {
            int d = p[1];
            ok = base == 16 ? (cls[d] & C_HEX) != 0 : (d >= '0' && d < '0' + (base < 10 ? base : 10));
            if (!ok)
                lex_fail(L, start, 110, "'_' in a number literal must be between two digits");
            p += 2;
            continue;
        }
        ok = base == 16 ? (cls[c] & C_HEX) != 0 : (c >= '0' && c < '0' + (base < 10 ? base : 10));
        if (!ok)
            return p;
        p++;
    }
}

static void add_int(Lexer *L, const U8 *start, const U8 *end, U64 v)
{
    File *f = L->f;
    if (f->nints == f->capints)
        f->ints = (U64 *)grow_array(f->ints, &f->capints, f->nints + 1, sizeof(U64));
    f->ints[f->nints] = v;
    emit(L, T_INT, start, (U32)(end - start), f->nints, 0);
    f->nints++;
}

/* Number literal; p at the first digit. */
static const U8 *lex_number(Lexer *L, const U8 *p)
{
    const U8 *q = p;
    U64 v;
    int base = 10, isfloat = 0, rc;

    if (p[0] == '0' && (p[1] == 'x' || p[1] == 'o' || p[1] == 'b')) {
        const char *what;
        base = p[1] == 'x' ? 16 : p[1] == 'o' ? 8 : 2;
        what = base == 16 ? "expected a hex digit after '0x'" :
               base == 8 ? "expected an octal digit after '0o'" :
               "expected a binary digit after '0b'";
        q = p + 2;
        if (*q == '_')
            lex_fail(L, p, 110, "'_' in a number literal must be between two digits");
        if (!(base == 16 ? (cls[*q] & C_HEX) : (*q >= '0' && *q < '0' + base)))
            lex_fail(L, p, 112, what);
        q = scan_digits(L, p, q, base);
        if (cls[*q] & C_IDENT)
            lex_fail(L, p, 112, "invalid character in number literal");
        rc = u64_parse((const char *)p + 2, (unsigned long)(q - p - 2), (unsigned)base, &v);
        if (rc)
            lex_fail(L, p, 113, "integer literal too large (the maximum is 2^64-1)");
        add_int(L, p, q, v);
        return q;
    }

    q = scan_digits(L, p, p, 10);
    if (*q == '.' && (cls[q[1]] & C_DIGIT)) {
        isfloat = 1;
        q = scan_digits(L, p, q + 1, 10);
    }
    if (*q == 'e' || *q == 'E') {
        const U8 *e = q + 1;
        if (*e == '+' || *e == '-')
            e++;
        if (!(cls[*e] & C_DIGIT))
            lex_fail(L, p, 114, "expected a digit in the exponent of a float literal");
        isfloat = 1;
        q = scan_digits(L, p, e, 10);
    }
    if (cls[*q] & C_IDENT)
        lex_fail(L, p, 112, "invalid character in number literal");
    if (isfloat) {
        emit(L, T_FLOAT, p, (U32)(q - p), 0, 0);
        return q;
    }
    if (p[0] == '0' && q - p > 1)
        lex_fail(L, p, 111, "decimal literal may not have a leading zero (use 0o for octal)");
    if (q - p <= 9) {
        /* fast path: fits in 32 bits */
        unsigned long acc = 0;
        const U8 *r;
        for (r = p; r < q; r++)
            if (*r != '_')
                acc = acc * 10 + (unsigned long)(*r - '0');
        v = u64_from_ul(acc);
    } else {
        rc = u64_parse((const char *)p, (unsigned long)(q - p), 10, &v);
        if (rc)
            lex_fail(L, p, 113, "integer literal too large (the maximum is 2^64-1)");
    }
    add_int(L, p, q, v);
    return q;
}

static const U8 *lex_comment(Lexer *L, const U8 *p)
{
    for (;;) {
        U8 c = *p;
        if (c == '\n')
            return p;
        if (c >= 0x20 && c < 0x80) {
            p++;
            continue;
        }
        if (c == 0) {
            if (p >= L->end)
                return p;
            lex_fail(L, p, 103, "NUL byte in source");
        }
        if (c == '\r') {
            if (p[1] != '\n')
                lex_fail(L, p, 104, "carriage return not followed by line feed");
            p++;
            continue;
        }
        if (c >= 0x80)
            p = skip_utf8(L, p);
        else
            p++;  /* other control characters are permitted in comments */
    }
}

static const U8 *lex_directive(Lexer *L, const U8 *p)
{
    const U8 *q = p + 1;
    U32 n;
    int kind;
    while (cls[*q] & C_IDENT)
        q++;
    n = (U32)(q - p - 1);
    if (n == 0 || !(cls[p[1]] & C_ALPHA))
        lex_fail(L, p, 107, "expected a directive name after '#'");
    if (n == 3 && memcmp(p + 1, "run", 3) == 0)
        kind = T_HASH_RUN;
    else if (n == 9 && memcmp(p + 1, "unchecked", 9) == 0)
        kind = T_HASH_UNCHECKED;
    else if (n == 6 && memcmp(p + 1, "insert", 6) == 0)
        kind = T_HASH_INSERT;
    else if (n == 6 && memcmp(p + 1, "system", 6) == 0)
        kind = T_HASH_SYSTEM;
    else if (n == 7 && memcmp(p + 1, "foreign", 7) == 0)
        kind = T_HASH_FOREIGN;
    else if (n == 6 && memcmp(p + 1, "export", 6) == 0)
        kind = T_HASH_EXPORT;
    else if (n == 4 && memcmp(p + 1, "zone", 4) == 0)
        kind = T_HASH_ZONE;
    else if (n == 5 && memcmp(p + 1, "count", 5) == 0)
        kind = T_HASH_COUNT;
    else {
        diag_error(L->f, (U32)(p - L->src), 106, "unknown directive '#%.*s'", (int)n, (const char *)p + 1);
        longjmp(L->jb, 1);
    }
    emit(L, kind, p, (U32)(q - p), 0, 0);
    return q;
}

#define OP1(k) do { kind = (k); len = 1; } while (0)
#define OP2(k) do { kind = (k); len = 2; } while (0)
#define OP3(k) do { kind = (k); len = 3; } while (0)

static void lex_run(Lexer *L)
{
    const U8 *p = L->src;
    Interner *names = &L->ctx->names;

    if (L->end - p >= 3 && p[0] == 0xEF && p[1] == 0xBB && p[2] == 0xBF)
        lex_fail(L, p, 102, "byte-order mark is not permitted");

    for (;;) {
        U8 c = *p;
        int kind = 0, len = 0;

        switch (c) {
        case ' ':
        case '\t':
            p++;
            continue;
        case '\n':
            if (asi[L->last])
                emit_auto_semi(L);
            p++;
            continue;
        case '\r':
            if (p[1] != '\n')
                lex_fail(L, p, 104, "carriage return not followed by line feed");
            p++;
            continue;
        case 0:
            if (p >= L->end) {
                if (asi[L->last])
                    emit_auto_semi(L);
                emit(L, T_EOF, p, 0, 0, 0);
                return;
            }
            lex_fail(L, p, 103, "NUL byte in source");
            break;

        case 'a': case 'b': case 'c': case 'd': case 'e': case 'f': case 'g':
        case 'h': case 'i': case 'j': case 'k': case 'l': case 'm': case 'n':
        case 'o': case 'p': case 'q': case 'r': case 's': case 't': case 'u':
        case 'v': case 'w': case 'x': case 'y': case 'z':
        case 'A': case 'B': case 'C': case 'D': case 'E': case 'F': case 'G':
        case 'H': case 'I': case 'J': case 'K': case 'L': case 'M': case 'N':
        case 'O': case 'P': case 'Q': case 'R': case 'S': case 'T': case 'U':
        case 'V': case 'W': case 'X': case 'Y': case 'Z':
        case '_': {
            const U8 *q = p;
            U32 h = INTERN_HASH_INIT, id;
            do {
                h = INTERN_HASH_STEP(h, *q);
                q++;
            } while (cls[*q] & C_IDENT);
            id = intern_hashed(names, (const char *)p, (U32)(q - p), h);
            if (id <= NUM_KEYWORDS) {
                if (L->last == T_DOLLAR)
                    lex_fail(L, p - 1, 108, "expected an identifier after '$', found a keyword");
                emit(L, (int)(T_KW_FIRST + id - 1), p, (U32)(q - p), 0, 0);
            } else {
                emit(L, T_IDENT, p, (U32)(q - p), id, 0);
            }
            p = q;
            continue;
        }

        case '0': case '1': case '2': case '3': case '4':
        case '5': case '6': case '7': case '8': case '9':
            p = lex_number(L, p);
            continue;

        case '"':
            p = lex_string(L, p);
            continue;
        case '`':
            p = lex_raw_string(L, p);
            continue;
        case '\'':
            p = lex_char(L, p);
            continue;
        case '#':
            p = lex_directive(L, p);
            continue;

        case '/':
            if (p[1] == '/') {
                p = lex_comment(L, p + 2);
                continue;
            }
            if (p[1] == '=') OP2(T_SLASH_ASSIGN); else OP1(T_SLASH);
            break;
        case '(': OP1(T_LPAREN); break;
        case ')': OP1(T_RPAREN); break;
        case '[': OP1(T_LBRACK); break;
        case ']': OP1(T_RBRACK); break;
        case '{': OP1(T_LBRACE); break;
        case '}': OP1(T_RBRACE); break;
        case ',': OP1(T_COMMA); break;
        case ';': OP1(T_SEMI); break;
        case '?': OP1(T_QUESTION); break;
        case '~': OP1(T_TILDE); break;
        case '$':
            if (!(cls[p[1]] & C_ALPHA))
                lex_fail(L, p, 108, "expected an identifier immediately after '$'");
            OP1(T_DOLLAR);
            break;
        case ':':
            if (p[1] == ':') OP2(T_COLON2);
            else if (p[1] == '=') OP2(T_DEFINE);
            else OP1(T_COLON);
            break;
        case '=':
            if (p[1] == '=') OP2(T_EQ); else OP1(T_ASSIGN);
            break;
        case '.':
            if (p[1] == '.') OP2(T_DOTDOT);
            else if (p[1] == '*') OP2(T_DOTSTAR);
            else if (p[1] == '{') OP2(T_DOTBRACE);
            else OP1(T_DOT);
            break;
        case '+':
            if (p[1] == '%') {
                if (p[2] == '=') OP3(T_PLUSPCT_ASSIGN); else OP2(T_PLUSPCT);
            } else if (p[1] == '=') OP2(T_PLUS_ASSIGN);
            else OP1(T_PLUS);
            break;
        case '-':
            if (p[1] == '%') {
                if (p[2] == '=') OP3(T_MINUSPCT_ASSIGN); else OP2(T_MINUSPCT);
            } else if (p[1] == '=') OP2(T_MINUS_ASSIGN);
            else if (p[1] == '>') OP2(T_ARROW);
            else OP1(T_MINUS);
            break;
        case '*':
            if (p[1] == '%') {
                if (p[2] == '=') OP3(T_STARPCT_ASSIGN); else OP2(T_STARPCT);
            } else if (p[1] == '=') OP2(T_STAR_ASSIGN);
            else OP1(T_STAR);
            break;
        case '%':
            if (p[1] == '=') OP2(T_PERCENT_ASSIGN); else OP1(T_PERCENT);
            break;
        case '&':
            if (p[1] == '&') OP2(T_ANDAND);
            else if (p[1] == '=') OP2(T_AMP_ASSIGN);
            else OP1(T_AMP);
            break;
        case '|':
            if (p[1] == '|') OP2(T_OROR);
            else if (p[1] == '=') OP2(T_PIPE_ASSIGN);
            else OP1(T_PIPE);
            break;
        case '^':
            if (p[1] == '=') OP2(T_CARET_ASSIGN); else OP1(T_CARET);
            break;
        case '!':
            if (p[1] == '=') OP2(T_NE); else OP1(T_BANG);
            break;
        case '<':
            if (p[1] == '<') {
                if (p[2] == '=') OP3(T_SHL_ASSIGN); else OP2(T_SHL);
            } else if (p[1] == '=') OP2(T_LE);
            else OP1(T_LT);
            break;
        case '>':
            if (p[1] == '>') {
                if (p[2] == '=') OP3(T_SHR_ASSIGN); else OP2(T_SHR);
            } else if (p[1] == '=') OP2(T_GE);
            else OP1(T_GT);
            break;

        default:
            if (c >= 0x80) {
                U32 cp;
                if (!utf8_decode(p, L->end, &cp))
                    lex_fail(L, p, 101, "invalid UTF-8 sequence");
                lex_fail(L, p, 105, "non-ASCII character outside a comment or literal");
            }
            if (c < 0x20 || c == 0x7F)
                lex_failc(L, p, 105, "invalid control character 0x%02X in source", c);
            lex_failc(L, p, 105, "unexpected character '%c'", c);
        }
        emit(L, kind, p, (U32)len, 0, 0);
        p += len;
    }
}

int lex_file(Ctx *ctx, File *f)
{
    Lexer L;
    if (!tables_ready)
        init_tables();
    L.ctx = ctx;
    L.f = f;
    L.src = f->src;
    L.end = f->src + f->len;
    L.last = T_BOF;
    f->ntoks = 0;
    if (!f->toks) {
        f->captoks = 0;
        f->toks = (Token *)grow_array(0, &f->captoks, f->len / 3 + 16, sizeof(Token));
    }
    emit(&L, T_BOF, f->src, 0, 0, 0);
    L.last = T_BOF;
    if (setjmp(L.jb))
        return 0;
    lex_run(&L);
    return 1;
}
