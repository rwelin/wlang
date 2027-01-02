// dump-ir of a trap statement whose condition text is kept in the
// module's data (a clause of std/core, reached from a generic): the dump
// reads it there.
A :: error "a"
f :: fn($T: type, k: int) -> Error {
    if k == 7 {
        return A
    } else if field_info(T, 0).offset == 0 {
        return A
    }
    return ok
}
main :: fn(sys: *System) -> int {
    if f(int, 1) != ok { return 1 }
    return 0
}
