// rules: generic.inst.cache ct.typeinfo.def
// kind: run
// The same for a type function applied in the signature.
fmt :: import "std/fmt"
Box :: fn($T: type) -> type { return struct { v: T } }
b :: fn(x: $F) -> Box(param_info(F, 0)) { r: Box(param_info(F, 0)); return r }
fb :: fn(v: bool) {}
fi :: fn(v: int) {}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", b(fb).v, b(fi).v)
    return 0
}
