// rules: fn.requires.ct_params generic.req.inst
// kind: compile-error
// flags: --lib
Grid :: fn($W: int) -> type
    requires W > 0
{
    return struct { c: [W]u8 }
}
f :: fn() { g: Grid(0) }
