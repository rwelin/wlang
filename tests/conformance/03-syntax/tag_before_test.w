// rules: syn.tag.target
// kind: compile-error
// flags: --lib
// a tag cannot apply to a test
#tag 1
#tag 2
test "t" {}
