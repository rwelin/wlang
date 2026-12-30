// rules: syn.tag.target
// kind: compile-error
// flags: --lib
// in a quote, a tag applies to a constant declaration, not to a
// variable
q :: fn() {
    _ = #quote {
        #tag 1
        x : int = 1
    }
}
