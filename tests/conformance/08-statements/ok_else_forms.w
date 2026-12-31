// rules: stmt.else.leaves stmt.else.scope stmt.else.must_use stmt.else.error conf.impl.accept
// kind: check
// flags: --lib
// Blocks that leave by return, panic, break, continue and nested blocks;
// sibling clauses reuse names; `_` declares nothing; a call statement with
// an else clause handles its Error (no E0501).
Bad :: error "bad"
g :: fn() -> (int, Error) { return 1, ok }
h :: fn() -> Error { return ok }
d :: fn() -> (int, Error(int)) { return 1, ok }
f :: fn() -> int {
    a := g() else { return 0 }
    b := g() else { panic("no b") }
    c := g() else { { return 2 } }
    e := g() else { if a > 0 { return 3 } else { panic("x") } }
    while true {
        x := g() else err { _ = err; break }
        y := g() else err { _ = err; continue }
        _ = x + y
    }
    h() else err { _ = err; return 4 }
    h() else _ { return 5 }
    k := d() else _, n { return n }
    return a + b + c + e + k
}
