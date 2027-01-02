// rules: lint.add std.lint.switch_else
// kind: compile-error
// flags: --lib --lint-add=lint.switch_else_of(int)
// switch_else_of requires an enum or union type: the instantiation's
// requires clause (E0607) is located in --lint-add.
x :: 1
