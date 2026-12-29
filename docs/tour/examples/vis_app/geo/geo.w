pub Vec :: struct {
    pub x: int
    pub y: int
}

pub Counter :: struct {
    hits: int               // internal: only this module can touch it
}

pub hit :: fn(c: *Counter) { c.hits += 1 }
pub hits :: fn(c: *Counter) -> int { return c.hits }

pub add :: fn(a: Vec, b: Vec) -> Vec {
    return Vec.{ x = a.x + b.x, y = a.y + b.y }
}

helper :: fn() -> int { return 1 }      // not pub
