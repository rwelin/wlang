// rules: fn.old.where conf.impl.accept
// kind: check
// flags: --lib
S :: struct { n: int }
push :: fn(s: *S) -> int
    ensures s.n == old(s.n) + 1
{
    s.n += 1
    return s.n
}
