// rules: ct.once generic.typefn.created
// kind: run
// a type-function call is evaluated as if once per build: calls with the
// same arguments, anywhere, denote the one struct type it creates
fmt :: import "std/fmt"
Box :: fn($T: type) -> type { return struct { v: T } }
IntBox :: Box(int)
get :: fn(b: Box(int)) -> int { return b.v }
main :: fn(sys: *System) -> int {
    a: Box(int) = .{ v = 7 }
    b: IntBox = a
    _ = fmt.print(sys.stdout, "% % % %\n", get(b), Box(int) == IntBox, type_id(Box(int)) == type_id(IntBox), Box(int) == Box(u8))
    _ = fmt.print(sys.stdout, "%\n", type_name(Box(int)))
    return 0
}
