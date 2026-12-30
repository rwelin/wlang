// rules: macro.hyg.nested macro.hyg.hidden macro.splice.nested
// kind: run
// A module-scope invocation in spliced code: the names inner makes with
// ast.ident take the context of its callee name, so they are outer's
// hidden helpers, not the program's.
fmt :: import "std/fmt"
ast :: import "std/ast"
inner :: fn() -> code {
    return #quote { $(ast.ident("got")) :: fn() -> int { return $(ast.ident("x")) } }
}
outer :: fn(name: code) -> code {
    return #quote {
        x :: 5
        @inner()
        $(name) :: fn() -> int { return got() + 1 }
    }
}
@outer(six)
x :: 100
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", six(), x)
    return 0
}
