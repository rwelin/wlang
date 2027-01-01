// rules: conf.impl.later conf.parse.full conf.later.report
// kind: compile-error
// flags: --lib
// [later] constructs found by the checker: each is an ordinary error of its
// unit (here one per declaration).
printf :: #foreign "printf" unsafe fn(f: rawptr, xs: ..i32) -> i32
n :: fn(s: string) {
    switch s {
    case "a":
    }
}
