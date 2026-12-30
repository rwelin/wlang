sub :: import "sub"
main :: fn(sys: *System) -> int { return sub.two() - 2 }
test "root" { assert(sub.two() == 2) }
