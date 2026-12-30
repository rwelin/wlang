// rules: syn.quote.nest
// kind: compile-error
// flags: --lib
// a quote in a quote's statement list
q :: fn() {
    _ = #quote {
        x := #quote(1)
    }
}
