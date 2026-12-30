// rules: ct.typeinfo.def
// kind: run
// Function types: parameters (a variadic one as its slice type), results
// (the Error result included), the detail type, unsafe and variadic.
fmt :: import "std/fmt"
Det :: struct { line: int }
F :: fn(x: int, ys: ..string) -> (int, Error)
G :: fn() -> (bool, Error(Det))
H :: unsafe fn(p: rawptr)
main :: fn(sys: *System) -> int {
    f :: unwrap(type_info(F).function)
    g :: unwrap(type_info(G).function)
    h :: unwrap(type_info(H).function)
    _ = fmt.print(sys.stdout, "% % % % %\n", f.params, f.results, type_name(f.detail), f.is_unsafe, f.variadic)
    _ = fmt.print(sys.stdout, "% % %\n", type_name(param_info(F, 0)), type_name(param_info(F, 1)), type_name(result_info(F, 1)))
    _ = fmt.print(sys.stdout, "% % % %\n", g.params, g.results, type_name(g.detail), type_name(result_info(G, 0)))
    _ = fmt.print(sys.stdout, "% % % % %\n", h.params, h.results, type_name(h.detail), h.is_unsafe, h.variadic)
    return 0
}
