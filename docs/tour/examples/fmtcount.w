fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    name := "W"
    _ = fmt.print(sys.stdout, "hello %, you are % years old\n", name)
    return 0
}
