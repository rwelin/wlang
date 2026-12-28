// rules: type.union.layout type.layout.multiple type.union.variants
// kind: run
fmt :: import "std/fmt"
A :: union { a: u8; b: i64; c }
B :: union { a; b }
C :: union { x: u16; y: [3]u8 }
D :: union { s: string; n: u32 }
E :: enum u8 { k }
F :: union { e: E }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", size_of(A), align_of(A))
    _ = fmt.print(sys.stdout, "% %\n", size_of(B), align_of(B))
    _ = fmt.print(sys.stdout, "% %\n", size_of(C), align_of(C))
    _ = fmt.print(sys.stdout, "% %\n", size_of(D), align_of(D))
    _ = fmt.print(sys.stdout, "% %\n", size_of(F), align_of(F))
    return 0
}
