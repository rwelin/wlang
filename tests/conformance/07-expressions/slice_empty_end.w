// rules: expr.slice.result type.slice.zero
// kind: run
fmt :: import "std/fmt"
// Slicing an empty string or slice at a run-time index equal to its
// length gives an empty result (the empty slice has no memory to offset).
main :: fn(sys: *System) -> int {
    i := len(sys.args) - 1
    s := ""
    t := s[i..]
    b: []u8
    c := b[i..]
    d := b[i..i]
    _ = fmt.print(sys.stdout, "% % %\n", len(t), len(c), len(d))
    return 0
}
