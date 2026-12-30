pub two :: fn() -> int { return 2 }
// not selected (no --all): parsed, not checked
test "broken" {
    x: int = "not an int"
    undefined_name()
}
test "broken" {}
test "param" (n: int) {}
