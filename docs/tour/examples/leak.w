mem :: import "std/mem"

make_buffer :: fn(a: *Allocator) -> ([]u8, Error) {
    return mem.make(u8, a, 256)
}

test "buffer is zeroed" (sys: *System) {
    buf, err := make_buffer(sys.alloc)
    assert(err == ok)
    assert(buf[0] == 0 && buf[255] == 0)
    // forgot: defer mem.free_slice(sys.alloc, buf)
}
