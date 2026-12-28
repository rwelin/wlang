// rules: stmt.switch.no_fallthrough stmt.switch.values
// kind: run
fmt :: import "std/fmt"
E :: enum { a; b; c }
main :: fn(sys: *System) -> int {
    for e in [3]E.{ .a, .b, .c } {
        switch e {
        case .a:
        case .b:
            _ = fmt.print(sys.stdout, "b ")
        case .c:
            _ = fmt.print(sys.stdout, "c ")
        }
    }
    _ = fmt.print(sys.stdout, "\n")
    return 0
}
