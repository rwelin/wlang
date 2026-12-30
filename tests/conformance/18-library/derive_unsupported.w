// rules: std.macro.derive macro.fail.report
// kind: compile-error
// flags: --lib
// A part without equality (a slice), or without a hash (a float).
derive :: import "std/derive"
Bag :: struct { items: []int }
Pt :: struct { x: f64 }
@derive.eq(Bag, bag_eq)
@derive.eq(Pt, pt_eq)
@derive.hash(Pt, pt_hash)
