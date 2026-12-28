// rules: expr.select.type_names type.type.ct_only conf.impl.accept
// kind: check
// flags: --lib
T :: int
S :: struct { x: T }
f :: fn() -> int {
    s := S.{ x = 3 }
    if type_of(s.x) == int { return size_of(type_of(s)) }
    return 0
}
