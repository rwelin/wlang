// rules: generic.any.ids
// kind: run
// type ids are nonzero and follow the byte-wise order of canonical names
fmt :: import "std/fmt"
A :: struct { x: int }
B :: struct { y: int }
main :: fn(sys: *System) -> int {
    a := type_id(A)
    b := type_id(B)
    _ = fmt.print(sys.stdout, "% % %\n", a != 0, a < b, type_id(bool) < type_id(string))
    return 0
}
