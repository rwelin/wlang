pub Vec :: fn($T: type) -> type {
    return struct { pub items: []T; pub n: int }
}
pub push :: fn(v: *Vec($T), a: *Allocator, x: T) { v.n += 1 }
