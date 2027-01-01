fmt :: import "std/fmt"

Empty    :: error "empty number"
BadDigit :: error "not a decimal digit"
TooLarge :: error "number too large"

// The value of a decimal number such as "1234".
parse_uint :: fn(s: string) -> (int, Error) {
    if len(s) == 0 {
        return _, Empty
    }
    n := 0
    for c in s {
        if c < '0' || c > '9' {
            return _, BadDigit
        }
        digit := cast(int, c) - '0'
        m, fits := mul_checked(n, 10)
        sum, fits2 := add_checked(m, digit)
        if !fits || !fits2 {
            return _, TooLarge
        }
        n = sum
    }
    return n, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "1234", "", "12x4", "99999999999999999999" }
    for s in inputs {
        n, err := parse_uint(s)
        switch err {
        case ok:
            _ = fmt.print(sys.stdout, "\"%\" is %\n", s, n)
        case Empty:
            _ = fmt.print(sys.stdout, "skipping an empty input\n")
        else:
            _ = fmt.print(sys.stdout, "\"%\": % (%)\n", s, error_message(err), error_name(err))
        }
    }
    return 0
}
