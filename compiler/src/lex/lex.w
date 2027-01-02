// lex: the lexer (spec §2).
//
// `lex` turns the bytes of one source file into a flat array of tokens.  A
// token is 12 bytes: its kind, flags, the byte offset of its first byte and
// one 32-bit payload (`aux`): the interned name of an identifier, the index
// of an integer literal's value in `ints`, of a float literal's source span
// in `floats`, of a string literal's decoded bytes in `strs`, or the code
// point of a character literal.
//
// Token 0 is a placeholder (kind `none_`) so that token index 0 can mean
// "no token" in the AST; the last token is `eof` at offset len(bytes).
// Automatic semicolons (spec §2.11) are `semi` tokens with flag AUTO, placed
// just after the last byte of the token that caused them.
//
// Lexical errors (spec §2, E01xx): the file's first lexical error is the only
// one reported (diag.report.syntax_first).  "First" is the first error
// detected by the left-to-right scan (each reported at its own primary
// location); the lexer stops there.  A backslash at the end of a line ends
// the literal (unterminated), it is not an unknown escape.  See
// compiler/SPEC-GAPS.md for the choices this involves.
str    :: import "std/str"
vec    :: import "vec"
intern :: import "intern"

pub Tok :: enum u8 {
    none_           // the placeholder token 0
    eof
    ident
    int_lit
    float_lit
    char_lit
    string_lit
    // keywords, in the order of intern.KEYWORDS
    kw_assert; kw_audit; kw_break; kw_case; kw_continue; kw_defer; kw_distinct
    kw_else; kw_ensures; kw_enum; kw_error; kw_false; kw_fn; kw_for
    kw_if; kw_import; kw_in; kw_none; kw_parallel; kw_pub; kw_reduce
    kw_requires; kw_return; kw_struct; kw_switch; kw_test; kw_true; kw_union
    kw_unsafe; kw_while; kw_worker
    // directives, in the order of intern.DIRECTIVES
    d_run; d_foreign; d_unchecked; d_insert; d_system; d_export
    d_quote; d_tag; d_lint
    // punctuation (spec §2.7)
    lparen; rparen; lbrack; rbrack; lbrace; rbrace
    comma; semi; colon; coloncolon; define; assign; dollar; unquote; at
    dot; dotdot; dotstar; dotbrace; arrow; question
    plus; minus; star; slash; percent; plus_wrap; minus_wrap; star_wrap
    amp; pipe; caret; tilde; bang; shl; shr; andand; oror
    eq; ne; lt; le; gt; ge
    plus_assign; minus_assign; star_assign; slash_assign; percent_assign
    plus_wrap_assign; minus_wrap_assign; star_wrap_assign
    amp_assign; pipe_assign; caret_assign; shl_assign; shr_assign
}

// Token flags.
pub AUTO : u8 : 1      // semi: inserted automatically
pub RAW  : u8 : 2      // string_lit: a raw (backtick) string
pub XSTR : u8 : 4      // string_lit, float_lit made by the compiler: aux indexes xstrs / xfloats
pub SYNTH : u8 : 8     // a token of spliced code that is not program text (spec macro.loc.direct)

pub Token :: struct {
    pub kind:  Tok
    pub flags: u8
    pub pad:   u16
    pub pos:   u32      // byte offset of the first byte
    pub aux:   u32
}

pub Span :: struct {
    pub start: u32
    pub len:   u32
}

// The result of lexing one file.
pub Lexed :: struct {
    pub toks:    vec.Vec(Token)
    pub ints:    vec.Vec(u64)       // values of INT literals
    pub floats:  vec.Vec(Span)      // source spans of FLOAT literals
    pub strs:    vec.Vec(Span)      // decoded STRING literals, as spans of strdata
    pub strdata: string             // the decoded bytes of all string literals
    strbuf:      vec.Vec(u8)
    // literals of tokens made by the compiler (spliced code, code values; flag XSTR)
    pub xstrs:   vec.Vec(string)
    pub xfloats: vec.Vec([]u8)
    // the lexical error, if any (err_code 0: none)
    pub err_code: int
    pub err_off:  int
    pub err_msg:  string
}

pub release :: fn(lx: *Lexed, a: *Allocator) {
    vec.free(&lx.toks, a)
    vec.free(&lx.ints, a)
    vec.free(&lx.floats, a)
    vec.free(&lx.strs, a)
    vec.free(&lx.strbuf, a)
    for i in 0..lx.xstrs.n { str.free(a, lx.xstrs.items[i]) }
    vec.free(&lx.xstrs, a)
    for i in 0..lx.xfloats.n { vec.free_slice(a, lx.xfloats.items[i]) }
    vec.free(&lx.xfloats, a)
    lx.strdata = ""
}

// The decoded value of string literal token t.
pub string_value :: fn(lx: *Lexed, t: u32) -> string {
    tk := lx.toks.items[t]
    if tk.flags & XSTR != 0 { return lx.xstrs.items[tk.aux] }
    sp := lx.strs.items[tk.aux]
    return lx.strdata[cast(int, sp.start)..cast(int, sp.start + sp.len)]
}

