// rules: decl.tag.value
// kind: compile-error
// flags: --lib
// A tag's value must be materialisable and not compile-time-only: E0912
// at the tag's expression (one error per unit).
Refs :: struct { s: []int }
#tag Refs.{}
A :: 1
#tag int
B :: 2
P :: struct {
    #tag Refs.{}
    a: int
}
