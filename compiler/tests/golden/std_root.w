fmt :: import "std/fmt"

// std found from the directory of w1 (compiler/tests/golden/std_root.out)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "found std: %\n", true)
    return 0
}
