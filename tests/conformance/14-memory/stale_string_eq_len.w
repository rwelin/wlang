// rules: mem.check.string_eq
// kind: run
// comparing strings of different lengths, or with "", reads no bytes: a
// stale string is not generation-checked then, and the result is false
fmt :: import "std/fmt"
str :: import "std/str"
main :: fn(sys: *System) -> int {
    s, err := str.clone(sys.alloc, "temporary")
    assert(err == ok)
    str.free(sys.alloc, s)
    _ = fmt.print(sys.stdout, "% % % %\n", s == "tempo", s != "tempo", s == "", "" == s)
    return 0
}
