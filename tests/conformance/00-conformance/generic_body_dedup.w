// rules: diag.format.order generic.body.per_inst
// kind: compile-error
// flags: --lib
id :: fn(x: $T) -> T { return x + x }
f :: fn() {
    _ = id(true)
    _ = id(false)
    _ = id("s")
}
