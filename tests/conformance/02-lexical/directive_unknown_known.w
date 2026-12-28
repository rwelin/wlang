// rules: lex.directive.known
// kind: compile-error
// flags: --lib
f :: fn() -> int { return #runn 1 }
