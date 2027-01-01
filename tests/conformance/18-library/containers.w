// rules: std.list.contracts std.pool.valid std.pool.get std.pool.handle std.map.keys std.map.hashes std.src.kept
// kind: trap
// std/list, std/map and std/pool from a program; leak counting with
// mem.tracking; a stale handle is a requires violation at the get call.
fmt :: import "std/fmt"
mem :: import "std/mem"
list :: import "std/list"
map :: import "std/map"
pool :: import "std/pool"

Tree :: struct { value: int; left: pool.Handle(Tree); right: pool.Handle(Tree) }

insert :: fn(p: *pool.Pool(Tree), root: pool.Handle(Tree), v: int) -> pool.Handle(Tree) {
    if !pool.valid(p, root) {
        h, err := pool.add(p, Tree.{ value = v })
        assert(err == ok)
        return h
    }
    n := pool.get(p, root).*
    if v < n.value {
        l := insert(p, n.left, v)
        pool.get(p, root).left = l
    } else {
        r := insert(p, n.right, v)
        pool.get(p, root).right = r
    }
    return root
}

walk :: fn(sys: *System, p: *pool.Pool(Tree), h: pool.Handle(Tree)) {
    if !pool.valid(p, h) { return }
    n := pool.get(p, h).*
    walk(sys, p, n.left)
    _ = fmt.print(sys.stdout, "% ", n.value)
    walk(sys, p, n.right)
}

main :: fn(sys: *System) -> int {
    tr := mem.tracking(sys.alloc)
    a := mem.tracking_allocator(&tr)

    words: list.List(string) = list.init(&a)
    for w in [_]string.{ "pear", "fig", "apple", "fig", "kiwi", "pear", "fig" } {
        _ = list.push(&words, w)
    }
    counts: map.Map(string, int, map.STRING) = map.init(&a)
    for w in list.items(&words) {
        c := 0
        if n := map.get(&counts, w) { c = n }
        _ = map.put(&counts, w, c + 1)
    }
    _ = fmt.print(sys.stdout, "% words, % distinct, fig % pear % plum %\n", list.count(&words),
                  map.count(&counts), unwrap(map.get(&counts, "fig")), unwrap(map.get(&counts, "pear")),
                  map.has(&counts, "plum"))

    p: pool.Pool(Tree) = pool.init(&a)
    root: pool.Handle(Tree)
    for v in [_]int.{ 50, 30, 70, 20, 40, 60, 80, 35 } { root = insert(&p, root, v) }
    walk(sys, &p, root)
    _ = fmt.print(sys.stdout, "\nnodes % live blocks % bytes %\n", pool.count(&p), mem.live_blocks(&tr),
                  mem.live_bytes(&tr))

    list.release(&words)
    map.release(&counts)
    _ = fmt.print(sys.stdout, "after release: % blocks (the pool is still alive)\n", mem.live_blocks(&tr))

    old := root
    pool.remove(&p, root)
    h, _ := pool.add(&p, Tree.{ value = 1 })     // reuses the slot, new generation
    _ = fmt.print(sys.stdout, "same slot % valid % %\n", pool.bits(h) & 0xFFFF_FFFF == pool.bits(old) & 0xFFFF_FFFF, pool.valid(&p, h), pool.valid(&p, old))
    v := pool.get(&p, old).value                  // stale handle: requires violation
    return v
}
