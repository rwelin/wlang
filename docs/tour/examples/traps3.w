main :: fn(sys: *System) -> int {
    n := 1000 * len(sys.args)
    return cast(int, cast(u8, n))
}
