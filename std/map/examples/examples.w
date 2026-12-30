// The examples of std/map, shown in its reference (std/STYLE.md §11).
map :: import "std/map"

test "example: map" (sys: *System) {
    ages := map.init(string, int, map.hash_string, sys.alloc)
    defer map.release(&ages)
    err := map.put(&ages, "ada", 36)
    if err == ok { err = map.put(&ages, "alan", 41) }
    assert(err == ok)
    if age := map.get(&ages, "ada") {
        assert(age == 36)
    }
    assert(map.count(&ages) == 2 && !map.has(&ages, "grace"))
}
