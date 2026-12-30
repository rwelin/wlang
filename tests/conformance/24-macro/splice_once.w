// rules: macro.splice.once macro.phase.body
// kind: run
// An invocation in a generic function is expanded per instantiation; in a
// constant initialiser and a test body, when checking reaches it.
ast :: import "std/ast"
fmt :: import "std/fmt"
name_of :: fn(t: type) -> code { return ast.value(type_name(t)) }
describe :: fn($T: type, x: T) -> string { return @name_of(T) }
K :: @name_of(bool)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", describe(int, 1), describe(string, "s"), K)
    return 0
}
