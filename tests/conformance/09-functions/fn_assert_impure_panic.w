// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
die :: fn() -> bool { panic("x") }
f :: fn() { assert(die()) }
