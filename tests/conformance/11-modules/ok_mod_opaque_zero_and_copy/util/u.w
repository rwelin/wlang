pub Box :: struct { n: int }
pub make :: fn(n: int) -> Box { return Box.{ n = n } }
pub get :: fn(b: *Box) -> int { return b.n }
