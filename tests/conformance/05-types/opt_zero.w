// rules: type.opt.zero type.zero.bits type.opt.ops
// kind: run
fmt :: import "std/fmt"
S :: struct { p: ?*int; s: ?string; n: ?int; xs: ?[]u8 }
main :: fn(sys: *System) -> int {
    a : ?*int
    b : ?string
    c : ?[]int
    s := S.{}
    _ = fmt.print(sys.stdout, "% % % % % % %\n", a == none, b == none, c == none, s.p == none, s.s == none, s.n == none, s.xs == none)
    e : ?string = ""
    _ = fmt.print(sys.stdout, "% %\n", e == none, e != none)
    return 0
}
