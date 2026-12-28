// rules: fn.requires.const_args conf.impl.accept
// kind: check
// flags: --lib
pos :: fn(x: int) -> bool { return x > 0 }
g :: fn(x: int) -> int
    requires pos(x)
{
    return x
}
f :: fn() -> int { return g(3) }
