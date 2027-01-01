// pointer-size benchmark: binary-trees (allocation, pointer-chasing, free)
fmt :: import "std/fmt"
mem :: import "std/mem"
Node :: struct { left: ?*Node; right: ?*Node }

make :: fn(a: *Allocator, d: int) -> *Node {
    n, err := mem.new(a, Node.{})
    if err != ok { panic("out of memory") }
    if d > 0 {
        n.left = make(a, d - 1)
        n.right = make(a, d - 1)
    }
    return n
}

check :: fn(n: *Node) -> int {
    c := 1
    if l := n.left { c += check(l) }
    if r := n.right { c += check(r) }
    return c
}

release :: fn(a: *Allocator, n: *Node) {
    if l := n.left { release(a, l) }
    if r := n.right { release(a, r) }
    mem.free(a, n)
}

main :: fn(sys: *System) -> int {
    a := sys.alloc
    max_depth := 16
    long_lived := make(a, max_depth)
    total := 0
    d := 4
    while d <= max_depth {
        iters := 1 << (max_depth - d + 4)
        for i in 0..iters {
            t := make(a, d)
            total += check(t)
            release(a, t)
        }
        d += 2
    }
    total += check(long_lived)
    release(a, long_lived)
    _ = fmt.print(sys.stdout, "%\n", total)
    return 0
}
