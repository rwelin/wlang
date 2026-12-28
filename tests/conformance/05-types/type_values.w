// rules: type.type.ct_only type.identity.predeclared type.identity.structural type.identity.alias
// kind: run
fmt :: import "std/fmt"
Int :: int
A :: struct { x: int }
B :: A
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", int == i64, i32 == i64, uint == u64, u64 == i64)
    _ = fmt.print(sys.stdout, "% % %\n", []int == []i64, *[3]Int == *[3]i64, ?[]u8 == ?[]i8)
    _ = fmt.print(sys.stdout, "% % %\n", A == B, (fn(x: int) -> bool) == (fn(y: i64) -> bool), type_name(B))
    return 0
}
