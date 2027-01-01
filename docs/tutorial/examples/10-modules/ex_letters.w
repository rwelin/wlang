fmt  :: import "std/fmt"
map  :: import "std/map"
mem  :: import "std/mem"
sort :: import "std/sort"

main :: fn(sys: *System) -> int {
    text := "mississippi"
    counts: map.Map(int, int, map.INT) = map.init(sys.alloc)    // code point -> count
    defer map.release(&counts)
    for c in text {
        k := cast(int, c)
        n := 0
        if old := map.get(&counts, k) { n = old }
        if map.put(&counts, k, n + 1) != ok { return 1 }
    }
    keys := map.keys(&counts, sys.alloc) else { return 1 }
    defer mem.free_slice(sys.alloc, keys)
    sort.sort(keys, sort.less_int)
    for k in keys {
        _ = fmt.print(sys.stdout, "% %\n", cast(rune, k), unwrap(map.get(&counts, k)))
    }
    return 0
}
