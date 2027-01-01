// rules: mem.check.elem trap.msg.table
// kind: trap
// A generation check that passed in an earlier iteration must be repeated
// after a call that frees, even through a chain of calls (no check may be
// removed across it).
mem :: import "std/mem"
release :: fn(a: *Allocator, s: []int) { mem.free_slice(a, s) }
maybe_release :: fn(a: *Allocator, s: []int, i: int) {
    if i == 2 { release(a, s) }
}
main :: fn(sys: *System) -> int {
    s: []int
    s, err := mem.make(sys.alloc, 4)
    if err != ok { return 1 }
    t := 0
    for i in 0..4 {
        t += s[i]
        maybe_release(sys.alloc, s, i)
    }
    return t
}
