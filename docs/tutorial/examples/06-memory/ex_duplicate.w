fmt :: import "std/fmt"
mem :: import "std/mem"

// A copy of xs in memory from a; free it with mem.free_slice.
duplicate :: fn(a: *Allocator, xs: []int) -> ([]int, Error) {
    ys: []int
    ys, err := mem.make(a, len(xs))
    if err != ok { return _, err }
    mem.copy(ys, xs)
    return ys, ok
}

main :: fn(sys: *System) -> int {
    xs := [_]int.{ 1, 2, 3 }

    heap_copy, err := duplicate(sys.alloc, xs[..])
    if err != ok { return 1 }
    defer mem.free_slice(sys.alloc, heap_copy)

    ar := mem.arena(sys.alloc, 1024)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)
    arena_copy, err := duplicate(&a, xs[..])        // no free: the arena frees it
    if err != ok { return 1 }

    heap_copy[0] = 10
    arena_copy[0] = 20
    _ = fmt.print(sys.stdout, "% % %\n", xs[0], heap_copy[0], arena_copy[0])
    return 0
}
