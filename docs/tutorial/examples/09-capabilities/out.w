fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    o := fmt.out(sys.stdout)
    for i in 1..4 {
        fmt.put(&o, "line %\n", i)
    }
    fmt.out_error(&o) else err {
        _ = fmt.print(sys.stderr, "out: %\n", error_message(err))
        return 1
    }
    return 0
}
