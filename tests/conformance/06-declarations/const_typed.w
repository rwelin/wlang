// rules: decl.const.typed expr.named_const.typed decl.const.comptime
// kind: run
fmt :: import "std/fmt"
N :: 10
M : u8 : 200
F : f32 : 1.5
main :: fn(sys: *System) -> int {
    L : i16 : -3
    _ = fmt.print(sys.stdout, "% % % %\n", type_name(type_of(N)), type_name(type_of(M)), type_name(type_of(F)), type_name(type_of(L)))
    _ = fmt.print(sys.stdout, "% % % %\n", N, M, F, L)
    return 0
}
