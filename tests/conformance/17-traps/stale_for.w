// rules: stmt.for.checks trap.loc.rules
// kind: trap
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    p, e := mem.new(sys.alloc, [2]int.{ 1, 2 })
    _ = e
    mem.free(sys.alloc, p)
    for x in p.* {
        _ = x
    }
    return 0
}
