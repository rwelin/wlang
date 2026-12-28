// rules: type.enum.dup_value
// kind: compile-error
// flags: --lib
E :: enum { a = 1; b = 1 }
