// rules: macro.hyg.hidden
// kind: compile-error
// flags: --lib
// A hidden declaration cannot be pub: E0923 at the invocation.
gen :: fn() -> code { return #quote { pub helper :: 1 } }
@gen()
