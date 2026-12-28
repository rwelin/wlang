// rules: mem.static.free mem.free.checks trap.msg.table
// kind: trap
str :: import "std/str"
main :: fn(sys: *System) -> int {
    str.free(sys.alloc, "literal")
    return 0
}
