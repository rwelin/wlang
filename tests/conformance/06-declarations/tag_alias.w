// rules: decl.tag.alias
// kind: compile-error
// flags: --lib
// A tag on a constant whose value is a type declared elsewhere (an alias,
// an instance of a type function) could never be read: E0914 at the first
// tag's expression. A tag on the type's own declaration is fine.
Mark :: struct {}
Pair :: fn($T: type) -> type { return struct { a: T; b: T } }

#tag Mark.{}
Point :: struct { x: int }

#tag Mark.{}
#tag 3
Alias :: Point

#tag Mark.{}
IntPair :: Pair(int)

#tag Mark.{}
Number :: int
