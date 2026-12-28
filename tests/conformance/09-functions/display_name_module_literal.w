// rules: fn.name.display
// kind: trap
H :: struct { f: fn(k: int) -> int }
K :: H.{ f = fn(k: int) -> int { return 10 / k } }
main :: fn(sys: *System) -> int {
    return K.f(0)
}
