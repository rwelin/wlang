fmt  :: import "std/fmt"
list :: import "std/list"
mem  :: import "std/mem"

Point :: struct { x: int; y: int }

main :: fn(sys: *System) -> int {
    out := sys.stdout

    // One value on the heap. mem.new takes the initial value.
    p, err := mem.new(sys.alloc, Point.{ x = 1, y = 2 })
    if err != ok {
        return 1
    }
    defer mem.free(sys.alloc, p)

    // A slice of 8 zeroed ints.
    xs: []int                                 // mem.make's T comes from here
    xs, err = mem.make(sys.alloc, 8)          // assigns err again
    if err != ok {
        return 1
    }
    defer mem.free_slice(sys.alloc, xs)
    for &x, i in xs {
        x.* = i * i
    }

    // A growable array; it keeps its allocator, and release frees it.
    squares: list.List(int) = list.init(sys.alloc)
    defer list.release(&squares)
    for x in xs {
        if x % 2 == 0 {
            if list.push(&squares, x) != ok {
                return 1
            }
        }
    }
    _ = fmt.print(out, "p = (%, %), xs[7] = %\n", p.x, p.y, xs[7])
    _ = fmt.print(out, "% even squares, the last is %\n",
                  list.count(&squares), list.get(&squares, list.count(&squares) - 1))
    return 0
}
