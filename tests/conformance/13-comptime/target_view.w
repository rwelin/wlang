// rules: ct.target.view mem.target.ct_memory
// kind: run
// compile-time code sees the target's sizes, layouts and integer behaviour
fmt :: import "std/fmt"
P :: struct { a: u8; b: i64; c: u16 }
wrap :: fn(x: u8) -> u8 { return x +% 200 }
main :: fn(sys: *System) -> int {
    k :: size_of(P)
    a :: align_of(P)
    w :: wrap(100)
    r := wrap(100)
    _ = fmt.print(sys.stdout, "% % % % % %\n", k, size_of(P), a, align_of(P), w, r)
    return 0
}
