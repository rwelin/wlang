// rules: v0.later.report
// kind: compile-error
// flags: --lib
// #tag before a module-scope constant declaration.
NoAlloc :: struct {}
pub no_alloc :: NoAlloc.{}

#tag no_alloc
#tag 2
hash :: fn(s: string) -> u64 { return 0 }
