// rules: type.bytes.form type.bytes.ops type.bytes.slice type.bytes.iter type.bytes.eq expr.conv.bytes ct.materialise.ok
// kind: run
// bytes: an immutable byte view with string's layout and no UTF-8
// invariant; from strings (a view), from comptime-known [N]u8 (static
// data) and, in unsafe code, from []u8
fmt :: import "std/fmt"
is_bytes :: fn(t: type) -> bool {
    switch type_info(t) {
    case .bytes_value: return true
    else: return false
    }
}
MAGIC :: cast(bytes, [4]u8.{ 0x89, 0x50, 0x4E, 0x47 })
table :: fn() -> [8]u8 {
    t: [8]u8
    for i in 0..8 { t[i] = cast(u8, 255 - i * 17) }
    return t
}
TABLE : bytes : cast(bytes, #run table())
sum :: fn(b: bytes) -> int {
    s := 0
    for x in b { s += cast(int, x) }
    return s
}
main :: fn(sys: *System) -> int {
    w := sys.stdout
    s := "héllo"
    b := cast(bytes, s)
    _ = fmt.print(w, "% % % %\n", len(b), b[1], b[2], len(MAGIC))
    // slicing does not check UTF-8 boundaries: the middle of é is fine
    mid := b[2..4]
    _ = fmt.print(w, "% % %\n", len(mid), mid[0], mid[1])
    _ = fmt.print(w, "% %\n", MAGIC[0], MAGIC[3])
    _ = fmt.print(w, "% % %\n", sum(TABLE), TABLE[7], sum(MAGIC[1..]))
    for x, i in MAGIC[..2] { _ = fmt.print(w, "[% %]", i, x) }
    _ = fmt.print(w, "\n")
    _ = fmt.print(w, "% % %\n", b == cast(bytes, "héllo"), b == MAGIC, b[0..1] == cast(bytes, "h"))
    // a view of mutable bytes, in unsafe code
    arr: [3]u8
    arr[0] = 0xFF
    v: bytes = .{}
    unsafe { v = cast(bytes, arr[..]) }
    _ = fmt.print(w, "% % %\n", len(v), v[0], sum(v))
    back: []u8
    unsafe { back = cast([]u8, MAGIC) }
    _ = fmt.print(w, "% %\n", len(back), back[1])
    z: bytes
    _ = fmt.print(w, "% % % %\n", len(z), type_name(bytes), #run is_bytes(bytes), size_of(bytes))
    o: ?bytes = none
    _ = fmt.print(w, "% %\n", o == none, size_of(?bytes))
    return 0
}
