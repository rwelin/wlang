Oops :: error "oops"
get :: fn(fail: bool) -> (int, Error) {
    e := ok
    if fail { e = Oops }
    return _, e
}
main :: fn(sys: *System) -> int {
    _, e := get(true)
    assert(e == Oops)
    v, _ := get(false)
    return v
}
