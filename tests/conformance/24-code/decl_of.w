// rules: code.ast.decl_of code.value.kinds code.ast.source
// kind: run
// ast.decl_of is the declaration that created a nominal type: for a type
// made by a type function, the type function's; absent for other types.
fmt :: import "std/fmt"
ast :: import "std/ast"
Pair :: struct { a: int; b: int }
Box :: fn($T: type) -> type { return struct { v: T } }
Id :: distinct int
names :: fn(p: type, b: type, i: type) -> string {
    return ast.join(ast.name(unwrap(ast.node(ast.decl_of(p)).const_decl).name), " ",
        ast.name(unwrap(ast.node(ast.decl_of(b)).const_decl).name), " ",
        ast.name(unwrap(ast.node(ast.decl_of(i)).const_decl).name), " ",
        ast.present(ast.decl_of([2]int)), " ", ast.present(ast.decl_of(*Pair)))
}
R :: #run names(Pair, Box(u8), Id)
S :: #run ast.source(ast.decl_of(Pair))
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n", R, unwrap(S))
    return 0
}
