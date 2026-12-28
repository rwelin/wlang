// rules: syn.results.all_or_none
// kind: compile-error
// flags: --lib
f :: fn() -> (int, err: Error) {}
