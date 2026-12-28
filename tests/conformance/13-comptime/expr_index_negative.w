// rules: ct.known.fold
// kind: compile-error
// flags: --lib
S :: "abc"
B :: S[-1]
