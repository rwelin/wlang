// rules: mem.check.deref trap.loc.rules
// kind: trap
mem :: import "std/mem"
P :: struct { a: int }
main :: fn(sys: *System) -> int {
    p, e := mem.new(sys.alloc, P.{ a = 1 })
    _ = e
    mem.free(sys.alloc, p)
    return p.a
}
