// rules: type.rawptr.ops mem.unsafe.rawptr
// kind: run
fmt :: import "std/fmt"
S :: struct { p: rawptr }
main :: fn(sys: *System) -> int {
    a : rawptr
    s := S.{}
    b := a
    _ = fmt.print(sys.stdout, "% % % %\n", a == b, s.p == a, a != b, size_of(rawptr))
    return 0
}
