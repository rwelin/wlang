str :: import "std/str"

main :: fn(sys: *System) -> int {
    n, err := str.parse_int("42", 10)
    return n
}
