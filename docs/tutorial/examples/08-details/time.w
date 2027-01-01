fmt :: import "std/fmt"
str :: import "std/str"

NoColon :: error "expected hours:minutes"

// The minutes since midnight of a time such as "9:30".
parse_time :: fn(s: string) -> (int, Error(str.Detail)) {
    colon := str.find(s, ":") else { return _, NoColon }
    h := str.parse_int(s[..colon], 10) else return    // error and detail unchanged
    m := str.parse_int(s[colon + 1..], 10) else err, d {
        return _, err, .{ offset = colon + 1 + d.offset, expected = d.expected }    // an offset in s
    }
    return h * 60 + m, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "9:30", "930", "9:3x", "12:05" }
    for s in inputs {
        t := parse_time(s) else err, d {
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = str.show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "% is minute %\n", s, t)
    }
    return 0
}
