// rules: macro.hyg.hidden
// kind: compile-error
// flags: --lib
// A hidden declaration is invisible to identifiers of program text.
gen :: fn() -> code { return #quote { helper :: fn() -> int { return 1 } } }
@gen()
use :: fn() -> int { return helper() }
