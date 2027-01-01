// rules: std.meta.api ffi.ctype.def
// kind: run
// std/meta: field indices and offsets in the target layout, and
// C-compatibility, evaluated at compile time.
fmt :: import "std/fmt"
meta :: import "std/meta"
c :: import "std/c"
S :: struct { a: u8; b: int; c: [3]i16 }
Cs :: struct { x: c.int; y: c.double; e: E; s: S }
P :: struct { p: *int }
E :: enum u8 { x; y }
U :: union { n: int }
D :: distinct Cs
F :: unsafe fn(x: c.int, y: rawptr) -> c.double
G :: fn(x: c.int)
H :: unsafe fn(s: string)
OFFSETS :: [_]int.{ meta.offset_of(S, "a"), meta.offset_of(S, "b"), meta.offset_of(S, "c"), meta.offset_of(Cs, "s") }
main :: fn(sys: *System) -> int {
    for o in OFFSETS { _ = fmt.print(sys.stdout, "% ", o) }
    _ = fmt.print(sys.stdout, "\n% % %\n", #run meta.field_index(S, "c"), #run meta.field_index(S, "z"), #run meta.field_index(int, "a"))
    _ = fmt.print(sys.stdout, "% % % %\n", #run meta.field_count(S), #run meta.field_count(Cs), #run meta.member_count(E), #run meta.variant_count(U))
    ok := [_]bool.{ #run meta.is_c_compatible(i8), #run meta.is_c_compatible(f32), #run meta.is_c_compatible(bool),
        #run meta.is_c_compatible(rawptr), #run meta.is_c_compatible(E), #run meta.is_c_compatible([4]u16),
        #run meta.is_c_compatible(S), #run meta.is_c_compatible(Cs), #run meta.is_c_compatible(D), #run meta.is_c_compatible(F) }
    not := [_]bool.{ #run meta.is_c_compatible(*int), #run meta.is_c_compatible([]u8), #run meta.is_c_compatible(string),
        #run meta.is_c_compatible(?int), #run meta.is_c_compatible(U), #run meta.is_c_compatible(any),
        #run meta.is_c_compatible(P), #run meta.is_c_compatible(G), #run meta.is_c_compatible(H), #run meta.is_c_compatible(rune) }
    for b in ok { _ = fmt.print(sys.stdout, "% ", b) }
    _ = fmt.print(sys.stdout, "\n")
    for b in not { _ = fmt.print(sys.stdout, "% ", b) }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
