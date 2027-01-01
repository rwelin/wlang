// pointer-size benchmark: breadth-first search over a random graph whose
// nodes hold slices of references (arrays of pointers)
fmt :: import "std/fmt"
mem :: import "std/mem"
Node :: struct { mark: int; edges: []*Node }

main :: fn(sys: *System) -> int {
    a := sys.alloc
    n := 200000
    deg := 8
    first, e0 := mem.new(a, Node.{})
    if e0 != ok { return 1 }
    nodes, e1 := mem.make_fill(a, n, first)
    if e1 != ok { return 1 }
    for i in 1..n {
        p, err := mem.new(a, Node.{})
        if err != ok { return 1 }
        nodes[i] = p
    }
    x: u64 = 88172645463325252
    for i in 0..n {
        edges, err := mem.make_fill(a, deg, first)
        if err != ok { return 1 }
        for j in 0..deg {
            x = x ^ (x << 13); x = x ^ (x >> 7); x = x ^ (x << 17)
            edges[j] = nodes[cast(int, x % cast(u64, n))]
        }
        nodes[i].edges = edges
    }
    queue, e2 := mem.make_fill(a, n, first)
    if e2 != ok { return 1 }
    total := 0
    for round in 0..20 {
        start := nodes[round * 7]
        start.mark = round + 1
        queue[0] = start
        head := 0
        tail := 1
        while head < tail {
            p := queue[head]
            head += 1
            for q in p.edges {
                if q.mark != round + 1 {
                    q.mark = round + 1
                    queue[tail] = q
                    tail += 1
                }
            }
        }
        total += tail
    }
    for p in nodes {
        mem.free_slice(a, p.edges)
        mem.free(a, p)
    }
    mem.free_slice(a, nodes)
    mem.free_slice(a, queue)
    _ = fmt.print(sys.stdout, "%\n", total)
    return 0
}
