// rules: test.decl.unique macro.phase.module
// kind: compile-error
// cmd: test
// A generated test with the name of another test of the module.
gen :: fn(a: code) -> code { return #quote { test $(a) {} } }
test "same" {}
@gen("same")
