// rules: decl.init.alloc fn.requires.ct_params generic.req.inst std.core.api
// kind: compile-error
// flags: --lib
mem :: import "std/mem"
P :: struct { p: *int }
f :: fn(a: *Allocator) {
    xs, err := mem.make(P, a, 3)
    _ = xs
    _ = err
}
