// rules: generic.def.rtdep generic.def.pending
// kind: run
// @check.eq(s, 3) expands to a type position type_of(left), which reads
// the variable left: comptime-known from a type, so not run-time
// dependence.
check :: import "std/check"
sum2 :: fn(xs: []$T) -> T {
    s := xs[0] + xs[1]
    @check.eq(s, 3)
    return s
}
main :: fn(sys: *System) -> int { a := [2]int.{ 1, 2 }; return sum2(a[..]) - 3 }
