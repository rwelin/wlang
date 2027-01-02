// rules: lint.add diag.report.syntax_first
// kind: compile-error
// flags: --lib --lint-add=lint.switch_else)
// A syntax error in the expression of --lint-add is located in the file
// --lint-add; syntax errors come first, so the program is not checked.
x :: undefined_name
