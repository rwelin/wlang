// rules: type.identity.nominal type.identity.alias
// kind: run
fmt :: import "std/fmt"
A :: struct { x: int }
B :: struct { x: int }
C :: A
E1 :: enum { a }
E2 :: enum { a }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", A == B, A == C, E1 == E2, distinct int == distinct int)
    return 0
}
