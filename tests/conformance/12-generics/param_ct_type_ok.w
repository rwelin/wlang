// rules: generic.param.ct_type generic.param.explicit generic.inst.cache
// kind: run
fmt :: import "std/fmt"
E :: enum { a; b }
P :: struct { n: int; s: string }
show :: fn($p: P, $e: E, $s: string) -> int { return p.n + len(s) + cast(int, e) }
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", show(P.{ n = 1, s = "x" }, .b, "abc"))
    return 0
}
