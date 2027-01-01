fmt :: import "std/fmt"

// Fixed: the writer is an argument, and the value is a separate
// argument of print.
report :: fn(out: code, e: code) -> code {
    return #quote(fmt.print($(out), "result: %\n", $(e)))
}

main :: fn(sys: *System) -> int {
    _ = @report(sys.stdout, 6 * 7)
    return 0
}
