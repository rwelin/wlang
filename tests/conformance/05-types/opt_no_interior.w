// rules: type.opt.no_interior mem.variant.no_ref expr.addr.forbidden
// kind: compile-error
// flags: --lib
f :: fn() {
    o : ?int = 3
    if v := o {
        p := &v
        _ = p
    }
}
