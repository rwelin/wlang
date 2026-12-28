// rules: mem.check.elem mem.check.string_eq
// kind: trap
str :: import "std/str"
main :: fn(sys: *System) -> int {
    s, err := str.clone(sys.alloc, "temporary")
    assert(err == ok)
    t := s[3..]
    str.free(sys.alloc, s)
    if t == "porary" { return 1 }
    return 0
}
