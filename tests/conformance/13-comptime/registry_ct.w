// rules: ct.registry.ct
// kind: run
// static_id and static_key may be evaluated at compile time: the key, and
// == within the evaluation, behave as at run time.
fmt :: import "std/fmt"
R :: struct {}
names :: fn() -> string {
    a := static_id(R, "a")
    if a != static_id(R, "a") || a == static_id(R, "b") { return "wrong" }
    return static_key(a)
}
K :: names()
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", K, #run static_key(static_id(R, "c")))
    return 0
}
