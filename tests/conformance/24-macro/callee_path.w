// rules: macro.call.callee
// kind: compile-error
// E0920 is at the last name of the path.
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = @fmt.print(sys.stdout, "x")
    return 0
}
