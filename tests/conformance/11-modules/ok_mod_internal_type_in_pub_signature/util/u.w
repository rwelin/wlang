Hidden :: struct { v: int }
pub handle :: fn() -> Hidden { return Hidden.{ v = 1 } }
pub use :: fn(h: Hidden) -> int { return h.v }
