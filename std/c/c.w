// std/c — C interop helpers (spec §14.12, §18.4). STAGE-0 STUB.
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

pub cstring :: fn(a: *Allocator, s: string) -> ([]u8, Error) { panic("std stub: c.cstring") }
pub addr    :: unsafe fn(b: []u8) -> rawptr { panic("std stub: c.addr") }
