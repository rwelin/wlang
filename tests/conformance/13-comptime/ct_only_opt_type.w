// rules: ct.only.opt ct.only.body
// kind: run
// ?type in compile-time-only code, from type_info(T).pointer.
fmt :: import "std/fmt"
target :: fn(t: type) -> ?type { return type_info(t).pointer }
depth :: fn(t: type) -> int {
    n := 0
    u := t
    while p := type_info(u).pointer {
        n += 1
        u = p
    }
    return n
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", #run depth(***int), type_name(#run unwrap(target(*bool))), #run target(int) == none)
    return 0
}
