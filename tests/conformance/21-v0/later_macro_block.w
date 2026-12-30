// rules: v0.later.report syn.simple.shape
// kind: compile-error
// flags: --lib
// A macro invocation with a trailing block argument; the block is not
// checked.
parse_all :: fn() {}
run :: fn() {
    @prof.zone("parse") {
        parse_all()
        undefined_inside()
    }
}
