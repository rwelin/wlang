// rules: err.decl.alias err.name.builtin
// kind: run
fmt :: import "std/fmt"
core :: import "std/core"
NotFound :: core.NotFound
Mine :: error "mine"
Same :: Mine
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", NotFound == core.NotFound, Same == Mine, error_name(Same), error_name(NotFound))
    return 0
}
