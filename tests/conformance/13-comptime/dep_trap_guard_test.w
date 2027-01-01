// rules: ct.dep.param ct.trap.dep ct.trap.fail ct.trap.stmt ct.must.exec trap.report.query trap.report.clause trap.report.eval
// kind: test
// A fold, query, clause or evaluation that fails for an instantiation's
// compile-time arguments, under a run-time condition, is not an error: the
// program runs, and traps only if the condition holds. Each case runs with
// `deep` false (it passes) and with `deep` true (it traps).
meta :: import "std/meta"
bin :: import "std/bin"
ast :: import "std/ast"

// a query under a run-time condition
name0 :: fn($t: type, deep: bool) -> string {
    if deep { return field_info(t, 0).name }
    return "?"
}
// a clause of a std function
describe :: fn($t: type, deep: bool) -> int {
    if deep { return meta.field_count(t) }
    return 0
}
// a clause whose type argument is inferred
same :: fn(x: $T, y: T, deep: bool) -> bool {
    if deep { return bin.equal(x, y) }
    return false
}
// a constant-argument clause
offset_x :: fn($t: type, deep: bool) -> int {
    if deep { return meta.offset_of(t, "x") }
    return 0
}
// through a helper instantiation
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
helper :: fn($t: type, deep: bool) -> int {
    if deep { return len(first_name(t)) }
    return 0
}
get_x :: fn($t: type) -> int { return meta.offset_of(t, "x") }
helper_constarg :: fn($t: type, deep: bool) -> int {
    if deep { return get_x(t) }
    return 0
}
count_of :: fn($t: type) -> int { return meta.field_count(t) }
helper_clause :: fn($t: type, deep: bool) -> int {
    if deep { return count_of(t) }
    return 0
}
// a clause in a type position
Grid :: fn($W: int) -> type
    requires W > 0
{
    return struct { c: [W]u8 }
}
typepos :: fn($N: int, $t: type, deep: bool) -> int {
    if deep {
        g: Grid(N - 1)
        return len(g.c)
    }
    return 0
}
// a local constant
first_len :: fn($t: type, deep: bool) -> int {
    if deep {
        F :: field_info(t, 0)
        a: [len(F.name)]u8
        return len(a)
    }
    return 0
}
// a clause that the result type needs
names :: fn($t: type) -> [meta.field_count(t)]string
    requires type_info(t).record != none
{
    r: [meta.field_count(t)]string
    return r
}
result :: fn($t: type, deep: bool) -> int {
    if deep {
        n := names(t)
        return len(n) + len(n[0])
    }
    return 0
}
// a local function that uses the instantiation's parameter
outer :: fn($T: type, deep: bool) -> int {
    inner :: fn(k: int) -> int { return field_info(T, 0).offset + k }
    if deep { return inner(1) }
    return 0
}
// a macro argument
m :: fn(n: int) -> code { return ast.int_lit(cast(u64, n)) }
macro_arg :: fn($T: type, deep: bool) -> int {
    if deep { return @m(len(first_name(T))) }
    return 0
}
// an evaluation in a type position; its message has a '%'
too_wide :: fn(n: int) -> int {
    if n > 4 { panic("wider than %: % of a word", n, "100%") }
    return n
}
eval_pos :: fn($t: type, deep: bool) -> int {
    if deep {
        a: [too_wide(size_of(t))]u8
        return len(a)
    }
    return 0
}
// an overflowing fold
shift :: fn($N: int, deep: bool) -> int {
    if deep { return 1 << N }
    return 0
}

// std/meta's functions are compile-time-only: these run at compile time
D :: describe(int, false)
O :: offset_x(int, false)
HC :: helper_clause(int, false)
HK :: helper_constarg(int, false)

test "all shallow" {
    deep := false
    assert(name0(int, deep) == "?")
    assert(!same(1, 2, deep))
    assert(helper(int, deep) == 0)
    assert(D + O + HC + HK == 0)
    assert(typepos(1, int, deep) + first_len(int, deep) + result(int, deep) == 0)
    assert(outer(int, deep) + macro_arg(int, deep) + shift(70, deep) + eval_pos(int, deep) == 0)
}
test "query" {
    deep := true
    _ = name0(int, deep)
}
test "inferred clause" {
    deep := true
    _ = same(1, 2, deep)
}
test "helper" {
    deep := true
    _ = helper(int, deep)
}
test "type position" {
    deep := true
    _ = typepos(1, int, deep)
}
test "local constant" {
    deep := true
    _ = first_len(int, deep)
}
test "result type" {
    deep := true
    _ = result(int, deep)
}
test "local function" {
    deep := true
    _ = outer(int, deep)
}
test "macro argument" {
    deep := true
    _ = macro_arg(int, deep)
}
test "fold" {
    deep := true
    _ = shift(70, deep)
}
test "evaluation" {
    deep := true
    _ = eval_pos(int, deep)
}
