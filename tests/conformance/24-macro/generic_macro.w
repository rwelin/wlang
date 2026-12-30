// rules: macro.call.args macro.call.meaning
// kind: run
// A macro with `$` parameters is instantiated for its compile-time
// arguments; the other arguments follow as in a call.
fmt :: import "std/fmt"
ast :: import "std/ast"
zero_of :: fn($T: type, name: code) -> code { return #quote { $(name) : $(T) : 0 } }
repeat :: fn($n: int, e: code) -> code {
    out := ast.list()
    for i in 0..n { out = ast.concat(out, #quote { $(e) }) }
    return out
}
@zero_of(u8, Z)
bump :: fn(k: *int) { k.* += 1 }
main :: fn(sys: *System) -> int {
    k := 0
    @repeat(3, bump(&k))
    _ = fmt.print(sys.stdout, "% % %\n", Z, type_name(type_of(Z)), k)
    return 0
}
