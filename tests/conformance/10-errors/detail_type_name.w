// rules: type.name.canonical err.detail.identity
// kind: run
// canonical names of function types with a detail
fmt :: import "std/fmt"
D :: struct { pub at: int }
a :: fn(x: int) -> (int, Error(D)) { return x, ok }
b :: fn() -> Error(D) { return ok }
c :: fn() -> Error(NoDetail) { return ok }
d :: fn(s: string) -> (string, Error) { return s, ok }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", type_name(type_of(a)))
    _ = fmt.print(sys.stdout, "%\n", type_name(type_of(b)))
    _ = fmt.print(sys.stdout, "%\n", type_name(type_of(c)))
    _ = fmt.print(sys.stdout, "%\n", type_name(type_of(d)))
    _ = fmt.print(sys.stdout, "%\n", type_name(fn(f: fn() -> Error(D)) -> Error(?D)))
    return 0
}
