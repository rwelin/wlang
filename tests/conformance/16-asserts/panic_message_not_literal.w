// rules: assert.format.literal
// kind: compile-error
// flags: --lib
f :: fn(s: string) {
    panic(s)
}
