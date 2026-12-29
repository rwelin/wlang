fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "a\n")
    return 0
}
