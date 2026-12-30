// rules: syn.case.end
// kind: compile-error
// flags: --lib
// in a quote list, the statements of a case clause end only at case, else
// or '}': a declaration cannot follow them
q :: fn() {
    _ = #quote {
        case .a: f()
        pub X :: 1
    }
}
