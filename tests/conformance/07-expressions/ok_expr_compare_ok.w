// rules: expr.op.types conf.impl.accept
// kind: check
// flags: --lib
E :: enum { a; b }
f :: fn(p: *int, q: *int, s: string, e: E, o: ?int, x: any, y: any, g: fn(), h: fn()) -> bool {
    return p == q && s == "x" && e == .a && o == none && none != o && x == y && g == h
}
