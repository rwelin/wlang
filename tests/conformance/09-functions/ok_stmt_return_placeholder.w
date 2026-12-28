// rules: fn.placeholder.where conf.impl.accept
// kind: check
// flags: --lib
S :: struct { p: *int }
E :: error "e"
f :: fn(x: int) -> (S, int, Error) {
    if x > 0 { return _, _, E }
    return _, 3, E
}
