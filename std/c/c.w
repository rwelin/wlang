// std/c — C interop helpers (spec §14.12, §18.4).
raw :: import "std/raw"
// Aliases for the LP64 targets.
pub char     :: u8
pub int      :: i32
pub uint     :: u32
pub long     :: i64
pub ulong    :: u64
pub longlong :: i64
pub size_t   :: u64
pub double   :: f64
pub float    :: f32

// A NUL-terminated copy of s (free with the allocator: a.free(a.data, raw.slice_block(b))).
pub cstring :: fn(a: *Allocator, s: string) -> ([]u8, Error) {
    n := len(s)
    blk := raw.Block.{}
    err := ok
    unsafe { blk, err = a.alloc(a.data, n + 1, 1) }
    if err != ok { return _, err }
    b: []u8
    unsafe {
        if n > 0 { raw.copy(blk.addr, raw.string_block(s).addr, n) }
        raw.store(raw.offset(blk.addr, n), cast(u8, 0))
        b = raw.make_slice(u8, blk, n + 1)
    }
    return b, ok
}

// Address of element 0 (address 0 for an empty slice).
pub addr :: unsafe fn(b: []u8) -> rawptr { return raw.slice_block(b).addr }
