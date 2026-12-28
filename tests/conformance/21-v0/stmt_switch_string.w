// rules: conf.impl.later v0.parse.full
// kind: compile-error
// flags: --lib
f :: fn(s: string) {
    switch s {
    case "a":
    else:
    }
}
