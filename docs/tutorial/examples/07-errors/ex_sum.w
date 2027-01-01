fmt :: import "std/fmt"
str :: import "std/str"

// The sum of the numbers in xs; the first error stops it.
sum :: fn(xs: []string) -> (int, Error) {
    total := 0
    for x in xs {
        n := str.parse_int(x, 10) else err { return _, err }
        total += n
    }
    return total, ok
}

main :: fn(sys: *System) -> int {
    good := [_]string.{ "1", "20", "300" }
    bad := [_]string.{ "1", "two", "3" }
    for xs in [_][]string.{ good[..], bad[..] } {
        total := sum(xs) else err {
            _ = fmt.print(sys.stdout, "error: %\n", error_message(err))
            continue
        }
        _ = fmt.print(sys.stdout, "sum %\n", total)
    }
    return 0
}
