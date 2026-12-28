main :: fn(sys: *System) -> int {
    z := 0.0
    nan := z / z
    return cast(int, nan)
}
