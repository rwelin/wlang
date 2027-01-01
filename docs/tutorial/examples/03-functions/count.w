fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% + % = %\n", 2, 3)
    return 0
}
