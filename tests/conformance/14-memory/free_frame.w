// rules: mem.box.retire core.alloc.runtime mem.free.checks conf.impl.std
// kind: trap
// freeing a reference to a local traps (bad free)
mem :: import "std/mem"
main :: fn(sys: *System) -> int {
    x := 1
    mem.free(sys.alloc, &x)
    return 0
}
