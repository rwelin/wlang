// rules: syn.tag.target
// kind: compile-error
// flags: --lib
// a tag cannot apply to a module-scope macro invocation
#tag 1
@m.derive(S)
S :: struct {}
