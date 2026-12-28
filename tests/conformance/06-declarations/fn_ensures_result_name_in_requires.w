// rules: decl.scope.undefined
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> (r: int)
    requires r > 0
{
    return x
}
