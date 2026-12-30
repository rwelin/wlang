// rules: macro.insert.operand
// kind: compile-error
// flags: --lib
// The retired string form of InsertDecl: the operand must be a code value.
#insert "x :: 1"
