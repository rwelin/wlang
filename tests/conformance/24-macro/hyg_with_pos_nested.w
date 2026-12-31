// rules: macro.hyg.mark macro.hyg.resolve code.ast.positions std.macro.table
// kind: test
// ast.with_pos keeps the names of the code it moves: identifiers that an
// outer quote wrote keep their context and mark when an inner macro of
// that quote repositions them (here `y`, and the callee `same` of a
// @check.table written in a quote).
ast :: import "std/ast"
check :: import "std/check"
moved :: fn(e: code) -> code { return ast.with_pos(#quote($(e) + 1), e) }
same :: fn(a: int, b: int) { assert(a == b) }
outer :: fn(dst: code) -> code {
    return #quote {
        y := 41
        $(dst) = @moved(y)
        @check.table(same, .{y, 41}, .{y + 1, 42})
    }
}
test "nested with_pos" {
    r := 0
    @outer(r)
    @check.eq(r, 42)
}
