// rules: decl.const.no_refs
// kind: compile-error
// flags: --lib
XS :: [3]int.{ 1, 2, 3 }
S :: struct { s: []int }
K :: S.{}
