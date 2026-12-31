// rules: lint.enable expr.assignable
// kind: compile-error
// flags: --lib
// The operand of #lint is a lint.Lint (E0450 at the operand).
lint :: import "std/lint"

#lint 1
#lint lint.deny
#lint lint.discarded_errors.run
