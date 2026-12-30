pub two :: fn() -> int { return 2 }
// not selected, but parsed: the syntax error is reported
test "broken" {
    x := (1 +
}
