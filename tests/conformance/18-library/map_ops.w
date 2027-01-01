// rules: std.map.keys std.map.order std.map.hashes
// kind: run
// a key type without ==, through its ops bundle; seeds; iteration in the
// order of keys; the specified string hash
fmt :: import "std/fmt"
map :: import "std/map"
mem :: import "std/mem"

Name :: struct { s: string }

// case-insensitive names: equal keys must hash alike
lower :: fn(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32 }
    return c
}
hash_name :: fn(seed: u64, n: Name) -> u64 {
    h := seed
    for i in 0..len(n.s) { h = map.hash_u64(h, cast(u64, lower(n.s[i]))) }
    return h
}
eq_name :: fn(a: Name, b: Name) -> bool {
    if len(a.s) != len(b.s) { return false }
    for i in 0..len(a.s) {
        if lower(a.s[i]) != lower(b.s[i]) { return false }
    }
    return true
}
NAME :: map.KeyOps(Name).{ hash = hash_name, eq = eq_name }

main :: fn(sys: *System) -> int {
    for seed in 0..2 {
        m: map.Map(Name, int, NAME) = map.init_seeded(sys.alloc, cast(u64, seed) * 0x9E3779B97F4A7C15)
        _ = map.put(&m, Name.{ s = "Ada" }, 1)
        _ = map.put(&m, Name.{ s = "ADA" }, 2)
        _ = map.put(&m, Name.{ s = "alan" }, 3)
        _ = fmt.print(sys.stdout, "count % ada % ALAN %\n", map.count(&m), unwrap(map.get(&m, Name.{ s = "ada" })),
                      map.has(&m, Name.{ s = "ALAN" }))
        ks, err := map.keys(&m, sys.alloc)
        it := map.iter(&m)
        i := 0
        same := err == ok
        sum := 0
        while e := map.next(&it) {
            same = same && i < len(ks) && eq_name(ks[i], e.key)
            sum += e.value
            i += 1
        }
        _ = fmt.print(sys.stdout, "iterated % (keys order %) sum %\n", i, same && i == len(ks), sum)
        mem.free_slice(sys.alloc, ks)
        map.release(&m)
    }
    _ = fmt.print(sys.stdout, "% % %\n", fmt.hex(map.hash_string(0, "")), fmt.hex(map.hash_string(0, "a")),
                  fmt.hex(map.hash_string(1, "")))
    return 0
}
