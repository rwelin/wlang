// rules: mem.static.header mem.header.gen mem.header.flags std.raw.api
// kind: run
fmt :: import "std/fmt"
raw :: import "std/raw"
main :: fn(sys: *System) -> int {
    a := "first literal"
    b := "second"
    unsafe {
        ba := raw.string_block(a)
        bb := raw.string_block(b)
        _ = fmt.print(sys.stdout, "% % %\n", raw.header_gen(ba.header), raw.header_flags(ba.header) & raw.FLAG_STATIC, ba.header == bb.header)
    }
    return 0
}
