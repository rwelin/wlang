// rules: std.macro.soa
// kind: run
// The struct-of-arrays form of a struct without fields has only len.
fmt :: import "std/fmt"
soa :: import "std/soa"
Unit :: struct {}
@soa.derive(Unit, Units, units_make, units_free, unit_get, unit_set)
main :: fn(sys: *System) -> int {
    us, err := units_make(sys.alloc, 3)
    if err != ok { return 1 }
    unit_set(&us, 2, unit_get(&us, 0))
    _ = fmt.print(sys.stdout, "%\n", us.len)
    units_free(sys.alloc, us)
    return 0
}
