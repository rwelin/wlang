// rules: decl.tag.value
// kind: compile-error
// flags: --lib
// A tag query that reads the tags of a declaration while they are being
// evaluated traps: E0901 at the tag's expression. A tag of P that needs a
// type whose definition needs P is E0907 at the tag's expression.
ast :: import "std/ast"
Mark :: struct { n: int }
count :: fn(t: type) -> int {
    if m := ast.type_tag(t, Mark) { return m.n + 1 }
    return 0
}
#tag Mark.{ n = count(P) }
P :: struct { x: int }

Init :: struct { q: Q }
#tag Init.{ q = Q.{ x = 1 } }
Q :: struct { x: int }
