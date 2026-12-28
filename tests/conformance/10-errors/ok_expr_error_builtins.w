// rules: err.name.builtin conf.impl.accept
// kind: check
// flags: --lib
E :: error "something failed"
N :: error_name(E)
M :: error_message(E)
f :: fn(e: Error) -> string { return error_name(e) }
