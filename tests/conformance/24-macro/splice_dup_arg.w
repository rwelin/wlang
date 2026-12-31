// rules: macro.splice.once decl.unique.module
// kind: compile-error
// flags: --lib
// An argument spliced twice: each copy of the invocation in it is
// expanded, so x is declared twice.
decl :: fn(n: code) -> code { return #quote { $(n) :: 1 } }
twice :: fn(e: code) -> code { return #quote { $(e); $(e) } }
@twice(@decl(x))
