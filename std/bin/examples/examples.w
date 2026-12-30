// The examples of std/bin, shown in its reference (std/STYLE.md §11).
bin :: import "std/bin"

test "example: bin" {
    buf: [8]u8
    bin.put_be_u32(buf[..], 0, 0xCAFE_F00D)
    assert(buf[0] == 0xCA && bin.be_u32(buf[..], 0) == 0xCAFE_F00D && bin.le_u16(buf[..], 0) == 0xFECA)
    assert(bin.equal("W", cast(bytes, "W")) && unwrap(bin.index(buf[..], buf[3..4], 0)) == 3)
}

test "example: bin.uvarint" {
    buf: [bin.MAX_VARINT]u8
    n := bin.put_uvarint(buf[..], 0, 300)
    x, m, err := bin.uvarint(buf[..], 0)
    assert(n == 2 && err == ok && x == 300 && m == 2)
}
