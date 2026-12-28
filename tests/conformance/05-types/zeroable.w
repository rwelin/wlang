// rules: type.zero.def type.zero.bits ct.introspect.v0
// kind: run
fmt :: import "std/fmt"
S :: struct { a: int; p: ?*int; xs: []*int }
T :: struct { a: int; p: *int }
E0 :: enum { a = 1; b = 0 }
E1 :: enum { a = 1; b = 2 }
U0 :: union { a: int; b: *int }
U1 :: union { a: *int; b: int }
F :: fn()
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", is_zeroable(S), is_zeroable(T), is_zeroable(E0), is_zeroable(E1))
    _ = fmt.print(sys.stdout, "% % % %\n", is_zeroable(U0), is_zeroable(U1), is_zeroable([0]*int), is_zeroable([1]*int))
    _ = fmt.print(sys.stdout, "% % % %\n", is_zeroable(?F), is_zeroable(F), is_zeroable(any), is_zeroable(?any))
    _ = fmt.print(sys.stdout, "% % %\n", is_zeroable(rawptr), is_zeroable(string), is_zeroable(distinct *int))
    e : E0
    _ = fmt.print(sys.stdout, "%\n", e)
    return 0
}
