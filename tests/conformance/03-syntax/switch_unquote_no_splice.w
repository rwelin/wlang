// rules: syn.unquote.list
// kind: compile-error
// flags: --lib
// before the cases of a switch, an unquote must be a list splice (E0201
// at the token after the '$(')
q :: fn() {
    _ = #quote {
        switch v { $(c) }
    }
}
