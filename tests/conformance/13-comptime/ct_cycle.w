// rules: ct.cycle
// kind: compile-error
// flags: --lib
// checking f needs N, whose evaluation calls f
N :: f()
f :: fn() -> int {
    a : [N]int
    return len(a)
}
