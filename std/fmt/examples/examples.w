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

test "example: fmt.sprint" (sys: *System) {
    s, err := fmt.sprint(sys.alloc, "% items at %", 3, fmt.fixed(9.5, 2))
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "3 items at 9.50")
}

test "example: fmt.hex" (sys: *System) {
    s, err := fmt.sprint(sys.alloc, "% % %", fmt.hex(255), fmt.hex_width(10, 4), fmt.hex(-1))
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "ff 000a -1")
}

test "example: fmt.pad" (sys: *System) {
    s, err := fmt.sprint(sys.alloc, "[%][%]", fmt.pad(5, 42), fmt.pad(-5, "ab"))
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "[   42][ab   ]")
}

test "example: fmt.quoted" (sys: *System) {
    s, err := fmt.sprint(sys.alloc, "%", fmt.quoted("say \"hi\"\n"))
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "\"say \\\"hi\\\"\\n\"")
}

// A type of the program, and how it prints.
Point :: struct { x: int; y: int }

write_point :: fn(w: *fmt.Writer, v: any) -> Error {
    p := from_any(Point, v)
    return fmt.print(w, "(%, %)", p.x, p.y)
}

test "example: fmt.custom" (sys: *System) {
    p := Point.{ x = 1, y = 2 }
    s, err := fmt.sprint(sys.alloc, "p = %", fmt.custom(to_any(&p), write_point))
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "p = (1, 2)")
}

test "example: fmt.out" (sys: *System) {
    // many lines, one check at the end
    o := fmt.out(sys.stdout)
    for i in 0..3 { fmt.put(&o, "line %\n", i) }
    assert(fmt.out_error(&o) == ok)
}
