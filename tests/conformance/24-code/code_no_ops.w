// rules: code.type.def
// kind: compile-error
// flags: --lib
// code has no operators; ast.equal compares trees.
same :: fn(a: code, b: code) -> bool { return a == b }
