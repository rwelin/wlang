// rules: syn.enum.backing type.enum.backing
// kind: run
fmt :: import "std/fmt"
A :: enum { x; y }
B :: enum u8 { x; y }
C :: enum i16 { x = -1; y }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", size_of(A), size_of(B), size_of(C))
    _ = fmt.print(sys.stdout, "% %\n", cast(int, C.x), cast(int, C.y))
    return 0
}
