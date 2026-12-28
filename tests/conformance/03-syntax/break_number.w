// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
main :: fn() {
    while true { break 1 }
}
