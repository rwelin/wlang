// rules: type.type.no_runtime
// kind: compile-error
// flags: --lib
// a variable whose type is written as type: E0485 at the type expression
f :: fn() {
    t : type = int
}
g :: fn() {
    u : type
}