// The digits of float literal token t (src: the file's bytes).
pub float_text :: fn(lx: *Lexed, src: []u8, t: u32) -> []u8 {
    tk := lx.toks.items[t]
    if tk.flags & XSTR != 0 { return lx.xfloats.items[tk.aux] }
    sp := lx.floats.items[tk.aux]
    return src[cast(int, sp.start)..cast(int, sp.start + sp.len)]
}

// Appends a token made by the compiler; returns its index.
pub add_token :: fn(lx: *Lexed, a: *Allocator, tk: Token) -> u32 {
    vec.push(&lx.toks, a, tk)
    return cast(u32, lx.toks.n - 1)
}

// The aux of a new string literal token with value s (flag XSTR).
pub add_string :: fn(lx: *Lexed, a: *Allocator, s: string) -> u32 {
    c, err := str.clone(a, s)
    if err != ok { panic("out of memory") }
    vec.push(&lx.xstrs, a, c)
    return cast(u32, lx.xstrs.n - 1)
}

// The aux of a new float literal token with digits b (flag XSTR).
pub add_float :: fn(lx: *Lexed, a: *Allocator, b: []u8) -> u32 {
    c := vec.make(u8, a, len(b))
    for i in 0..len(b) { c[i] = b[i] }
    vec.push(&lx.xfloats, a, c)
    return cast(u32, lx.xfloats.n - 1)
}

// The aux of a new integer literal token with value v.
pub add_int :: fn(lx: *Lexed, a: *Allocator, v: u64) -> u32 {
    vec.push(&lx.ints, a, v)
    return cast(u32, lx.ints.n - 1)
}

// The value of integer literal token t.
pub int_value :: fn(lx: *Lexed, t: u32) -> u64 {
    return lx.ints.items[lx.toks.items[t].aux]
}

// Lexer state shared with the helpers; the scanning loop keeps the hot
// values (bytes, position) in locals.
Lexer :: struct {
    toks:  vec.Vec(Token)   // the outputs, moved to `out` at the end
    ints:  vec.Vec(u64)
    floats: vec.Vec(Span)
    strs:  vec.Vec(Span)
    strbuf: vec.Vec(u8)
    a:     *Allocator
    names: *intern.Interner
    ecode: int          // first error of the current token (0: none)
    eoff:  int
    emsg:  string
}

error_at :: fn(l: *Lexer, code: int, off: int, msg: string) {
    if l.ecode == 0 {
        l.ecode = code
        l.eoff = off
        l.emsg = msg
    }
}

put :: fn(l: *Lexer, k: Tok, flags: u8, pos: int, aux: u32) {
    t := &l.toks
    n := t.n
    if n == len(t.items) { vec.reserve(t, l.a, n + 1) }
    t.items[n] = Token.{ kind = k, flags = flags, pos = cast(u32, pos), aux = aux }
    t.n = n + 1
}

is_letter :: fn(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
}

is_digit :: fn(c: u8) -> bool { return c >= '0' && c <= '9' }

is_alnum :: fn(c: u8) -> bool {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || (c >= '0' && c <= '9')
}

hex_value :: fn(c: u8) -> int {
    if c >= '0' && c <= '9' { return cast(int, c - '0') }
    if c >= 'a' && c <= 'f' { return cast(int, c - 'a') + 10 }
    if c >= 'A' && c <= 'F' { return cast(int, c - 'A') + 10 }
    return -1
}

// Does a token of kind k at the end of a line insert a semicolon (§2.11)?
pub ends_statement :: fn(k: Tok) -> bool {
    switch k {
    case .ident, .int_lit, .float_lit, .char_lit, .string_lit,
         .kw_break, .kw_continue, .kw_return, .kw_true, .kw_false, .kw_none,
         .d_system, .rparen, .rbrack, .rbrace, .dotstar:
        return true
    else:
        return false
    }
}

// The length of the valid UTF-8 sequence starting at b[i] (b[i] >= 0x80),
// or 0 if the bytes there are not a valid sequence (overlong forms,
// surrogates, values above U+10FFFF, stray or missing continuation bytes).
pub utf8_len :: fn(b: []u8, i: int) -> int {
    c := b[i]
    n := len(b)
    need := 0
    lo: u8 = 0x80
    hi: u8 = 0xBF
    if c >= 0xC2 && c <= 0xDF {
        need = 1
    } else if c >= 0xE0 && c <= 0xEF {
        need = 2
        if c == 0xE0 { lo = 0xA0 }
        if c == 0xED { hi = 0x9F }
    } else if c >= 0xF0 && c <= 0xF4 {
        need = 3
        if c == 0xF0 { lo = 0x90 }
        if c == 0xF4 { hi = 0x8F }
    } else {
        return 0
    }
    if i + need >= n { return 0 }
    d := b[i + 1]
    if d < lo || d > hi { return 0 }
    for k in 2..need + 1 {
        e := b[i + k]
        if e < 0x80 || e > 0xBF { return 0 }
    }
    return need + 1
}

