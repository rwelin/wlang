// rules: syn.expr.type_prefix expr.lit.value
// kind: compile-error
// flags: --lib
// & is a value prefix: its operand is the whole Node.{...}, a literal,
// which is not addressable
Node :: struct { v: int }
f :: fn() -> *Node { return &Node.{ v = 7 } }
