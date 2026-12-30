Perm :: enum { read; write; exec }
@derive(Perm, Perms, perm_bit)

Wide :: enum {
    m0; m1; m2; m3; m4; m5; m6; m7; m8
}
@derive(Wide, Wides, wide_bit)

test "bits" {
    assert(size_of(Perms) == 1)
    assert(cast(u8, perm_bit(.read)) == 1)
    assert(cast(u8, perm_bit(.exec)) == 4)
    rw := cast(Perms, cast(u8, perm_bit(.read)) | cast(u8, perm_bit(.write)))
    assert(cast(u8, rw) == 3)
    assert(size_of(Wides) == 2)
    assert(cast(u16, wide_bit(.m8)) == 256)
}
