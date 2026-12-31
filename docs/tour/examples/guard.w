fmt :: import "std/fmt"
str :: import "std/str"

pub NoComma :: error "expected x,y"

Point :: struct { x: i64; y: i64 }

// The point in text such as "3,4".
parse_point :: fn(s: string) -> (Point, Error(str.Detail)) {
    comma := str.find(s, ",") else { return _, NoComma }        // an optional: none runs the block
    x := str.parse_int(s[..comma], 10) else err, d { return _, err, d }
    y := str.parse_int(s[comma + 1..], 10) else err, d {
        return _, err, .{ offset = comma + 1 + d.offset }
    }
    return .{ x = x, y = y }, ok
}

main :: fn(sys: *System) -> int {
    inputs := [_]string.{ "3,4", "34", "3,4x" }
    for s in inputs {
        p := parse_point(s) else err, d {
            _ = fmt.print(sys.stdout, "%: ", s)
            _ = str.show(sys.stdout, err, d)
            _ = fmt.print(sys.stdout, "\n")
            continue
        }
        _ = fmt.print(sys.stdout, "%: (%, %)\n", s, p.x, p.y)
    }
    return 0
}
