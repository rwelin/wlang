// rules: decl.unique.module macro.phase.module
// kind: compile-error
// flags: --lib
// A generated declaration is located at its invocation: E0302 is at the
// later of the two, the generated name (its argument) or the written one.
gen :: fn(name: code) -> code { return #quote { $(name) :: 5 } }
first :: 1
@gen(first)
@gen(second)
second :: 2
