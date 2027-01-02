// rules: generic.inst.cache ct.typeinfo.def
// kind: run
// A compile-time evaluation in a generic's signature is computed for each
// instantiation (it kept the first one's value: [1]u8 for both).
fmt :: import "std/fmt"
b :: fn(x: $F) -> [size_of(param_info(F, 0))]u8 { r: [size_of(param_info(F, 0))]u8; return r }
fb :: fn(v: bool) {}
fi :: fn(v: int) {}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", len(b(fb)), len(b(fi)))
    return 0
}
