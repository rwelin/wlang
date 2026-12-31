fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    if len(sys.args) < 2 {
        _ = fmt.print(sys.stderr, "usage: greet NAME...\n")
        return 2
    }
    for name in sys.args[1..] {
        _ = fmt.print(sys.stdout, "hello, %!\n", name)
    }
    return 0
}
