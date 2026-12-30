// rules: v0.later.report
// kind: compile-error
// flags: --lib
// #insert as an operand.
f :: fn() -> int {
    x := #insert CODE + 1
    return x
}
