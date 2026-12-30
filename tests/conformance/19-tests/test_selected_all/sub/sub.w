pub two :: fn() -> int { return 2 }
// selected by --all: checked
test "broken" {
    x: int = "not an int"
    undefined_name()
}
test "broken" {}
test "param" (n: int) {}
