// rules: err.detail.bind stmt.define.multi stmt.assign.count
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn() -> (int, Error(D)) { return 1, ok }
p :: fn() -> (int, bool) { return 1, true }
g :: fn() -> int {
    a, e, d, x := f()
    return 0
}
h :: fn() -> int {
    a, b, c := p()
    return 0
}
