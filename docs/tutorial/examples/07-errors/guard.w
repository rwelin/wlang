fmt :: import "std/fmt"
str :: import "std/str"

NoColon    :: error "expected hours:minutes"
OutOfRange :: error "no such time of day"

// The minutes since midnight of a time such as "9:30".
parse_time :: fn(s: string) -> (int, Error) {
    colon := str.find(s, ":") else { return _, NoColon }
    h := str.parse_int(s[..colon], 10) else err { return _, err }
    m := str.parse_int(s[colon + 1..], 10) else err { return _, err }
    if h < 0 || h > 23 || m < 0 || m > 59 {
        return _, OutOfRange
    }
    return h * 60 + m, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "9:30", "930", "9:3x", "25:00", "12:05" }
    for s in inputs {
        t := parse_time(s) else err {
            _ = fmt.print(sys.stdout, "%: %\n", s, error_message(err))
            continue
        }
        _ = fmt.print(sys.stdout, "% is minute %\n", s, t)
    }
    return 0
}