// Appends the UTF-8 encoding of code point cp (a scalar value).
put_utf8 :: fn(l: *Lexer, cp: int) {
    sb := &l.strbuf
    if cp < 0x80 {
        vec.push(sb, l.a, truncate(u8, cp))
    } else if cp < 0x800 {
        vec.push(sb, l.a, truncate(u8, 0xC0 | (cp >> 6)))
        vec.push(sb, l.a, truncate(u8, 0x80 | (cp & 0x3F)))
    } else if cp < 0x10000 {
        vec.push(sb, l.a, truncate(u8, 0xE0 | (cp >> 12)))
        vec.push(sb, l.a, truncate(u8, 0x80 | ((cp >> 6) & 0x3F)))
        vec.push(sb, l.a, truncate(u8, 0x80 | (cp & 0x3F)))
    } else {
        vec.push(sb, l.a, truncate(u8, 0xF0 | (cp >> 18)))
        vec.push(sb, l.a, truncate(u8, 0x80 | ((cp >> 12) & 0x3F)))
        vec.push(sb, l.a, truncate(u8, 0x80 | ((cp >> 6) & 0x3F)))
        vec.push(sb, l.a, truncate(u8, 0x80 | (cp & 0x3F)))
    }
}

// Is b[i] the end of a line (LF, CR LF) or of the file?
at_line_end :: fn(b: []u8, i: int) -> bool {
    if i >= len(b) || b[i] == '\n' { return true }
    return b[i] == '\r' && i + 1 < len(b) && b[i + 1] == '\n'
}

// Scans the escape sequence whose backslash is b[i]; returns the position
// after it and the code point (-1 if the escape is erroneous; the error is
// recorded).  The escape ends at the first byte that cannot continue it.
escape :: fn(l: *Lexer, b: []u8, i: int) -> (next: int, cp: int) {
    n := len(b)
    if i + 1 >= n {
        error_at(l, 124, i, "unknown escape sequence")
        return i + 1, -1
    }
    c := b[i + 1]
    switch c {
    case 'n': return i + 2, 10
    case 'r': return i + 2, 13
    case 't': return i + 2, 9
    case '0': return i + 2, 0
    case '\\': return i + 2, 92
    case '\'': return i + 2, 39
    case '"': return i + 2, 34
    case 'x':
        if i + 3 < n {
            h1 := hex_value(b[i + 2])
            h2 := hex_value(b[i + 3])
            if h1 >= 0 && h2 >= 0 {
                v := h1 * 16 + h2
                if v <= 0x7F { return i + 4, v }
                error_at(l, 125, i, "\\x escape above \\x7f (use \\u{...} for non-ASCII characters)")
                return i + 4, -1
            }
        }
        error_at(l, 125, i, "\\x must be followed by exactly two hex digits")
        j := i + 2
        while j < n && j < i + 4 && hex_value(b[j]) >= 0 { j += 1 }
        return j, -1
    case 'u':
        j := i + 2
        if j >= n || b[j] != '{' {
            error_at(l, 126, i, "\\u must be followed by {hex digits}")
            return j, -1
        }
        j += 1
        v := 0
        digits := 0
        while j < n && hex_value(b[j]) >= 0 {
            if digits < 8 { v = v * 16 + hex_value(b[j]) }
            digits += 1
            j += 1
        }
        if j >= n || b[j] != '}' {
            error_at(l, 126, i, "unterminated \\u{...} escape")
            return j, -1
        }
        j += 1
        if digits == 0 || digits > 6 {
            error_at(l, 126, i, "\\u{...} needs 1 to 6 hex digits")
            return j, -1
        }
        if v > 0x10FFFF || (v >= 0xD800 && v <= 0xDFFF) {
            error_at(l, 126, i, "\\u{...} is not a Unicode scalar value")
            return j, -1
        }
        return j, v
    else:
        error_at(l, 124, i, "unknown escape sequence")
        return i + 1, -1
    }
}

// Checks one byte of literal or comment text at b[i] that is not ASCII
// printable, tab or LF; returns the number of bytes it occupies.
// (lex.src.utf8, lex.src.nul, lex.src.cr apply everywhere.)
text_byte :: fn(l: *Lexer, b: []u8, i: int) -> int {
    c := b[i]
    if c == 0 {
        error_at(l, 103, i, "NUL byte in source")
        return 1
    }
    if c == '\r' {
        if i + 1 < len(b) && b[i + 1] == '\n' { return 1 }
        error_at(l, 104, i, "carriage return not followed by line feed")
        return 1
    }
    if c < 0x80 { return 1 }
    k := utf8_len(b, i)
    if k == 0 {
        error_at(l, 101, i, "invalid UTF-8")
        return 1
    }
    return k
}

// `$` or `@` at b[i] (token kind k), which must be immediately followed
// by an identifier that is not a keyword (lex.token.dollar, lex.token.at;
// error `code` at the sigil otherwise); emits both tokens and returns the
// position after the identifier.
sigil_name :: fn(l: *Lexer, b: []u8, i: int, k: Tok, code: int) -> int {
    n := len(b)
    if i + 1 >= n || !is_letter(b[i + 1]) {
        if k == .at {
            error_at(l, code, i, "'@' must be immediately followed by the macro's name")
        } else {
            error_at(l, code, i, "'$' must be immediately followed by an identifier or '('")
        }
        return i + 1
    }
    j := i + 1
    h := intern.FNV_BASIS
    while j < n && is_alnum(b[j]) {
        h = (h ^ cast(u32, b[j])) *% intern.FNV_PRIME
        j += 1
    }
    id := intern.intern(l.names, b, i + 1, j, h)
    if id <= intern.NUM_KEYWORDS {
        if k == .at {
            error_at(l, code, i, "'@' must be followed by the macro's name, not a keyword")
        } else {
            error_at(l, code, i, "'$' must be followed by an identifier, not a keyword")
        }
        return j
    }
    put(l, k, 0, i, 0)
    put(l, .ident, 0, i + 1, id)
    return j
}

