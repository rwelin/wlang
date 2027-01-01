fmt :: import "std/fmt"
mem :: import "std/mem"

main :: fn(sys: *System) -> int {
    xs: []int
    xs, err := mem.make(sys.alloc, 4)
    if err != ok { return 1 }
    tail := xs[2..]                     // a view of the same allocation
    tail[0] = 7
    _ = fmt.print(sys.stdout, "xs[2] = %\n", xs[2])
    mem.free_slice(sys.alloc, xs)
    _ = fmt.print(sys.stdout, "tail[0] = %\n", tail[0])
    return 0
}
