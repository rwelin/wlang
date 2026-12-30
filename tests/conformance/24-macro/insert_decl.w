// rules: macro.insert.operand macro.phase.module macro.splice.nested macro.hyg.context
// kind: run
// InsertDecl splices a code constant; a result may contain further
// module-scope invocations, expanded in turn.  (Names made from strings
// have use-site context: they are not hidden.)
fmt :: import "std/fmt"
ast :: import "std/ast"
DECLS :: #quote {
    pub $("one") :: 1
    @two_of($(ast.ident("two")))
}
two_of :: fn(name: code) -> code { return #quote { $(name) :: one + 1 } }
#insert DECLS
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", one, two)
    return 0
}