// Lexes the file `b`.  Identifiers are interned in `names`.
pub lex :: fn(b: []u8, names: *intern.Interner, a: *Allocator) -> Lexed {
    out := Lexed.{}
    lx := Lexer.{ a = a, names = names }
    l := &lx
    n := len(b)
    vec.reserve(&lx.toks, a, n / 3 + 16)
    put(l, .none_, 0, 0, 0)
    vec.push(&lx.strs, a, Span.{})      // index 0 unused
    i := 0
    semi_ok := false     // the last token on this line inserts a semicolon
    semi_pos := 0        // the end of the last token
    if n >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF {
        error_at(l, 102, 0, "byte-order mark at the start of the file")
    }
    while l.ecode == 0 {
        if i >= n {
            if semi_ok { put(l, .semi, AUTO, semi_pos, 0) }
            put(l, .eof, 0, n, 0)
            break
        }
        c := b[i]
        start := i
        // identifiers and keywords
        if is_letter(c) {
            h := intern.FNV_BASIS
            while i < n {
                d := b[i]
                if !is_alnum(d) { break }
                h = (h ^ cast(u32, d)) *% intern.FNV_PRIME
                i += 1
            }
            id := intern.intern(names, b, start, i, h)
            if id <= intern.NUM_KEYWORDS {
                k := cast(Tok, cast(u32, Tok.kw_assert) + id - 1)
                put(l, k, 0, start, id)
                semi_ok = ends_statement(k)
            } else {
                put(l, .ident, 0, start, id)
                semi_ok = true
            }
            semi_pos = i
            continue
        }
        if is_digit(c) {
            i = number(l, b, i)
            semi_ok = true
            semi_pos = i
            continue
        }
        k := Tok.none_
        switch c {
        case ' ', '\t':
            i += 1
            continue
        case '\n':
            if semi_ok { put(l, .semi, AUTO, semi_pos, 0) }
            semi_ok = false
            i += 1
            continue
        case '\r':
            if i + 1 < n && b[i + 1] == '\n' {
                i += 1
            } else {
                error_at(l, 104, i, "carriage return not followed by line feed")
            }
            continue
        case '/':
            if i + 1 < n && b[i + 1] == '/' {
                // a comment: up to (not including) the LF
                i += 2
                while i < n {
                    d := b[i]
                    if d == '\n' { break }
                    if d >= 0x20 && d < 0x7F || d == '\t' {
                        i += 1
                    } else {
                        i += text_byte(l, b, i)
                    }
                }
                continue
            }
            if i + 1 < n && b[i + 1] == '=' {
                k = .slash_assign
                i += 2
            } else {
                k = .slash
                i += 1
            }
        case '"':
            i = string_lit(l, b, i)
            semi_ok = true
            semi_pos = i
            continue
        case '`':
            i = raw_string(l, b, i)
            semi_ok = true
            semi_pos = i
            continue
        case '\'':
            i = char_lit(l, b, i)
            semi_ok = true
            semi_pos = i
            continue
        case '#':
            if i + 1 < n && is_letter(b[i + 1]) {
                j := i + 1
                h := intern.FNV_BASIS
                while j < n && is_alnum(b[j]) {
                    h = (h ^ cast(u32, b[j])) *% intern.FNV_PRIME
                    j += 1
                }
                id := intern.intern(names, b, i + 1, j, h)
                if id >= intern.FIRST_DIRECTIVE && id <= intern.LAST_DIRECTIVE {
                    k = cast(Tok, cast(u32, Tok.d_run) + id - intern.FIRST_DIRECTIVE)
                    i = j
                } else {
                    error_at(l, 106, i, "unknown directive")
                    continue
                }
            } else {
                error_at(l, 107, i, "'#' must be followed by a directive name")
                continue
            }
        case '$':
            if i + 1 < n && b[i + 1] == '(' {
                k = .unquote        // lex.token.unquote
                i += 2
            } else {
                i = sigil_name(l, b, i, .dollar, 108)
                semi_ok = true
                semi_pos = i
                continue
            }
        case '@':
            i = sigil_name(l, b, i, .at, 109)    // lex.token.at
            semi_ok = true
            semi_pos = i
            continue
        case '(':
            k = .lparen
            i += 1
        case ')':
            k = .rparen
            i += 1
        case '[':
            k = .lbrack
            i += 1
        case ']':
            k = .rbrack
            i += 1
        case '{':
            k = .lbrace
            i += 1
        case '}':
            k = .rbrace
            i += 1
        case ',':
            k = .comma
            i += 1
        case ';':
            k = .semi
            i += 1
        case '?':
            k = .question
            i += 1
        case '~':
            k = .tilde
            i += 1
        case ':':
            if i + 1 < n && b[i + 1] == ':' {
                k = .coloncolon
                i += 2
            } else if i + 1 < n && b[i + 1] == '=' {
                k = .define
                i += 2
            } else {
                k = .colon
                i += 1
            }
        case '=':
            if i + 1 < n && b[i + 1] == '=' {
                k = .eq
                i += 2
            } else {
                k = .assign
                i += 1
            }
        case '.':
            if i + 1 < n && b[i + 1] == '.' {
                k = .dotdot
                i += 2
            } else if i + 1 < n && b[i + 1] == '*' {
                k = .dotstar
                i += 2
            } else if i + 1 < n && b[i + 1] == '{' {
                k = .dotbrace
                i += 2
            } else {
                k = .dot
                i += 1
            }
        case '-':
            if i + 1 < n && b[i + 1] == '>' {
                k = .arrow
                i += 2
            } else {
                k, i = arith(b, i, .minus, .minus_wrap, .minus_assign, .minus_wrap_assign)
            }
        case '+':
            k, i = arith(b, i, .plus, .plus_wrap, .plus_assign, .plus_wrap_assign)
        case '*':
            k, i = arith(b, i, .star, .star_wrap, .star_assign, .star_wrap_assign)
        case '%':
            if i + 1 < n && b[i + 1] == '=' {
                k = .percent_assign
                i += 2
            } else {
                k = .percent
                i += 1
            }
        case '&':
            if i + 1 < n && b[i + 1] == '&' {
                k = .andand
                i += 2
            } else if i + 1 < n && b[i + 1] == '=' {
                k = .amp_assign
                i += 2
            } else {
                k = .amp
                i += 1
            }
        case '|':
            if i + 1 < n && b[i + 1] == '|' {
                k = .oror
                i += 2
            } else if i + 1 < n && b[i + 1] == '=' {
                k = .pipe_assign
                i += 2
            } else {
                k = .pipe
                i += 1
            }
        case '^':
            if i + 1 < n && b[i + 1] == '=' {
                k = .caret_assign
                i += 2
            } else {
                k = .caret
                i += 1
            }
        case '!':
            if i + 1 < n && b[i + 1] == '=' {
                k = .ne
                i += 2
            } else {
                k = .bang
                i += 1
            }
        case '<':
            if i + 1 < n && b[i + 1] == '<' {
                if i + 2 < n && b[i + 2] == '=' {
                    k = .shl_assign
                    i += 3
                } else {
                    k = .shl
                    i += 2
                }
            } else if i + 1 < n && b[i + 1] == '=' {
                k = .le
                i += 2
            } else {
                k = .lt
                i += 1
            }
        case '>':
            if i + 1 < n && b[i + 1] == '>' {
                if i + 2 < n && b[i + 2] == '=' {
                    k = .shr_assign
                    i += 3
                } else {
                    k = .shr
                    i += 2
                }
            } else if i + 1 < n && b[i + 1] == '=' {
                k = .ge
                i += 2
            } else {
                k = .gt
                i += 1
            }
        case 0:
            error_at(l, 103, i, "NUL byte in source")
            continue
        else:
            if c >= 0x80 && utf8_len(b, i) == 0 {
                error_at(l, 101, i, "invalid UTF-8")
            } else if c >= 0x80 {
                error_at(l, 105, i, "non-ASCII character outside a comment or literal")
            } else {
                error_at(l, 105, i, "character not permitted here")
            }
            continue
        }
        put(l, k, 0, start, 0)
        semi_ok = ends_statement(k)
        semi_pos = i
    }
    out.toks = lx.toks
    out.ints = lx.ints
    out.floats = lx.floats
    out.strs = lx.strs
    out.strbuf = lx.strbuf
    if l.ecode != 0 {
        out.err_code = l.ecode
        out.err_off = l.eoff
        out.err_msg = l.emsg
        return out
    }
    sb := out.strbuf.items[..out.strbuf.n]
    unsafe {
        s, err := str.view_bytes(sb)
        if err != ok { panic("lex: decoded strings are not UTF-8") }
        out.strdata = s
    }
    return out
}

