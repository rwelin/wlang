fmt :: import "std/fmt"

dangling :: fn() -> *int {
    x := 7
    return &x            // allowed: x is boxed, the reference is checked
}

main :: fn(sys: *System) -> int {
    p := dangling()
    _ = fmt.print(sys.stdout, "%\n", p.*)
    return 0
}
