# std/raw

Memory access below the safe language (spec §18.5), for
allocators, runtimes and C interop. Every function is an `unsafe fn`
that the compiler implements as an intrinsic (`#tag supplied`): the
bodies here are placeholders. See spec §14.8 for the allocator
contract and the block header these functions maintain.

Declarations: [`Supplied`](#supplied) · [`supplied`](#supplied-1) · [`Block`](#block) · [`HEADER_SIZE`](#header_size) · [`GEN_STATIC`](#gen_static) · [`GEN_RETIRED`](#gen_retired) · [`FLAG_STATIC`](#flag_static-flag_frame-flag_poison) · [`FLAG_FRAME`](#flag_static-flag_frame-flag_poison) · [`FLAG_POISON`](#flag_static-flag_frame-flag_poison) · [`offset`](#offset) · [`diff`](#diff) · [`load`](#load) · [`store`](#store) · [`copy`](#copy) · [`fill`](#fill) · [`header_gen`](#header_gen) · [`header_flags`](#header_flags) · [`header_size`](#header_size-1) · [`bump_gen`](#bump_gen) · [`make_ptr`](#make_ptr) · [`make_slice`](#make_slice) · [`make_string`](#make_string) · [`block_of`](#block_of) · [`slice_block`](#slice_block) · [`string_block`](#string_block) · [`syscall`](#syscall)

## `Supplied`

```w
pub Supplied :: struct {}
```

The type of `supplied`.

## `supplied`

```w
pub supplied :: Supplied.{}
```

The tag of the functions of std whose bodies the implementation
supplies (spec std.src.supplied): their bodies are placeholders.

## `Block`

```w
pub Block :: struct { pub addr: rawptr; pub header: rawptr; pub size: int }
```

A block of memory: its address, its header and its size in bytes.

## `HEADER_SIZE`

```w
pub HEADER_SIZE :: 16
```

The size of a block header in bytes.

## `GEN_STATIC`

```w
pub GEN_STATIC   : u32 : 0
```

The generation of static memory's header.

## `GEN_RETIRED`

```w
pub GEN_RETIRED  : u32 : 0xFFFF_FFFF
```

The generation of a retired header, which is never handed out again.

## `FLAG_STATIC`, `FLAG_FRAME`, `FLAG_POISON`

```w
pub FLAG_STATIC  : u32 : 1
pub FLAG_FRAME   : u32 : 2
pub FLAG_POISON  : u32 : 4
```

The flags of a header: static memory, a frame, poisoned memory.

## `offset`

```w
pub offset       :: unsafe fn(p: rawptr, n: int) -> rawptr
```

Returns p + n bytes.

## `diff`

```w
pub diff         :: unsafe fn(a: rawptr, b: rawptr) -> int
```

Returns a - b in bytes.

## `load`

```w
pub load         :: unsafe fn($T: type, p: rawptr) -> T
```

Returns the T stored at p.

## `store`

```w
pub store        :: unsafe fn(p: rawptr, v: $T)
```

Stores v at p.

## `copy`

```w
pub copy         :: unsafe fn(dst: rawptr, src: rawptr, n: int)
```

Copies n bytes from src to dst; the ranges may overlap.

## `fill`

```w
pub fill         :: unsafe fn(dst: rawptr, byte: u8, n: int)
```

Sets n bytes at dst to byte.

## `header_gen`

```w
pub header_gen   :: unsafe fn(h: rawptr) -> u32
```

Returns the generation of the header at h.

## `header_flags`

```w
pub header_flags :: unsafe fn(h: rawptr) -> u32
```

Returns the flags of the header at h.

## `header_size`

```w
pub header_size  :: unsafe fn(h: rawptr) -> int
```

Returns the size recorded in the header at h.

## `bump_gen`

```w
pub bump_gen     :: unsafe fn(h: rawptr) -> bool
```

Adds 1 to the generation of the header at h, which makes every
reference into its memory stale; false if the header is now retired.

## `make_ptr`

```w
pub make_ptr     :: unsafe fn($T: type, b: Block) -> *T
```

Returns a checked pointer to the T at the start of b; its generation is
read from b's header. size_of(T) <= b.size.

## `make_slice`

```w
pub make_slice   :: unsafe fn($T: type, b: Block, n: int) -> []T
```

Returns a checked slice of the n values of T at the start of b.
n * size_of(T) <= b.size.

## `make_string`

```w
pub make_string  :: unsafe fn(b: Block, n: int) -> string
```

Returns the n bytes at the start of b as a string; they must be valid
UTF-8 and never be written again.

## `block_of`

```w
pub block_of     :: unsafe fn(p: *$T) -> Block
```

Returns the block p points into; traps (stale) if p is stale.

## `slice_block`

```w
pub slice_block  :: unsafe fn(s: []$T) -> Block
```

Returns the block s starts; traps (stale) if s is stale and not empty.

## `string_block`

```w
pub string_block :: unsafe fn(s: string) -> Block
```

Returns the block s starts.

## `syscall`

```w
pub syscall :: unsafe fn(n: int, a0: int, a1: int, a2: int, a3: int, a4: int, a5: int) -> int
```

Performs the Linux system call n with six arguments and returns the
kernel's result, a negative errno on failure (spec std.raw.syscall).

It is a native intrinsic on the linux targets and panics elsewhere, so
code selects it per target (`if build_option("target") ==
"linux-aarch64"`). std's OS layers use it; it is never part of a
public API.

