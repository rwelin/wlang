main :: fn(sys: *System) -> int {
    b: u8 = 200
    for i in 0..3 { b += 50 }
    return cast(int, b)
}
