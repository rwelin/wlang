fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    out := sys.stdout
    for i in 0..2 {
        defer _ = fmt.print(out, "  leave iteration %\n", i)
        defer _ = fmt.print(out, "  (deferred second, runs first)\n")
        _ = fmt.print(out, "iteration %\n", i)
        if i == 1 {
            _ = fmt.print(out, "  returning early\n")
            return 0
        }
    }
    return 0
}
