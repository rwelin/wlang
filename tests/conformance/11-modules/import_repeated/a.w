fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "a\n")
    b(sys)
    return 0
}
