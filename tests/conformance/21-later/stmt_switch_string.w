// rules: conf.impl.later conf.parse.full
// kind: compile-error
// flags: --lib
f :: fn(s: string) {
    switch s {
    case "a":
    else:
    }
}
