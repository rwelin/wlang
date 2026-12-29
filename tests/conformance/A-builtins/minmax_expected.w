// rules: builtin.minmax.expected
// kind: run
// The expected type of min, max and abs reaches their untyped arguments.
fmt :: import "std/fmt"

E : u8 : max(1, 2)
D : f32 : min(0.5, 0.25)
B : i8 : abs(-128 + 1)

pick :: fn(n: i32, h: u16) -> (i32, u16) {
    return min(n, 1), max(3, h)
}

main :: fn(sys: *System) -> int {
    w := sys.stdout
    x : u8 = min(3, 4)
    y : f64 = max(1, 2.5)
    z : u8 = max(250, x) +% 10
    a, b := pick(-7, 2)
    c : f32 = abs(-1.5)
    _ = fmt.print(w, "% % % % % % % % %\n", E, cast(f64, D), B, x, y, z, a, b, cast(f64, c))
    _ = fmt.print(w, "% % %\n", type_name(type_of(E)), type_name(type_of(a)), type_name(type_of(b)))
    return 0
}
