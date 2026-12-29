fmt :: import "std/fmt"
io  :: import "std/io"

Color :: enum { red; green; blue }

describe :: fn(c: Color) -> string {
    switch c {
    case .red:   return "warm"
    case .green, .blue: return "cool"
    }
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    for i in 0..3 {
        defer _ = io.write_str(out, " (end of iteration)\n")
        if i == 0 {
            _ = io.write_str(out, "zero")
        } else if i % 2 == 0 {
            _ = io.write_str(out, "even")
        } else {
            _ = io.write_str(out, "odd")
        }
    }
    primes := [_]int.{ 2, 3, 5, 7 }
    for p, i in primes {
        _ = fmt.print(out, "primes[%] = %\n", i, p)
    }
    for c, off in "héllo" {
        _ = fmt.print(out, "% at byte %\n", c, off)
    }
    n := 0
    outer: for a in 0..10 {
        for b in 0..10 {
            if a * b > 20 { break outer }
            n += 1
        }
    }
    _ = fmt.print(out, "n = %, red is %\n", n, describe(.red))
    return 0
}
