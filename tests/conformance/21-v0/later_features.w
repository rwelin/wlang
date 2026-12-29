// rules: conf.impl.later v0.parse.full v0.later.syntactic
// kind: compile-error
// Every syntactic [later] construct is reported, two in one function and
// nested ones included, and nothing else: not the missing main (no --lib),
// not the undefined names inside them.
f :: fn(xs: []int, p: int) {
    parallel(p) for x in xs {}
}
g :: fn() {
    #unchecked { }
    #unchecked { undefined_name = 1 }
}
m :: #export "m" fn() {}
q :: fn() {
    #insert "x := 1"
}
r :: fn() -> int { return #run g2(#system) }
g2 :: fn(s: *System) -> int { return 1 }
t :: fn(p: int) {
    parallel(p) {
        #unchecked { }
    }
}
#insert "y :: 2"
