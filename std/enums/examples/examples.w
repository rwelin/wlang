// The examples of std/enums, shown in its reference (std/STYLE.md §11).
enums :: import "std/enums"

Color :: enum { red; green; blue }
@enums.to_string(Color, color_name)

test "example: enums.to_string" {
    assert(color_name(.green) == "green")
}

Suit :: enum { clubs; diamonds; hearts; spades }
@enums.from_string(Suit, suit_of)

test "example: enums.from_string" {
    s := suit_of("hearts")
    assert(s != none && unwrap(s) == .hearts)
    assert(suit_of("joker") == none)
}
