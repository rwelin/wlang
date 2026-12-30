// rules: ct.typeinfo.def ct.only.opt
// kind: run
// The variants with parts: element, target and payload types, counts.
fmt :: import "std/fmt"
S :: struct { a: int; b: bool }
E :: enum u8 { x; y; z }
U :: union { n: int; s: string; none_ }
D :: distinct S
main :: fn(sys: *System) -> int {
    a :: unwrap(type_info([3]u16).array)
    _ = fmt.print(sys.stdout, "array % %\n", a.len, type_name(a.elem))
    _ = fmt.print(sys.stdout, "slice %\n", type_name(#run unwrap(type_info([]f32).slice)))
    _ = fmt.print(sys.stdout, "pointer %\n", type_name(#run unwrap(type_info(*S).pointer)))
    _ = fmt.print(sys.stdout, "optional %\n", type_name(#run unwrap(type_info(?*S).optional)))
    _ = fmt.print(sys.stdout, "record %\n", unwrap(type_info(S).record))
    e :: unwrap(type_info(E).enumeration)
    _ = fmt.print(sys.stdout, "enumeration % %\n", type_name(e.backing), e.members)
    _ = fmt.print(sys.stdout, "tagged %\n", unwrap(type_info(U).tagged))
    _ = fmt.print(sys.stdout, "distinct %\n", type_name(#run unwrap(type_info(D).distinct_type)))
    _ = fmt.print(sys.stdout, "%\n", type_info(S).pointer == none)
    return 0
}
