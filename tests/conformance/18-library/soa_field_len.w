// rules: std.macro.soa macro.fail.report
// kind: compile-error
// flags: --lib
// A field named len would collide with the length field: a failure.
soa :: import "std/soa"
S :: struct { len: int; x: f64 }
@soa.derive(S, Ss, ss_make, ss_free, s_get, s_set)
