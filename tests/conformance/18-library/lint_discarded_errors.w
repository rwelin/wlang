// rules: std.lint.standard
// kind: compile-error
// cmd: test
// lint.discarded_errors reports each `_` that discards an Error result in
// a test (also in tests and statements that invocations generate);
// discards outside tests and of other results are not reported.
lint  :: import "std/lint"
check :: import "std/check"

#lint lint.discarded_errors

Bad :: error "bad"
fail :: fn() -> Error { return Bad }
pair :: fn() -> (int, Error) { return 1, ok }
detail :: fn() -> (int, Error(int)) { return 2, ok }
num :: fn() -> int { return 3 }

helper :: fn() {
    _ = fail()
}

discard :: fn(e: code) -> code { return #quote { _ = $(e) } }
gen_test :: fn() -> code { return #quote { test "generated" { _ = fail() } } }

@gen_test()

test "discards" {
    _ = fail()
    x, _ := pair()
    y, _, d := detail()
    _ = num()
    _, err := pair()
    assert(err == ok && x == 1 && y == 2 && d == 0)
    @discard(fail())
    @check.eq(num(), 3)
}
