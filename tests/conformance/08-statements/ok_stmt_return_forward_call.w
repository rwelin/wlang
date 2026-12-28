// rules: stmt.return.count stmt.return.call_types conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> (int, Error) { return g() }
