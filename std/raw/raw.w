// std/raw: memory access below the safe language (spec §18.5), for
// allocators, runtimes and C interop. Every function is an `unsafe fn`
// that the compiler implements as an intrinsic: the bodies here are
// placeholders. See spec §14.8 for the allocator contract and the block
// header these functions maintain.

// A block of memory: its address, its header and its size in bytes.
pub Block :: struct { pub addr: rawptr; pub header: rawptr; pub size: int }

// The size of a block header in bytes.
pub HEADER_SIZE :: 16

// The generation of static memory's header.
pub GEN_STATIC   : u32 : 0
// The generation of a retired header, which is never handed out again.
pub GEN_RETIRED  : u32 : 0xFFFF_FFFF

// The flags of a header: static memory, a frame, poisoned memory.
pub FLAG_STATIC  : u32 : 1
pub FLAG_FRAME   : u32 : 2
pub FLAG_POISON  : u32 : 4

// Returns p + n bytes.
pub offset       :: unsafe fn(p: rawptr, n: int) -> rawptr { panic("std stub: raw.offset") }
// Returns a - b in bytes.
pub diff         :: unsafe fn(a: rawptr, b: rawptr) -> int { panic("std stub: raw.diff") }
// Returns the T stored at p.
pub load         :: unsafe fn($T: type, p: rawptr) -> T { panic("std stub: raw.load") }
// Stores v at p.
pub store        :: unsafe fn(p: rawptr, v: $T) { panic("std stub: raw.store") }
// Copies n bytes from src to dst; the ranges may overlap.
pub copy         :: unsafe fn(dst: rawptr, src: rawptr, n: int) { panic("std stub: raw.copy") }
// Sets n bytes at dst to byte.
pub fill         :: unsafe fn(dst: rawptr, byte: u8, n: int) { panic("std stub: raw.fill") }
// Writes a header at h with the given generation, flags and size.
pub init_header  :: unsafe fn(h: rawptr, gen: u32, flags: u32, size: int) { panic("std stub: raw.init_header") }
// Returns the generation of the header at h.
pub header_gen   :: unsafe fn(h: rawptr) -> u32 { panic("std stub: raw.header_gen") }
// Returns the flags of the header at h.
pub header_flags :: unsafe fn(h: rawptr) -> u32 { panic("std stub: raw.header_flags") }
// Returns the size recorded in the header at h.
pub header_size  :: unsafe fn(h: rawptr) -> int { panic("std stub: raw.header_size") }
// Adds 1 to the generation of the header at h, which makes every
// reference into its memory stale; false if the header is now retired.
pub bump_gen     :: unsafe fn(h: rawptr) -> bool { panic("std stub: raw.bump_gen") }
// Returns a checked pointer to the T at the start of b; its generation is
// read from b's header. size_of(T) <= b.size.
pub make_ptr     :: unsafe fn($T: type, b: Block) -> *T { panic("std stub: raw.make_ptr") }
// Returns a checked slice of the n values of T at the start of b.
// n * size_of(T) <= b.size.
pub make_slice   :: unsafe fn($T: type, b: Block, n: int) -> []T { panic("std stub: raw.make_slice") }
// Returns the n bytes at the start of b as a string; they must be valid
// UTF-8 and never be written again.
pub make_string  :: unsafe fn(b: Block, n: int) -> string { panic("std stub: raw.make_string") }
// Returns the block p points into; traps (stale) if p is stale.
pub block_of     :: unsafe fn(p: *$T) -> Block { panic("std stub: raw.block_of") }
// Returns the block s starts; traps (stale) if s is stale and not empty.
pub slice_block  :: unsafe fn(s: []$T) -> Block { panic("std stub: raw.slice_block") }
// Returns the block s starts.
pub string_block :: unsafe fn(s: string) -> Block { panic("std stub: raw.string_block") }

// Performs the Linux system call n with six arguments and returns the
// kernel's result, a negative errno on failure (spec std.raw.syscall).
//
// It is a native intrinsic on the linux targets and panics elsewhere, so
// code selects it per target (`if build_option("target") ==
// "linux-aarch64"`). std's OS layers use it; it is never part of a
// public API.
pub syscall :: unsafe fn(n: int, a0: int, a1: int, a2: int, a3: int, a4: int, a5: int) -> int {
    panic("raw.syscall is available only on the linux targets")
}
