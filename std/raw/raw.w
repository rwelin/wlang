// std/raw — compiler intrinsics (spec §18.5).
// The bodies are placeholders: the compiler implements these as intrinsics.

pub Block :: struct { pub addr: rawptr; pub header: rawptr; pub size: int }
pub HEADER_SIZE :: 16
pub GEN_STATIC   : u32 : 0
pub GEN_RETIRED  : u32 : 0xFFFF_FFFF
pub FLAG_STATIC  : u32 : 1
pub FLAG_FRAME   : u32 : 2
pub FLAG_POISON  : u32 : 4

pub offset       :: unsafe fn(p: rawptr, n: int) -> rawptr { panic("std stub: raw.offset") }
pub diff         :: unsafe fn(a: rawptr, b: rawptr) -> int { panic("std stub: raw.diff") }
pub load         :: unsafe fn($T: type, p: rawptr) -> T { panic("std stub: raw.load") }
pub store        :: unsafe fn(p: rawptr, v: $T) { panic("std stub: raw.store") }
pub copy         :: unsafe fn(dst: rawptr, src: rawptr, n: int) { panic("std stub: raw.copy") }
pub fill         :: unsafe fn(dst: rawptr, byte: u8, n: int) { panic("std stub: raw.fill") }
pub init_header  :: unsafe fn(h: rawptr, gen: u32, flags: u32, size: int) { panic("std stub: raw.init_header") }
pub header_gen   :: unsafe fn(h: rawptr) -> u32 { panic("std stub: raw.header_gen") }
pub header_flags :: unsafe fn(h: rawptr) -> u32 { panic("std stub: raw.header_flags") }
pub header_size  :: unsafe fn(h: rawptr) -> int { panic("std stub: raw.header_size") }
pub bump_gen     :: unsafe fn(h: rawptr) -> bool { panic("std stub: raw.bump_gen") }
pub make_ptr     :: unsafe fn($T: type, b: Block) -> *T { panic("std stub: raw.make_ptr") }
pub make_slice   :: unsafe fn($T: type, b: Block, n: int) -> []T { panic("std stub: raw.make_slice") }
pub make_string  :: unsafe fn(b: Block, n: int) -> string { panic("std stub: raw.make_string") }
pub block_of     :: unsafe fn(p: *$T) -> Block { panic("std stub: raw.block_of") }
pub slice_block  :: unsafe fn(s: []$T) -> Block { panic("std stub: raw.slice_block") }
pub string_block :: unsafe fn(s: string) -> Block { panic("std stub: raw.string_block") }

// std.raw.syscall: a Linux system call on the linux targets (the native
// backend makes it one instruction); elsewhere it panics.
pub syscall :: unsafe fn(n: int, a0: int, a1: int, a2: int, a3: int, a4: int, a5: int) -> int {
    panic("raw.syscall is available only on the linux targets")
}
