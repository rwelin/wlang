// The tests of std/fmt.

// Fails unless format with its argument prints as want.
is :: fn(a: *Allocator, want: string, format: string, args: ..any) {
    s, err := sprint(a, format, ..args)
    if err != ok { panic("sprint failed: %", err) }
    if s != want { panic("got \"%\", want \"%\"", s, want) }
    str.free(a, s)
}

test "hex" (sys: *System) {
    a := sys.alloc
    is(a, "ff -1a 0 7fffffffffffffff", "% % % %", hex(255), hex(-26), hex(0), hex(9223372036854775807))
    big: u64 = 0xFFFF_FFFF_FFFF_FFFF
    is(a, "-8000000000000000 ffffffffffffffff", "% %", hex(-9223372036854775807 - 1), hex(big))
    x: i8 = -128
    y: u8 = 200
    is(a, "-80 c8", "% %", hex(x), hex(y))
    is(a, "000a 1234 -0001", "% % %", hex_width(10, 4), hex_width(0x1234, 2), hex_width(-1, 4))
    b := [3]u8.{ 0, 0xFF, 0x10 }
    is(a, "00ff10", "%", hex_bytes(b[..]))
}

test "pad" (sys: *System) {
    a := sys.alloc
    is(a, "[   42][42   ][héllo]", "[%][%][%]", pad(5, 42), pad(-5, 42), pad(3, "héllo"))
    is(a, "[  é]", "[%]", pad(3, 'é'))
    is(a, "[   ff]", "[%]", pad(5, hex(255)))
    is(a, "[x]", "[%]", pad(0, "x"))
}

test "fixed" (sys: *System) {
    a := sys.alloc
    is(a, "3.14 2.67 -2 2 0", "% % % % %", fixed(3.14159, 2), fixed(2.675, 2), fixed(-1.5, 0), fixed(2.5, 0), fixed(0.5, 0))
    is(a, "1.000 -0.00 0.1000000000000000055511151231257827021182", "% % %", fixed(1.0, 3), fixed(-0.001, 2), fixed(0.1, 40))
    is(a, "179769313486231570814527423731704356798070567525844996598917476803157260780028538760589558632766878171540458953514382464234321326889464182768467546703537516986049910576551282076245490090389328944075868508455133942304583236903222948165808559332123348274797826204144723168738177180919299881250404026184124858368.00", "%", fixed(1.7976931348623157e308, 2))
    is(a, "0.000000000000000000000000000000000000000", "%", fixed(4.9406564584124654e-324, 39))
    is(a, "nan inf -inf", "% % %", fixed(0.0 / 0.0, 2), fixed(1.0 / 0.0, 2), fixed(-1.0 / 0.0, 2))
    is(a, "1e22: 10000000000000000000000.0", "1e22: %", fixed(1e22, 1))
    is(a, "0.0000000000000000000000000000000000000000", "%", fixed(1e-300, 40))
    is(a, "0.0000000000000000000000000000000000000001", "%", fixed(0.5e-40 + 1e-56, 40))
}

test "quoted" (sys: *System) {
    a := sys.alloc
    is(a, "\"a\\\"b\\\\c\\n\\t\\r\\0\\x01\\x7f é\"", "%", quoted("a\"b\\c\n\t\r\0\x01\x7f é"))
}

Point :: struct { x: int; y: int }

write_point :: fn(w: *Writer, v: any) -> Error {
    p := from_any(Point, v)
    return print(w, "(%, %)", p.x, p.y)
}

test "custom and sprint" (sys: *System) {
    p := Point.{ x = 1, y = -2 }
    is(sys.alloc, "p = (1, -2)", "p = %", custom(to_any(&p), write_point))
    is(sys.alloc, "%100", "%%%", 100)
}

Suit :: enum { hearts; spades }
Shape :: union { circle: f64; empty }
Hand :: struct { name: string; suit: Suit; c: rune; cards: []int; shape: Shape; size: f32; best: ?Point }

test "values" (sys: *System) {
    a := sys.alloc
    none_p: ?Point = none
    is(a, "spades .{x = 1, y = -2} none .circle(0.5) .empty", "% % % % %",
        Suit.spades, Point.{ x = 1, y = -2 }, none_p, Shape.circle(0.5), Shape.empty)
    xs := [3]int.{ 1, 2, 3 }
    h := Hand.{ name = "a \"b\"", suit = .hearts, c = '\n', cards = xs[1..], shape = .empty, size = 0.1, best = Point.{} }
    is(a, ".{name = \"a \\\"b\\\"\", suit = .hearts, c = '\\n', cards = [2, 3], shape = .empty, size = 0.1, best = .{x = 0, y = 0}}", "%", h)
    is(a, "[1, 2, 3] [] <*[3]i64>", "% % %", xs, xs[0..0], &xs)
    is(a, "[   spades]", "[%]", pad(9, Suit.spades))
}
