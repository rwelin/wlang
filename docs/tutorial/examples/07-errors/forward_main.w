str :: import "std/str"

main :: fn(sys: *System) -> int {
    n := str.parse_int("42", 10) else return
    return n
}
