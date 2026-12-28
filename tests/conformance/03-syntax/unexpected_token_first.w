// rules: diag.loc.syntax diag.report.syntax_first
// kind: compile-error
// flags: --lib
// the first token at which the input stops being a prefix of a valid file
f :: fn() -> int {
    x := [3]int.{1, 2, 3]
    return x[0]
}
g :: fn() -> int { return ) }
