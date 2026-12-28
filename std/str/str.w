// std/str (spec §18.4). STAGE-0 STUB.

pub from_bytes :: fn(a: *Allocator, b: []u8) -> (string, Error) { panic("std stub: str.from_bytes") }
pub view_bytes :: unsafe fn(b: []u8) -> (string, Error) { panic("std stub: str.view_bytes") }
pub to_bytes   :: fn(a: *Allocator, s: string) -> ([]u8, Error) { panic("std stub: str.to_bytes") }
pub clone      :: fn(a: *Allocator, s: string) -> (string, Error) { panic("std stub: str.clone") }
pub free       :: fn(a: *Allocator, s: string) { panic("std stub: str.free") }

pub compare :: fn(x: string, y: string) -> int {
    n := min(len(x), len(y))
    for i in 0..n {
        if x[i] != y[i] {
            if x[i] < y[i] { return -1 }
            return 1
        }
    }
    if len(x) < len(y) { return -1 }
    if len(x) > len(y) { return 1 }
    return 0
}

pub find :: fn(s: string, sub: string) -> ?int {
    i := 0
    while i + len(sub) <= len(s) {
        j := 0
        while j < len(sub) && s[i + j] == sub[j] {
            j += 1
        }
        if j == len(sub) { return i }
        i += 1
    }
    return none
}

pub starts_with :: fn(s: string, prefix: string) -> bool {
    if len(prefix) > len(s) { return false }
    for i in 0..len(prefix) {
        if s[i] != prefix[i] { return false }
    }
    return true
}

pub decode :: fn(s: string, i: int) -> (r: rune, size: int)
    requires 0 <= i && i < len(s)
{
    panic("std stub: str.decode")
}

pub Builder :: struct {
    alloc: *Allocator
    buf:   []u8
    n:     int
}
pub builder      :: fn(a: *Allocator) -> Builder { return Builder.{ alloc = a } }
pub append       :: fn(b: *Builder, s: string) -> Error { panic("std stub: str.append") }
pub append_rune  :: fn(b: *Builder, r: rune) -> Error { panic("std stub: str.append_rune") }
pub append_int   :: fn(b: *Builder, x: i64) -> Error { panic("std stub: str.append_int") }
pub finish       :: fn(b: *Builder) -> string { panic("std stub: str.finish") }
pub builder_free :: fn(b: *Builder) { panic("std stub: str.builder_free") }
