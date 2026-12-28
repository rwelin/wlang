// rules: stmt.switch.types type.ptr.autoderef
// kind: run
fmt :: import "std/fmt"
U :: union { n: int; s: string }
main :: fn(sys: *System) -> int {
    u := U.s("str")
    p := &u
    switch p {
    case .n(x): _ = fmt.print(sys.stdout, "n %\n", x)
    case .s(s): _ = fmt.print(sys.stdout, "s %\n", s)
    }
    return 0
}
