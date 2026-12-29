check :: import "check"

main :: fn(sys: *System) -> int {
    return check.block(1)
}
