// rules: code.quote.convert code.value.kinds
// kind: run
// Every row of the unquote conversion table, in each position.
ast :: import "std/ast"
fmt :: import "std/fmt"

f :: fn(c: code) -> string { return ast.format(c) }
nm :: fn() -> code { return #quote(field) }
s :: fn() -> code { return #quote("text") }
c :: fn() -> code { return #quote(x + 1) }

// code: in an Operand, a Name and a Str position
R1 :: #run f(#quote($(c()) * 2))
R2 :: #run f(#quote(p.$(nm())))
R3 :: #run f(#quote { test $(s()) {} })
// string: a string_lit, an identifier, the string
R4 :: #run f(#quote($("a b") + 1))
R5 :: #run f(#quote { $("name") := 1 })
R6 :: #run f(#quote(p.$("name")))
R7 :: #run f(#quote { test $("t1") {} })
// type: a type_ref
R8 :: #run f(#quote(cast($([]int), y) + size_of($(?u8))))
// other materialisable types: ast.value
R9 :: #run f(#quote($(3.5) + $(true) + $('a') + $(-7) + $(cast(u8, 200))))
Color :: enum { red; green }
Oops :: error "oops"
S :: struct { a: int; b: bool }
id :: fn(x: int) -> int { return x }
R11 :: #run f(#quote($(Color.green) + $(Oops) + $(S.{ a = 1 }) + $([2]u8.{ 3, 4 }) + $(id)))
R10 :: #run ast.category(#quote($(7))) == .expr && unwrap(ast.node(#quote($(7))).value).text == "7"

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n%\n%\n%\n", R1, R2, R3, R4, R5)
    _ = fmt.print(sys.stdout, "%\n%\n%\n%\n%\n%\n", R6, R7, R8, R9, R11, R10)
    return 0
}
