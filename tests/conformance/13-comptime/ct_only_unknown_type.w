// rules: type.type.no_runtime ct.only.body
// kind: compile-error
// flags: --lib
// Outside compile-time-only functions, type values must be comptime-known.
f :: fn(ts: [2]type) -> int { return 0 }
g :: fn() {
    t: ?type = none
}
S :: struct { t: type; n: int }
make :: fn(t: type) -> S { return S.{ t = t, n = size_of(t) } }
h :: fn() -> int { return make(int).n }
k :: fn() -> int { return #run make(int).n }
