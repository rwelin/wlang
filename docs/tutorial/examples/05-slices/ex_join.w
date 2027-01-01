fmt :: import "std/fmt"
str :: import "std/str"

// The parts with sep between them, in memory from a; free it with str.free.
join :: fn(a: *Allocator, parts: []string, sep: string) -> (string, Error) {
    b := str.builder(a)
    for p, i in parts {
        if i > 0 {
            err := str.append(&b, sep)
            if err != ok {
                str.builder_release(&b)
                return _, err
            }
        }
        err := str.append(&b, p)
        if err != ok {
            str.builder_release(&b)
            return _, err
        }
    }
    return str.finish(&b), ok
}

main :: fn(sys: *System) -> int {
    parts := [_]string.{ "a", "b", "c" }
    s, err := join(sys.alloc, parts[..], " + ")
    if err != ok { return 1 }
    defer str.free(sys.alloc, s)
    _ = fmt.print(sys.stdout, "%\n", s)
    return 0
}
