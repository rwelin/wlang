// benchmark: std/map with int keys (generic code, hashing, probing)
fmt :: import "std/fmt"
map :: import "std/map"
main :: fn(sys: *System) -> int {
    m: map.Map(int, int, map.INT) = map.init(sys.alloc)
    n := 200000
    for i in 0..n {
        if map.put(&m, i * 7, i) != ok { return 1 }
    }
    hits := 0
    for k in 0..3 * n {
        v := map.get(&m, k * 3)
        if v != none { hits += 1 }
    }
    for i in 0..n / 2 { _ = map.remove(&m, i * 14) }
    _ = fmt.print(sys.stdout, "% % %\n", map.count(&m), hits, n)
    map.release(&m)
    return 0
}
