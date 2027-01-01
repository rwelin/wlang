// rules: conf.later.report diag.report.syntax_first
// kind: compile-error
// flags: --lib
// E0001 is not a syntax error: with a syntax error in the file only that is
// reported.
f :: fn() { #unchecked { } }
g :: fn() { x := }
