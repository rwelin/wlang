Color :: enum { red; green; blue }
Big :: enum u8 { a = 3; b = 200 }
@to_string(Color, color_name)
@from_string(Color, color_of)
@to_string(Big, big_name)

test "to_string" {
    assert(color_name(.red) == "red")
    assert(color_name(.blue) == "blue")
    assert(big_name(.b) == "b")
}

test "from_string" {
    c := color_of("green")
    assert(c != none && unwrap(c) == .green)
    assert(color_of("purple") == none)
    assert(color_of("") == none)
}
