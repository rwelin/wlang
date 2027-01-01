// rules: build.driver.test test.output.format test.exit
// kind: c-run
// flags: --test
// w build --test: an executable that runs the tests as w test does (no
// main needed), with its output and exit status
test "passes" { assert(1 + 1 == 2) }
test "fails" {
    x := 2
    assert(x == 3)
}
