// The definition check's errors have no instantiation chain (generic.def.check):
// depth's check needs the instantiation depth(0), which proceeds and
// reports the same error with its chain; the two are one report, the
// check's. A latent error of twice, which main instantiates, is reported
// once, also without a chain, and twice(i64) is not checked.
depth :: fn($N: int) -> int {
    b: bool = 1
    if N == 0 { return 0 }
    K :: depth(0)
    return K + N
}
twice :: fn(x: $T) -> T {
    y: bool = 1
    return x + x
}
main :: fn(sys: *System) -> int { return depth(3) + twice(2) - 7 }
