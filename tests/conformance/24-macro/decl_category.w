// rules: macro.splice.category
// kind: compile-error
// flags: --lib
// At module scope the result must be absent, declarations or a list of
// them: a statement is E0922 at the invocation.
stmt :: fn() -> code { return #quote { x := 1 } }
nothing :: fn() -> code { return #quote {} }
@nothing()
@stmt()
