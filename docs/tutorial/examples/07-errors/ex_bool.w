fmt :: import "std/fmt"

NotBool :: error "expected true or false"

parse_bool :: fn(s: string) -> (bool, Error) {
    if s == "true" { return true, ok }
    if s == "false" { return false, ok }
    return _, NotBool
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "true", "yes", "false" }
    for s in inputs {
        b := parse_bool(s) else err {
            _ = fmt.print(sys.stdout, "%: %\n", s, error_message(err))
            continue
        }
        _ = fmt.print(sys.stdout, "%: %\n", s, !b)
    }
    return 0
}
