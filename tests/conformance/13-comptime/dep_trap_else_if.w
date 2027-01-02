// rules: ct.trap.dep ct.trap.stmt ct.must.exec
// kind: run
// A dependent trap in an else-if condition is its own trap statement: it
// traps only when the earlier conditions fail.
fmt :: import "std/fmt"
f :: fn($T: type, a: bool) -> int {
    if a {
        return 1
    } else if field_info(T, 0).offset > 0 {
        return 2
    }
    return 3
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", f(int, true))
    return 0
}
