// rules: mem.ref.none mem.ref.layout std.raw.api
// kind: run
// none is addr = 0 for ?*T, ?any and ?fn, and len = 2^64 - 1 for ?[]T
// and ?string (read through the representation in unsafe code)
fmt :: import "std/fmt"
raw :: import "std/raw"
word :: fn(p: *$T, off: int) -> u64 {
    unsafe { return raw.load(u64, raw.offset(raw.block_of(p).addr, off)) }
}
main :: fn(sys: *System) -> int {
    p : ?*int = none
    a : ?any = none
    f : ?fn() = none
    s : ?[]u8 = none
    t : ?string = none
    x := 5
    q : ?*int = &x
    _ = fmt.print(sys.stdout, "% % % % % %\n", word(&p, 0), word(&a, 0), word(&f, 0), word(&s, 16), word(&t, 16), word(&q, 0) != 0)
    _ = fmt.print(sys.stdout, "% % % % %\n", size_of(?*int), size_of(?any), size_of(?fn()), size_of(?[]u8), size_of(?string))
    return 0
}
