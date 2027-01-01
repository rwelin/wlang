// rules: std.contracts.pure fn.contract.pure assert.pure
// kind: run
// the pure library functions may be called from asserts and contracts
fmt :: import "std/fmt"
str :: import "std/str"
map :: import "std/map"
lookup :: fn(m: *map.Map(string, int, map.STRING), k: string) -> int
    requires map.has(m, k) && map.count(m) > 0
{
    return unwrap(map.get(m, k))
}
main :: fn(sys: *System) -> int {
    s := "hello, world"
    assert(str.compare(s, "hello") > 0 && unwrap(str.find(s, "world")) == 7 && str.starts_with(s, "hell"))
    r, n := str.decode("é", 0)
    assert(r == 'é' && n == 2)
    m: map.Map(string, int, map.STRING) = map.init(sys.alloc)
    err := map.put(&m, "k", 5)
    assert(err == ok && map.hash_int(0, 3) == map.hash_int(0, 3))
    _ = fmt.print(sys.stdout, "%\n", lookup(&m, "k"))
    map.release(&m)
    return 0
}
