// The examples of std/fmt, shown in its reference (std/STYLE.md §11).
fmt :: import "std/fmt"
str :: import "std/str"

test "example: fmt" (sys: *System) {
    err := fmt.print(sys.stdout, "% + % = %, 100%%\n", 1, 2.5, 1 + 2.5)
    assert(err == ok)
}

test "example: fmt.append" (sys: *System) {
    b := str.builder(sys.alloc)
    err := fmt.append(&b, "%: % %", "point", 3, true)
    assert(err == ok)
    s := str.finish(&b)
    defer str.free(sys.alloc, s)
    assert(s == "point: 3 true")
}
