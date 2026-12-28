// rules: stmt.for.ref
// kind: compile-error
// flags: --lib
g :: fn() -> [2]int { return .{ 1, 2 } }
f :: fn() {
    for &x in g() {}
}
