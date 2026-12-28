// rules: type.struct.layout type.layout.multiple type.struct.fields
// kind: run
fmt :: import "std/fmt"
A :: struct { a: u8; b: i64; c: u16 }
B :: struct {}
C :: struct { a: u8; b: u8 }
D :: struct { x: u16; y: [3]u8; z: u32 }
E :: struct { inner: C; f: f32 }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", size_of(A), align_of(A))
    _ = fmt.print(sys.stdout, "% %\n", size_of(B), align_of(B))
    _ = fmt.print(sys.stdout, "% %\n", size_of(C), align_of(C))
    _ = fmt.print(sys.stdout, "% %\n", size_of(D), align_of(D))
    _ = fmt.print(sys.stdout, "% %\n", size_of(E), align_of(E))
    return 0
}
