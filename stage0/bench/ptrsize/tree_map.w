// pointer-size benchmark: an unbalanced binary search tree as a map
// (random keys: insert, lookup, then a traversal), pointer-chasing
fmt :: import "std/fmt"
mem :: import "std/mem"
Node :: struct { key: u64; value: int; left: ?*Node; right: ?*Node }

insert :: fn(a: *Allocator, root: *?*Node, key: u64, value: int) {
    link := root
    while n := link.* {
        if key == n.key { n.value = value; return }
        if key < n.key { link = &n.left } else { link = &n.right }
    }
    p, err := mem.new(a, Node.{ key = key, value = value })
    if err != ok { panic("out of memory") }
    link.* = p
}

lookup :: fn(root: ?*Node, key: u64) -> int {
    cur := root
    while n := cur {
        if key == n.key { return n.value }
        if key < n.key { cur = n.left } else { cur = n.right }
    }
    return -1
}

sum :: fn(t: ?*Node) -> int {
    if n := t { return n.value + sum(n.left) + sum(n.right) }
    return 0
}

release :: fn(a: *Allocator, t: ?*Node) {
    if n := t {
        release(a, n.left)
        release(a, n.right)
        mem.free(a, n)
    }
}

main :: fn(sys: *System) -> int {
    a := sys.alloc
    root: ?*Node = none
    x: u64 = 88172645463325252
    n := 300000
    for i in 0..n {
        x = x ^ (x << 13); x = x ^ (x >> 7); x = x ^ (x << 17)
        insert(a, &root, x % 1000000, i)
    }
    found := 0
    for i in 0..2 * n {
        x = x ^ (x << 13); x = x ^ (x >> 7); x = x ^ (x << 17)
        if lookup(root, x % 1000000) >= 0 { found += 1 }
    }
    s := 0
    for r in 0..10 { s += sum(root) }
    release(a, root)
    _ = fmt.print(sys.stdout, "% %\n", found, s)
    return 0
}