// The operators x, x%, x=, x%= starting at b[i] (x is + - *).
arith :: fn(b: []u8, i: int, plain: Tok, wrap: Tok, plain_assign: Tok, wrap_assign: Tok) -> (Tok, int) {
    n := len(b)
    if i + 1 < n && b[i + 1] == '%' {
        if i + 2 < n && b[i + 2] == '=' { return wrap_assign, i + 3 }
        return wrap, i + 2
    }
    if i + 1 < n && b[i + 1] == '=' { return plain_assign, i + 2 }
    return plain, i + 1
}

// Scans a run of digits of `base` separated by single underscores, starting
// at b[i]; `after_prefix` is set if the run directly follows 0x/0o/0b
// (an underscore there is misplaced).  Records E0110 for misplaced
// underscores and E0112 for digits not valid for the base (letters end the
// run and are handled by the caller).  Returns the end and the digit count.
digits :: fn(l: *Lexer, b: []u8, i: int, base: int, start: int, after_prefix: bool) -> (end: int, count: int) {
    n := len(b)
    j := i
    count := 0
    prev_us := after_prefix
    first := true
    while j < n {
        c := b[j]
        if c == '_' {
            if prev_us || first { error_at(l, 110, start, "misplaced '_' in a number literal") }
            prev_us = true
        } else if c >= '0' && c <= '9' {
            if cast(int, c - '0') >= base { error_at(l, 112, start, "digit not valid for the base of the literal") }
            prev_us = false
            count += 1
        } else if base == 16 && hex_value(c) >= 0 {
            prev_us = false
            count += 1
        } else {
            break
        }
        first = false
        j += 1
    }
    if prev_us && !first { error_at(l, 110, start, "misplaced '_' in a number literal") }
    return j, count
}

