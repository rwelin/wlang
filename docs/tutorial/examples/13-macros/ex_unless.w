fmt :: import "std/fmt"

// @unless(cond) { body } runs body when cond is false.
unless :: fn(cond: code, body: code) -> code {
    return #quote {
        if !($(cond)) {
            $(body)
        }
    }
}

main :: fn(sys: *System) -> int {
    for n in 0..4 {
        @unless(n % 2 == 0) {
            _ = fmt.print(sys.stdout, "% is odd\n", n)
        }
    }
    return 0
}
