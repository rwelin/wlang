fmt :: import "std/fmt"

counter :: fn() -> *int {
    n := 0
    return &n          // allowed: the reference is checked
}

main :: fn(sys: *System) -> int {
    p := counter()
    _ = fmt.print(sys.stdout, "taking the address of a local is fine\n")
    p.* += 1           // but counter's frame is gone
    return 0
}
