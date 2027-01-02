// rules: ct.trap.dep ct.trap.stmt trap.report.query
// kind: trap
// A dependent trap in an assignment's place and value: it traps only when
// it runs.
fmt :: import "std/fmt"
P :: struct { a: int }
f :: fn($T: type, deep: bool) -> int {
    arr: [4]int
    if deep {
        arr[field_info(T, 1).offset] = field_info(T, 2).offset
    }
    return arr[0]
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", f(P, false))
    _ = fmt.print(sys.stdout, "%\n", f(P, true))
    return 0
}
