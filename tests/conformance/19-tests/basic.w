// rules: test.decl.form test.run.select test.run.isolated test.output.format test.exit
// kind: test
fmt :: import "std/fmt"
str :: import "std/str"
add :: fn(a: int, b: int) -> int { return a + b }
test "addition" {
    assert(add(2, 3) == 5)
}
test "with system" (sys: *System) {
    s, err := str.clone(sys.alloc, "copy")
    assert(err == ok)
    defer str.free(sys.alloc, s)
    _ = fmt.print(sys.stdout, "captured: %\n", s)
    assert(s == "copy")
}
test "failing assert" (sys: *System) {
    _ = fmt.print(sys.stdout, "about to fail\n")
    x := 3
    assert(x == 4, "x is %", x)
}
test "leaks" (sys: *System) {
    s, err := str.clone(sys.alloc, "forgotten")
    assert(err == ok)
    assert(len(s) == 9)
}
test "overflow is a failure" {
    x: u8 = 255
    x += 1
}
test "after a failure the run continues" {
    assert(true)
}
main :: fn(sys: *System) -> int { return 0 }
