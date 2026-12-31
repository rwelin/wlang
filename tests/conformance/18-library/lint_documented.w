// rules: std.lint.standard lex.comment.doc
// kind: compile-error
// flags: --lib
// lint.documented reports each pub declaration without a doc comment.
lint :: import "std/lint"

#lint lint.documented

// Documented.
pub a :: 1

pub b :: 2

// A doc comment above the tags counts.
#tag 1
pub c :: fn() {}

// Not pub: not reported either way.
d :: 4
e :: 5

pub F :: struct { x: int }
