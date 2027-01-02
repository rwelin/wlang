// std/c: C interop helpers (spec §14.12, §18.4): the C types of the LP64
// targets as aliases, and conversions for calling `#foreign` functions.
raw :: import "std/raw"
mem :: import "std/mem"

// The C types of the LP64 targets (`c.int` is C's `int`).
pub char     :: u8
pub int      :: i32
pub uint     :: u32
pub long     :: i64
pub ulong    :: u64
pub longlong :: i64
pub size_t   :: u64
pub double   :: f64
pub float    :: f32

// Returns a NUL-terminated copy of s, in a new allocation from a, for a C
// function that takes a `char *`.
//
// Free it with `mem.free_slice`. Errors: `OutOfMemory`.
pub cstring :: fn(a: *Allocator, s: string) -> ([]u8, Error) {
    b: []u8
    b = mem.make(a, len(s) + 1) else return      // zeroed: the NUL is there
    for i in 0..len(s) { b[i] = s[i] }
    return b, ok
}

// Returns the address of b's first element (address 0 for an empty
// slice), to pass b to a C function.
//
// The address is valid while b is.
pub addr :: unsafe fn(b: []u8) -> rawptr { return raw.slice_block(b).addr }
