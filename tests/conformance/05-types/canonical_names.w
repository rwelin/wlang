// rules: type.name.canonical ct.introspect.v0 ct.typeinfo.def
// kind: run
fmt :: import "std/fmt"
list :: import "std/list"
str :: import "std/str"
Node :: struct { v: int }
Color :: enum { red }
P :: fn($T: type, $N: int, $s: string) -> type { return struct { x: [N]T } }
Q :: fn($b: bool, $c: Color) -> type { return struct {} }
main :: fn(sys: *System) -> int {
    w := sys.stdout
    _ = fmt.print(w, "%\n%\n%\n", type_name(int), type_name(uint), type_name(*[]?i32))
    _ = fmt.print(w, "%\n%\n", type_name([3]u8), type_name(fn(a: int, b: ..string) -> (bool, Error)))
    _ = fmt.print(w, "%\n%\n", type_name(unsafe fn()), type_name(fn(x: f64) -> rune))
    _ = fmt.print(w, "%\n%\n%\n", type_name(Node), type_name(Color), type_name(str.Builder))
    Local :: struct { a: u8 }
    _ = fmt.print(w, "%\n%\n", type_name(Local), type_name(list.List(int)))
    _ = fmt.print(w, "%\n%\n", type_name(P(int, 3, "q")), type_name(Q(true, .red)))
    _ = fmt.print(w, "%\n%\n", type_name(TypeInfo), type_name(System))
    return 0
}
