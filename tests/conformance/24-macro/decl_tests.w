// rules: macro.phase.module test.run.select
// kind: test
// Generated tests run at the location of their invocation, in the order
// of the result.
gen :: fn(a: code, b: code) -> code {
    return #quote {
        test $(a) {}
        test $(b) {}
    }
}
test "first" {}
@gen("generated 1", "generated 2")
test "last" {}
