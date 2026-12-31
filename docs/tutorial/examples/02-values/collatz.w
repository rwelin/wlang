fmt :: import "std/fmt"

// The number of steps the Collatz sequence takes from n down to 1.
steps :: fn(n: int) -> int {
    count := 0
    x := n
    while x != 1 {
        if x % 2 == 0 {
            x = x / 2
        } else {
            x = 3 * x + 1
        }
        count += 1
    }
    return count
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    longest, at := 0, 0
    for n in 1..30 {
        s := steps(n)
        if s > longest {
            longest, at = s, n
        }
    }
    _ = fmt.print(out, "below 30, % takes the most steps: %\n", at, longest)

    // switch has no fallthrough; a case may list several values
    _ = fmt.print(out, "steps mod 4:")
    for n in 1..8 {
        switch steps(n) % 4 {
        case 0:    _ = fmt.print(out, " zero")
        case 1, 3: _ = fmt.print(out, " odd")
        else:      _ = fmt.print(out, " two")
        }
    }
    _ = fmt.print(out, "\n")

    // labels let break and continue leave an outer loop
    search: for a in 1..20 {
        for b in a..20 {
            if a * a + b * b == 13 * 13 {
                _ = fmt.print(out, "%² + %² = 13²\n", a, b)
                break search
            }
        }
    }
    return 0
}
