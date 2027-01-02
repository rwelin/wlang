# std/c

C interop helpers (spec §14.12, §18.4): the C types of the LP64
targets as aliases, and conversions for calling `#foreign` functions.

Declarations: [`char`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`int`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`uint`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`long`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`ulong`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`longlong`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`size_t`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`double`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`float`](#char-int-uint-long-ulong-longlong-size_t-double-float) · [`cstring`](#cstring) · [`addr`](#addr)

## `char`, `int`, `uint`, `long`, `ulong`, `longlong`, `size_t`, `double`, `float`

```w
pub char     :: u8
pub int      :: i32
pub uint     :: u32
pub long     :: i64
pub ulong    :: u64
pub longlong :: i64
pub size_t   :: u64
pub double   :: f64
pub float    :: f32
```

The C types of the LP64 targets (`c.int` is C's `int`).

## `cstring`

```w
pub cstring :: fn(a: *Allocator, s: string) -> ([]u8, Error)
```

Returns a NUL-terminated copy of s, in a new allocation from a, for a C
function that takes a `char *`.

Free it with `mem.free_slice`. Errors: `OutOfMemory`.

Example:

```w
s, err := c.cstring(sys.alloc, "hi")
assert(err == ok)
defer mem.free_slice(sys.alloc, s)
assert(len(s) == 3 && s[0] == 'h' && s[1] == 'i' && s[2] == 0)
```

## `addr`

```w
pub addr :: unsafe fn(b: []u8) -> rawptr
```

Returns the address of b's first element (address 0 for an empty
slice), to pass b to a C function.

The address is valid while b is.

