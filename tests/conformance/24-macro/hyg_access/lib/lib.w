factor :: 21
Point :: struct { pub x: int; hidden: int }
pub scaled :: fn(e: code) -> code { return #quote($(e) * factor) }
pub make_point :: fn(e: code) -> code { return #quote(Point.{ x = $(e), hidden = 1 }) }
