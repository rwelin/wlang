fmt :: import "std/fmt"

// @square(w, e) prints e * e, evaluating e once.
square :: fn(w: code, e: code) -> code {
    return #quote {
        v := $(e)                        // hygienic: not the caller's v
        _ = fmt.print($(w), "% squared is %\n", v, v * v)
    }
}

// Counts its calls through i, so we can see how often it runs.
next :: fn(i: *int) -> int {
    i.* += 1
    return i.*
}

main :: fn(sys: *System) -> int {
    i := 0
    @square(sys.stdout, next(&i))
    @square(sys.stdout, next(&i))
    _ = fmt.print(sys.stdout, "next ran % times\n", i)
    return 0
}
