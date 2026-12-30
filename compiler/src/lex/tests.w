// Tests of the lexer (spec §2).
mem    :: import "std/mem"

// A copy of s as bytes (free with mem.free_slice).
to_bytes :: fn(a: *Allocator, s: string) -> []u8 {
    b, err := str.to_bytes(a, s)
    if err != ok { panic("out of memory") }
    return b
}

// The kinds of the tokens of src (without the placeholder token 0).
kinds_of :: fn(a: *Allocator, src: string) -> (string, int) {
    names := intern.init(a)
    defer intern.release(&names)
    bs := to_bytes(a, src)
    defer mem.free_slice(a, bs)
    lx := lex(bs, &names, a)
    defer release(&lx, a)
    b := str.builder(a)
    for i in 1..lx.toks.n {
        t := lx.toks.items[i]
        if i > 1 { _ = str.append(&b, " ") }
        if t.kind == .semi && (t.flags & AUTO) != 0 {
            _ = str.append(&b, "AUTO")
        } else {
            _ = str.append(&b, kind_name(t.kind))
        }
    }
    return str.finish(&b), lx.err_code
}

// Panics (failing the test) unless src lexes to the token kinds want.
check_kinds :: fn(a: *Allocator, src: string, want: string) {
    got, code := kinds_of(a, src)
    if got != want || code != 0 { panic("tokens of `%`: got % (error E0%)", src, got, code) }
    str.free(a, got)
}

first_error :: fn(a: *Allocator, src: string) -> (code: int, off: int) {
    names := intern.init(a)
    defer intern.release(&names)
    bs := to_bytes(a, src)
    defer mem.free_slice(a, bs)
    lx := lex(bs, &names, a)
    defer release(&lx, a)
    return lx.err_code, lx.err_off
}

test "automatic semicolons" (sys: *System) {
    a := sys.alloc
    check_kinds(a, "x\n", "identifier AUTO end of file")
    check_kinds(a, "return\n}", "'return' AUTO '}' AUTO end of file")
    check_kinds(a, "a +\nb", "identifier '+' identifier AUTO end of file")
    check_kinds(a, "f()\n", "identifier '(' ')' AUTO end of file")
    check_kinds(a, "x // c\n", "identifier AUTO end of file")
    check_kinds(a, "x // a\n y", "identifier AUTO identifier AUTO end of file")
}

test "longest match" (sys: *System) {
    a := sys.alloc
    check_kinds(a, "a<<=b", "identifier '<<=' identifier AUTO end of file")
    check_kinds(a, "0..n", "integer literal '..' identifier AUTO end of file")
    check_kinds(a, "x::y", "identifier '::' identifier AUTO end of file")
}

test "code-as-data tokens" (sys: *System) {
    a := sys.alloc
    check_kinds(a, "@m.f(x)\n", "'@' identifier '.' identifier '(' identifier ')' AUTO end of file")
    check_kinds(a, "$(..x) $y", "'$(' '..' identifier ')' '$' identifier AUTO end of file")
    check_kinds(a, "#quote #tag #lint", "'#quote' '#tag' '#lint' end of file")
}

test "literal values" (sys: *System) {
    a := sys.alloc
    names := intern.init(a)
    defer intern.release(&names)
    bs := to_bytes(a, "0xF_F 0b101 1_000 'a' '\\u{10FFFF}' \"a\\tb\" `r\\n`")
    defer mem.free_slice(a, bs)
    lx := lex(bs, &names, a)
    defer release(&lx, a)
    assert(lx.err_code == 0)
    assert(int_value(&lx, 1) == 255 && int_value(&lx, 2) == 5 && int_value(&lx, 3) == 1000)
    assert(lx.toks.items[4].aux == 97 && lx.toks.items[5].aux == 0x10FFFF)
    s6 := string_value(&lx, 6)
    s7 := string_value(&lx, 7)
    assert(s6 == "a\tb")
    assert(s7 == "r\\n")
}

test "lexical errors" (sys: *System) {
    a := sys.alloc
    c, o := first_error(a, "x := 01")
    assert(c == 111 && o == 5)
    c, o = first_error(a, "s := \"abc")
    assert(c == 120 && o == 5)
    c, o = first_error(a, "s := \"\\q\"")
    assert(c == 124 && o == 6)
    c, o = first_error(a, "x := 0x_1")
    assert(c == 110 && o == 5)
    c, o = first_error(a, "x := 1__0")
    assert(c == 110)
    c, o = first_error(a, "$for")
    assert(c == 108)
    c, o = first_error(a, "x @ y")
    assert(c == 109 && o == 2)
    c, o = first_error(a, "@1")
    assert(c == 109 && o == 0)
    c, o = first_error(a, "x :: @if")
    assert(c == 109 && o == 5)
    c, o = first_error(a, "$ (x)")
    assert(c == 108 && o == 0)
    c, o = first_error(a, "#bogus")
    assert(c == 106)
    bom: [4]u8
    bom[0] = 0xEF
    bom[1] = 0xBB
    bom[2] = 0xBF
    bom[3] = 'x'
    names := intern.init(a)
    defer intern.release(&names)
    lx := lex(bom[..], &names, a)
    defer release(&lx, a)
    assert(lx.err_code == 102 && lx.err_off == 0)
}
