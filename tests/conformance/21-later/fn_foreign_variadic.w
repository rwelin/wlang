// rules: conf.impl.later conf.parse.full
// kind: compile-error
// flags: --lib
printf :: #foreign "printf" unsafe fn(f: rawptr, xs: ..i32) -> i32
