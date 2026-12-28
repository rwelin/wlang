// rules: type.name.canonical
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    x : struct { a: int }
    e : enum { k }
    d : distinct int
    _ = fmt.print(sys.stdout, "%\n%\n%\n", type_name(type_of(x)), type_name(type_of(e)), type_name(type_of(d)))
    return 0
}
