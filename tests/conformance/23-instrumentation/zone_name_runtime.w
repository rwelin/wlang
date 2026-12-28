// rules: instr.zone.name
// kind: compile-error
// flags: --lib
f :: fn(s: string) {
    #zone s {}
}
