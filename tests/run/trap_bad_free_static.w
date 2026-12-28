str :: import "std/str"
main :: fn(sys: *System) -> int {
    str.free(sys.alloc, "literal")
    return 0
}
