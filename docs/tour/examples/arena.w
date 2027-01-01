mem :: import "std/mem"
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    ar := mem.arena(sys.alloc, 4096)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)

    xs: []int
    xs, err := mem.make(&a, 100)        // no individual frees needed
    if err != ok { return 1 }
    xs[0] = 5
    _ = fmt.print(sys.stdout, "xs[0] = %\n", xs[0])

    mem.arena_reset(&ar)                    // one generation bump per chunk
    _ = fmt.print(sys.stdout, "xs[0] = %\n", xs[0])
    return 0
}
