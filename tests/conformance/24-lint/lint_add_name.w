// rules: lint.add lint.add.scope
// kind: compile-error
// flags: --lib --lint-add=lint.switch_else_of(Color)+lint.nope
// An error in the expression of --lint-add is located in the file
// --lint-add, whose one line is the expression; only the root module's
// names and std modules are in scope.
Color :: enum { red; green }