// Scans a number literal starting at b[i] (a digit) and emits its token.
number :: fn(l: *Lexer, b: []u8, i: int) -> int {
    n := len(b)
    start := i
    if b[i] == '0' && i + 1 < n && (b[i + 1] == 'x' || b[i + 1] == 'o' || b[i + 1] == 'b') {
        base := 16
        if b[i + 1] == 'o' { base = 8 }
        if b[i + 1] == 'b' { base = 2 }
        end, count := digits(l, b, i + 2, base, start, true)
        j := end
        if count == 0 { error_at(l, 112, start, "number prefix without digits") }
        if j < n && is_alnum(b[j]) {
            error_at(l, 112, start, "invalid digit or letter after a number literal")
            while j < n && is_alnum(b[j]) { j += 1 }
        }
        if l.ecode == 0 {
            v: u64 = 0
            big := false
            for k in i + 2..j {
                d := hex_value(b[k])
                if d < 0 { continue }
                m, ok1 := mul_checked(v, cast(u64, base))
                s, ok2 := add_checked(m, cast(u64, d))
                if !ok1 || !ok2 { big = true }
                v = s
            }
            if big { error_at(l, 113, start, "integer literal greater than 2^64-1") }
            put_int(l, start, v)
        }
        return j
    }
    end, count := digits(l, b, i, 10, start, false)
    j := end
    is_float := false
    if j + 1 < n && b[j] == '.' && is_digit(b[j + 1]) {
        is_float = true
        end2, count2 := digits(l, b, j + 1, 10, start, false)
        j = end2
    }
    if j < n && (b[j] == 'e' || b[j] == 'E') {
        is_float = true
        j += 1
        if j < n && (b[j] == '+' || b[j] == '-') { j += 1 }
        if j < n && is_digit(b[j]) {
            end3, count3 := digits(l, b, j, 10, start, false)
            j = end3
        } else {
            error_at(l, 114, start, "float exponent without digits")
        }
    }
    if j < n && is_alnum(b[j]) {
        error_at(l, 112, start, "letter, digit or '_' directly after a number literal")
        while j < n && is_alnum(b[j]) { j += 1 }
    }
    if l.ecode != 0 { return j }
    if is_float {
        vec.push(&l.floats, l.a, Span.{ start = cast(u32, start), len = cast(u32, j - start) })
        put(l, .float_lit, 0, start, cast(u32, l.floats.n - 1))
        return j
    }
    if b[start] == '0' && count > 1 {
        error_at(l, 111, start, "decimal literal with a leading zero")
        return j
    }
    v: u64 = 0
    big := false
    for k in start..j {
        c := b[k]
        if c == '_' { continue }
        m, ok1 := mul_checked(v, 10)
        s, ok2 := add_checked(m, cast(u64, c - '0'))
        if !ok1 || !ok2 { big = true }
        v = s
    }
    if big {
        error_at(l, 113, start, "integer literal greater than 2^64-1")
        return j
    }
    put_int(l, start, v)
    return j
}

put_int :: fn(l: *Lexer, start: int, v: u64) {
    vec.push(&l.ints, l.a, v)
    put(l, .int_lit, 0, start, cast(u32, l.ints.n - 1))
}

// The index of the closing quote q of the literal whose opening quote is
// b[i], or -1 if it is unterminated (lex.literal.order step 1: a `\`
// escapes the byte after it unless that byte ends the line or the file).
extent :: fn(b: []u8, i: int, q: u8) -> int {
    n := len(b)
    j := i + 1
    while j < n {
        c := b[j]
        if c == q { return j }
        if c == '\n' { return -1 }
        if c == '\\' {
            if at_line_end(b, j + 1) { return -1 }
            j += 2
            continue
        }
        j += 1
    }
    return -1
}

// A string literal; b[i] is the opening quote.  Its extent is found first
// (unterminated: E0120 whatever it contains), then its contents are
// scanned left to right (lex.literal.order).
string_lit :: fn(l: *Lexer, b: []u8, i: int) -> int {
    e := extent(b, i, '"')
    if e < 0 {
        error_at(l, 120, i, "unterminated string literal")
        j := i + 1
        while j < len(b) && b[j] != '\n' { j += 1 }
        return j
    }
    s0 := l.strbuf.n
    j := i + 1
    while j < e {
        c := b[j]
        if c == '\\' {
            next, cp := escape(l, b, j)
            if cp >= 0 { put_utf8(l, cp) }
            j = next
            continue
        }
        if c >= 0x20 && c < 0x80 || c == '\t' {
            vec.push(&l.strbuf, l.a, c)
            j += 1
            continue
        }
        k := text_byte(l, b, j)
        if c != '\r' {
            for m in j..j + k { vec.push(&l.strbuf, l.a, b[m]) }
        }
        j += k
    }
    if l.ecode == 0 { put_string(l, i, s0, 0) }
    return e + 1
}

