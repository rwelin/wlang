// rules: ct.only.fn ct.typeinfo.known ct.typeinfo.runtime
// kind: run
// Compile-time-only helpers that loop over field_info, called from #run
// and from constants; the materialised results are ordinary values.
fmt :: import "std/fmt"
S :: struct { id: u32; name: string; pub score: f64; flags: [3]u8 }
largest :: fn(t: type) -> string {
    best := field_info(t, 0)
    for i in 1..unwrap(type_info(t).record) {
        f := field_info(t, i)
        if size_of(f.type) > size_of(best.type) { best = f }
    }
    return best.name
}
padding :: fn(t: type) -> int {
    used := 0
    for i in 0..unwrap(type_info(t).record) { used += size_of(field_info(t, i).type) }
    return size_of(t) - used
}
PAD :: padding(S)
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", #run largest(S), PAD, #run padding(struct { a: u8; b: u64 }))
    return 0
}
