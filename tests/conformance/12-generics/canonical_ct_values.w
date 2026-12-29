// rules: type.name.canonical type.name.ct_value
// kind: run
// the canonical form of each kind of compile-time argument, in the name of
// a type-function instantiation
fmt :: import "std/fmt"
Oops :: error "oops"
S :: struct { a: int; b: bool }
U :: union { i: int; n }
V :: union { n; i: int }
E :: enum { x; y }
M :: distinct int
DE :: distinct E
P :: fn($T: type, $v: T) -> type { return struct { x: int } }
f :: fn() {}
show :: fn(sys: *System, s: string) { _ = fmt.print(sys.stdout, "%\n", s) }
main :: fn(sys: *System) -> int {
    show(sys, type_name(P(f64, 1.5)))
    show(sys, type_name(P(f32, 0.1)))
    show(sys, type_name(P(f64, -0.0)))
    show(sys, type_name(P(f64, 1e300)))
    show(sys, type_name(P(i8, -3)))
    show(sys, type_name(P(u64, 18446744073709551615)))
    show(sys, type_name(P(M, cast(M, 5))))
    show(sys, type_name(P(bool, false)))
    show(sys, type_name(P(rune, 'x')))
    show(sys, type_name(P(rune, '\n')))
    show(sys, type_name(P(rune, '"')))
    show(sys, type_name(P(rune, '\'')))
    show(sys, type_name(P(rune, '\\')))
    show(sys, type_name(P(rune, 'é')))
    show(sys, type_name(P(rune, '\0')))
    show(sys, type_name(P(rune, '\u{7f}')))
    show(sys, type_name(P(string, "a\"b\\c\nd\te\u{1}'\r")))
    show(sys, type_name(P(string, "é€")))
    show(sys, type_name(P(Error, Oops)))
    show(sys, type_name(P(Error, ok)))
    show(sys, type_name(P(fn(), f)))
    show(sys, type_name(P(?int, none)))
    show(sys, type_name(P(?int, 3)))
    show(sys, type_name(P(U, U.i(4))))
    show(sys, type_name(P(U, U.n)))
    show(sys, type_name(P(?V, V.i(2))))
    show(sys, type_name(P(V, V.{})))
    show(sys, type_name(P(E, .y)))
    show(sys, type_name(P(DE, cast(DE, E.y))))
    show(sys, type_name(P([2]int, .{1, 2})))
    show(sys, type_name(P(S, .{a = 1, b = true})))
    show(sys, type_name(P(S, S.{})))
    show(sys, type_name(P([2]S, .{})))
    return 0
}