put_string :: fn(l: *Lexer, pos: int, s0: int, flags: u8) {
    vec.push(&l.strs, l.a, Span.{ start = cast(u32, s0), len = cast(u32, l.strbuf.n - s0) })
    put(l, .string_lit, flags, pos, cast(u32, l.strs.n - 1))
}

// A raw string; b[i] is the opening backtick.
raw_string :: fn(l: *Lexer, b: []u8, i: int) -> int {
    n := len(b)
    s0 := l.strbuf.n
    j := i + 1
    while true {
        if j >= n {
            error_at(l, 121, i, "unterminated raw string")
            return j
        }
        c := b[j]
        if c == '`' {
            j += 1
            break
        }
        if c >= 0x20 && c < 0x80 || c == '\t' || c == '\n' {
            vec.push(&l.strbuf, l.a, c)
            j += 1
            continue
        }
        k := text_byte(l, b, j)
        if c != '\r' {
            for m in j..j + k { vec.push(&l.strbuf, l.a, b[m]) }
        }
        // (a CR before LF is dropped: CR-LF becomes LF)
        j += k
    }
    if l.ecode == 0 { put_string(l, i, s0, RAW) }
    return j
}

// A character literal; b[i] is the opening quote.  Extent first (E0123),
// then the contents left to right (E0124-E0126, invalid bytes), then the
// count (E0122) (lex.literal.order).
char_lit :: fn(l: *Lexer, b: []u8, i: int) -> int {
    e := extent(b, i, '\'')
    if e < 0 {
        error_at(l, 123, i, "unterminated character literal")
        j := i + 1
        while j < len(b) && b[j] != '\n' { j += 1 }
        return j
    }
    cp := -1
    chars := 0
    j := i + 1
    while j < e {
        c := b[j]
        if c == '\\' {
            next, v := escape(l, b, j)
            if chars == 0 { cp = v }
            j = next
        } else if c >= 0x20 && c < 0x80 || c == '\t' {
            if chars == 0 { cp = cast(int, c) }
            j += 1
        } else {
            k := text_byte(l, b, j)
            if chars == 0 && (k > 1 || c < 0x80) {
                r, size := decode(b, j)
                cp = r
            }
            j += k
        }
        chars += 1
    }
    if chars != 1 {
        if chars == 0 {
            error_at(l, 122, i, "empty character literal")
        } else {
            error_at(l, 122, i, "character literal with more than one character")
        }
    }
    if l.ecode == 0 { put(l, .char_lit, 0, i, cast(u32, cp)) }
    return e + 1
}

// The code point of the valid UTF-8 sequence at b[i].
decode :: fn(b: []u8, i: int) -> (cp: int, size: int) {
    c := cast(int, b[i])
    if c < 0x80 { return c, 1 }
    if c < 0xE0 { return ((c & 0x1F) << 6) | (cast(int, b[i + 1]) & 0x3F), 2 }
    if c < 0xF0 {
        return ((c & 0x0F) << 12) | ((cast(int, b[i + 1]) & 0x3F) << 6) | (cast(int, b[i + 2]) & 0x3F), 3
    }
    return ((c & 0x07) << 18) | ((cast(int, b[i + 1]) & 0x3F) << 12) | ((cast(int, b[i + 2]) & 0x3F) << 6) | (cast(int, b[i + 3]) & 0x3F), 4
}

// The last token of the expression starting at token ft: the token before
// the first one at nesting depth 0 that cannot continue an expression
// (`,` `)` `;` `{` `]` `}`, a contract keyword or the end).
pub expr_last :: fn(toks: []Token, ft: u32) -> u32 {
    depth := 0
    k := cast(int, ft)
    while k < len(toks) {
        tk := toks[k].kind
        if depth == 0 && k > cast(int, ft) {
            if tk == .comma || tk == .rparen || tk == .semi || tk == .lbrace || tk == .rbrack || tk == .rbrace ||
               tk == .kw_requires || tk == .kw_ensures || tk == .eof {
                break
            }
        }
        switch tk {
        case .lparen, .lbrack, .lbrace, .dotbrace: depth += 1
        case .rparen, .rbrack, .rbrace:
            if depth == 0 { break }
            depth -= 1
        else:
        }
        k += 1
    }
    if k - 1 < cast(int, ft) { return ft }
    return cast(u32, k - 1)
}

