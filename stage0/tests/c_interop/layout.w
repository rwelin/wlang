// C interop on the c target (spec ffi.ctype.def, ctarget.layout,
// ctarget.foreign): run by tests/c_interop/run.sh, which compiles the
// generated C together with harness.c.  harness.c declares the same
// structs, checks sizeof/offsetof against the W layout (size_of/align_of
// passed in), reads values W stored through rawptr, and passes structs by
// value both ways.
c :: import "std/c"
raw :: import "std/raw"
mem :: import "std/mem"
fmt :: import "std/fmt"

Color :: enum u8 { red; green; blue }
Inner :: struct { tag: u8; v: f32 }
Rec :: struct {
    a: u8
    b: i64
    c: u16
    d: [3]i16
    e: Inner
    f: bool
    g: f64
    h: Color
    i: rawptr
    j: c.int
}
Pair :: struct { x: c.int; y: c.double }

h_check :: #foreign "harness:h_check_layout" unsafe fn(p: rawptr, size: c.size_t, align: c.size_t) -> c.int
h_sum :: #foreign "h_sum_pair" unsafe fn(p: Pair) -> c.double
h_make :: #foreign "h_make_pair" unsafe fn(x: c.int, y: c.double) -> Pair
h_rec :: #foreign "h_rec_by_value" unsafe fn(r: Rec) -> c.long

main :: fn(sys: *System) -> int {
    p, err := mem.new(sys.alloc, Rec.{})
    if err != ok { return 1 }
    p.a = 200
    p.b = -5000000000
    p.c = 65000
    p.d = .{ -1, 2, -3 }
    p.e = Inner.{ tag = 9, v = 0.5 }
    p.f = true
    p.g = 2.75
    p.h = .blue
    p.j = -77
    r : c.int = 0
    s : f64 = 0.0
    q := Pair.{}
    v : i64 = 0
    unsafe {
        p.i = raw.block_of(p).addr
        r = h_check(raw.block_of(p).addr, cast(u64, size_of(Rec)), cast(u64, align_of(Rec)))
        s = h_sum(Pair.{ x = 3, y = 0.25 })
        q = h_make(-8, 1.5)
        v = h_rec(p.*)
    }
    _ = fmt.print(sys.stdout, "check % sum % make % % rec %\n", r, s, q.x, q.y, v)
    mem.free(sys.alloc, p)
    return 0
}
