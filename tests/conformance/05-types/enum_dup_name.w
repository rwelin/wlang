// rules: type.enum.dup_name
// kind: compile-error
// flags: --lib
E :: enum { a; b; a }
