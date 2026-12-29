// rules: type.name.canonical generic.typefn.created
// kind: run
// only a nominal type created by the instantiation's own body is named
// after it; any other result keeps its own canonical name
fmt :: import "std/fmt"
S :: struct { x: int }
A :: fn($T: type) -> type { return [2]T }
B :: fn($T: type) -> type { return S }
C :: fn($T: type) -> type { return struct { v: T } }
D :: fn($T: type) -> type { return C(T) }
E :: fn($T: type) -> type { return T }
F :: fn($T: type) -> type { return distinct T }
G :: fn($T: type) -> type {
    N :: struct { v: T }
    return N
}
H :: fn($T: type) -> type {
    N :: struct { v: T }
    return struct { n: N }
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n%\n%\n%\n%\n", type_name(A(int)), type_name(B(int)), type_name(C(int)),
        type_name(D(int)), type_name(E(bool)), type_name(F(u8)))
    _ = fmt.print(sys.stdout, "% %\n", D(int) == C(int), B(bool) == S)
    h : H(int) = .{n = .{v = 1}}
    _ = fmt.print(sys.stdout, "% % %\n", type_name(G(int)), type_name(H(int)), any_type_name(to_any(&h.n)))
    return 0
}
