// rules: v0.later.report v0.parse.full syn.name.unquote syn.unquote.list syn.tag.target
// rules: syn.simple.shape lex.token.at lex.token.unquote
// kind: compile-error
// flags: --lib
// Every new production of code as data, and the LL(1) cases of Appendix B:
// the file parses, and only its first [later] construct is reported.
helper :: fn(x: int) -> int { return x }

@derive.all(Point, write_point, ..extra)
#insert DECLS
#lint lints.no_alloc
#tag no_alloc
#tag json.name("p")
pub Point :: struct {
    #tag 1
    pub x: f64
    y: f64
}
Color :: enum u8 { #tag 1; red = 1; green }
Shape :: union { #tag 1; circle: f64; empty }

body :: fn(p: int) {
    @check.eq(helper(1), 1)
    v := @fmtx.format("{p}") + #insert EXTRA
    @prof.zone("parse") { helper(2) }
    @prof.zone("next line")
    { helper(3) }
    defer @prof.zone("deferred") { helper(4) }
    #insert STMTS
    _ = @a.b.c()
}

quotes :: fn(name: string, t: type, n: int) {
    e := #quote(fn($(..ps), $(name): int, $p: $(t)) -> ($(..rs)) { return $(..vals) })
    s := #quote(struct { $(..fs); pub $(name): int; $(name): $(t) })
    m := #quote(enum { $(..ms); $(name) = 1; $(name) })
    u := #quote(union { $(..vs); $(name): int; $(name) })
    l := #quote(.{ $(name) = 1, $(..elems) })
    c := #quote(f($(..args), x.$(name), .$(name)))
    q := #quote {
        #tag 1
        pub $(name) :: 1
        #tag 2
        $(name) : int : 2
        #tag 3
        local :: 3
        test $(name) { $(name)() }
        test "plain" (sys: *System) {}
        $(name), $(name) := pair()
        $(name) = 1
        if $(name) := maybe() { }
        for $(name), $(name) in xs { }
        $(name): while true { break $(name); continue $(name) }
        assert(ok, $(name), 1)
        switch v { $(..cases); $(..more) case .a: }
        switch v {
            $(..cases)
            else:
        }
        $(stmt)
        $(..stmts)
        @check.eq($(name), 1)
        @prof.zone($(name)) { $(..stmts) }
        case .a, .$(name): x := 1
        else: return
    }
    r := #quote(fn() -> ($(name): int) {})
}
