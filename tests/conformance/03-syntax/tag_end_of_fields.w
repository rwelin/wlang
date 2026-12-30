// rules: syn.tag.target
// kind: compile-error
// flags: --lib
// a tag at the end of a field list applies to nothing
S :: struct {
    x: int
    #tag 1
}
