// rules: ctarget.layout type.struct.layout type.union.layout
// kind: c-run
fmt :: import "std/fmt"
P :: struct { a: u8; b: i64; c: u16 }
U :: union { x: u8; y: [3]i32; z }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % % % %\n", size_of(P), align_of(P), size_of(U), align_of(U), size_of(?P), size_of(?u8))
    return 0
}
