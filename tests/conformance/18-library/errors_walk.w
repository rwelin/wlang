// rules: std.errors.walk std.errors.query
// kind: run
// is, find, depth and show_level walk a detail by its type: struct
// fields, a union's active variant, optionals, arrays, and the detail of
// each cause whose error is not ok, level by level.
errors :: import "std/errors"
fmt    :: import "std/fmt"

A :: error "a"
B :: error "b"
C :: error "c"
X :: error "x"

Leaf :: struct { pub n: int }
Mid :: union { none_; leaf: errors.Cause(Leaf); other: int }
Top :: struct {
    pub tag:  string
    pub mid:  [1]Mid
    pub opt:  ?Leaf
}
Outer :: struct { pub top: errors.Cause(Top) }

main :: fn(sys: *System) -> int {
    d := Outer.{ top = .{ err = B, d = .{ tag = "t", mid = .{ .leaf(.{ err = C, d = .{ n = 5 } }) } } } }
    o := fmt.out(sys.stdout)
    fmt.put(&o, "% % % %\n", errors.is(A, d, A), errors.is(A, d, B), errors.is(A, d, C), errors.is(A, d, X))
    fmt.put(&o, "depth %\n", errors.depth(d))
    if l := errors.find(d, Leaf) { fmt.put(&o, "leaf %\n", l.n) }
    if t := errors.find(d, Top) { fmt.put(&o, "top %\n", t.tag) }
    if errors.find(d, string) != none { fmt.put(&o, "a string\n") }
    ow := fmt.out_writer(&o)
    for i in 0..errors.depth(d) {
        code, _ := errors.show_level(&ow, A, d, i)
        fmt.put(&o, " (%)\n", code)
    }
    // a cause whose error is ok is skipped, with what is in it
    e := Outer.{ top = .{ d = .{ opt = .{ n = 1 } } } }
    fmt.put(&o, "% % %\n", errors.depth(e), errors.find(e, Leaf) == none, errors.is(A, e, B))
    // the other variant, and an optional
    f := Outer.{ top = .{ err = B, d = .{ mid = .{ .other(3) }, opt = .{ n = 8 } } } }
    fmt.put(&o, "% %\n", errors.depth(f), errors.is(A, f, C))
    if l := errors.find(f, Leaf) { fmt.put(&o, "leaf %\n", l.n) }
    if fmt.out_error(&o) != ok { return 1 }
    return 0
}
