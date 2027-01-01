fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    n := len(sys.args) - 1              // args[0] is the program path
    if n == 0 {
        _ = fmt.print(sys.stderr, "no arguments\n")
        return 1
    }
    _ = fmt.print(sys.stdout, "% arguments\n", n)
    return 0
}
