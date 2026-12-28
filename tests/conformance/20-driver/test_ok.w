// rules: build.driver.commands test.exit
// kind: test
// flags: --diag-format=codes
// w test exits 0 when every test passes
test "a" { assert(true) }
