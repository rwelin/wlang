m1 :: import "m1"
m2 :: import "m2"
m3 :: import "m3"
m4 :: import "m4"
m5 :: import "m5"
m6 :: import "m6"
m7 :: import "m7"
m8 :: import "m8"
m9 :: import "m9"
m10 :: import "m10"
ast :: import "std/ast"
io :: import "std/io"
// One expansion splices the quotes of ten modules: each `t` binds only
// the `t` of its own module's quote context (macro.hyg.resolve).
all :: fn() -> code {
    l := ast.list()
    for c in [10]code.{ m1.decl(), m2.decl(), m3.decl(), m4.decl(), m5.decl(),
                        m6.decl(), m7.decl(), m8.decl(), m9.decl(), m10.decl() } {
        l = ast.concat(l, c)
    }
    return ast.concat(l, m1.use())
}
main :: fn(sys: *System) -> int {
    @all()
    _ = io.write_str(sys.stdout, "ok\n")
    return 0
}
