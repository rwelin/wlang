// rules: mem.free.checks core.alloc.runtime trap.msg.table
// kind: trap
str :: import "std/str"
main :: fn(sys: *System) -> int {
    s, err := str.clone(sys.alloc, "interior")
    assert(err == ok)
    str.free(sys.alloc, s[2..])
    return 0
}
