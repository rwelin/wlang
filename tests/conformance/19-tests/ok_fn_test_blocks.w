// rules: test.decl.form conf.impl.accept
// kind: check
// flags: --lib
add :: fn(a: int, b: int) -> int { return a + b }
test "adds" {
    assert(add(1, 2) == 3)
}
test "with system" (sys: *System) {
    _ = sys.args
}
