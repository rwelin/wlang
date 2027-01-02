// rules: lint.add lint.enable
// kind: compile-error
// flags: --lib --lint-add=ITEMS
// The expression of --lint-add must be a lint.Lint, like the operand of
// #lint (E0450).
ITEMS :: 3
