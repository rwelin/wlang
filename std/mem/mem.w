// std/mem (spec §18.4). STAGE-0 STUB.
core :: import "std/core"

pub OutOfMemory :: core.OutOfMemory

pub new :: fn(a: *Allocator, v: $T) -> (*T, Error) { panic("std stub: mem.new") }
pub make :: fn($T: type, a: *Allocator, n: int) -> ([]T, Error)
    requires n >= 0
    requires is_zeroable(T)
{
    panic("std stub: mem.make")
}
pub make_fill :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)
    requires n >= 0
{
    panic("std stub: mem.make_fill")
}
pub grow :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)
    requires n >= len(s)
{
    panic("std stub: mem.grow")
}
pub free       :: fn(a: *Allocator, p: *$T) { panic("std stub: mem.free") }
pub free_slice :: fn(a: *Allocator, s: []$T) { panic("std stub: mem.free_slice") }
pub copy :: fn(dst: []$T, src: []T)
    requires len(dst) >= len(src)
{
    panic("std stub: mem.copy")
}

pub Arena :: struct {
    parent:     *Allocator
    chunk_size: int
}
pub arena :: fn(parent: *Allocator, chunk_size: int) -> Arena
    requires chunk_size > 0
{
    return Arena.{ parent = parent, chunk_size = chunk_size }
}
pub arena_allocator :: fn(ar: *Arena) -> Allocator { panic("std stub: mem.arena_allocator") }
pub arena_reset     :: fn(ar: *Arena) { panic("std stub: mem.arena_reset") }
pub arena_release   :: fn(ar: *Arena) { panic("std stub: mem.arena_release") }
