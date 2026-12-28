// rules: decl.const.no_refs
// kind: compile-error
// flags: --lib
S :: struct { p: ?*int }
X :: S.{}