// The byte offset just after token tk in the bytes src of its file.
pub token_end :: fn(src: []u8, tk: Token) -> int {
    p := cast(int, tk.pos)
    n := len(src)
    switch tk.kind {
    case .ident, .int_lit, .float_lit:
        p += 1
        while p < n {
            ch := src[p]
            if ch >= 'a' && ch <= 'z' || ch >= 'A' && ch <= 'Z' || ch >= '0' && ch <= '9' || ch == '_' {
                p += 1
            } else if tk.kind != .ident && ch == '.' && p + 1 < n && src[p + 1] >= '0' && src[p + 1] <= '9' {
                p += 1
            } else if tk.kind != .ident && (ch == '+' || ch == '-') && (src[p - 1] == 'e' || src[p - 1] == 'E') &&
                      !(src[cast(int, tk.pos)] == '0' && p > cast(int, tk.pos) + 1 && (src[cast(int, tk.pos) + 1] == 'x' || src[cast(int, tk.pos) + 1] == 'X')) {
                p += 1
            } else {
                break
            }
        }
        return p
    case .string_lit, .char_lit:
        q := src[p]
        p += 1
        while p < n && src[p] != q {
            if src[p] == '\\' && q != '`' { p += 1 }
            p += 1
        }
        return p + 1
    else:
        if cast(int, tk.kind) >= cast(int, Tok.kw_assert) {
            nm := kind_name(tk.kind)
            return p + len(nm) - 2
        }
        return p + 1
    }
}

// The spelling of a keyword, directive or punctuation token kind.
pub spelling :: fn(k: Tok) -> string {
    nm := kind_name(k)
    if len(nm) >= 2 && nm[0] == '\'' { return nm[1..len(nm) - 1] }
    return nm
}

// A short description of a token kind, for messages.
pub kind_name :: fn(k: Tok) -> string {
    switch k {
    case .none_: return "nothing"
    case .eof: return "end of file"
    case .ident: return "identifier"
    case .int_lit: return "integer literal"
    case .float_lit: return "float literal"
    case .char_lit: return "character literal"
    case .string_lit: return "string literal"
    case .kw_assert: return "'assert'"
    case .kw_audit: return "'audit'"
    case .kw_break: return "'break'"
    case .kw_case: return "'case'"
    case .kw_continue: return "'continue'"
    case .kw_defer: return "'defer'"
    case .kw_distinct: return "'distinct'"
    case .kw_else: return "'else'"
    case .kw_ensures: return "'ensures'"
    case .kw_enum: return "'enum'"
    case .kw_error: return "'error'"
    case .kw_false: return "'false'"
    case .kw_fn: return "'fn'"
    case .kw_for: return "'for'"
    case .kw_if: return "'if'"
    case .kw_import: return "'import'"
    case .kw_in: return "'in'"
    case .kw_none: return "'none'"
    case .kw_parallel: return "'parallel'"
    case .kw_pub: return "'pub'"
    case .kw_reduce: return "'reduce'"
    case .kw_requires: return "'requires'"
    case .kw_return: return "'return'"
    case .kw_struct: return "'struct'"
    case .kw_switch: return "'switch'"
    case .kw_test: return "'test'"
    case .kw_true: return "'true'"
    case .kw_union: return "'union'"
    case .kw_unsafe: return "'unsafe'"
    case .kw_while: return "'while'"
    case .kw_worker: return "'worker'"
    case .d_run: return "'#run'"
    case .d_foreign: return "'#foreign'"
    case .d_unchecked: return "'#unchecked'"
    case .d_insert: return "'#insert'"
    case .d_system: return "'#system'"
    case .d_export: return "'#export'"
    case .d_quote: return "'#quote'"
    case .d_tag: return "'#tag'"
    case .d_lint: return "'#lint'"
    case .lparen: return "'('"
    case .rparen: return "')'"
    case .lbrack: return "'['"
    case .rbrack: return "']'"
    case .lbrace: return "'{'"
    case .rbrace: return "'}'"
    case .comma: return "','"
    case .semi: return "';'"
    case .colon: return "':'"
    case .coloncolon: return "'::'"
    case .define: return "':='"
    case .assign: return "'='"
    case .dollar: return "'$'"
    case .unquote: return "'$('"
    case .at: return "'@'"
    case .dot: return "'.'"
    case .dotdot: return "'..'"
    case .dotstar: return "'.*'"
    case .dotbrace: return "'.{'"
    case .arrow: return "'->'"
    case .question: return "'?'"
    case .plus: return "'+'"
    case .minus: return "'-'"
    case .star: return "'*'"
    case .slash: return "'/'"
    case .percent: return "'%'"
    case .plus_wrap: return "'+%'"
    case .minus_wrap: return "'-%'"
    case .star_wrap: return "'*%'"
    case .amp: return "'&'"
    case .pipe: return "'|'"
    case .caret: return "'^'"
    case .tilde: return "'~'"
    case .bang: return "'!'"
    case .shl: return "'<<'"
    case .shr: return "'>>'"
    case .andand: return "'&&'"
    case .oror: return "'||'"
    case .eq: return "'=='"
    case .ne: return "'!='"
    case .lt: return "'<'"
    case .le: return "'<='"
    case .gt: return "'>'"
    case .ge: return "'>='"
    case .plus_assign: return "'+='"
    case .minus_assign: return "'-='"
    case .star_assign: return "'*='"
    case .slash_assign: return "'/='"
    case .percent_assign: return "'%='"
    case .plus_wrap_assign: return "'+%='"
    case .minus_wrap_assign: return "'-%='"
    case .star_wrap_assign: return "'*%='"
    case .amp_assign: return "'&='"
    case .pipe_assign: return "'|='"
    case .caret_assign: return "'^='"
    case .shl_assign: return "'<<='"
    case .shr_assign: return "'>>='"
    }
}
