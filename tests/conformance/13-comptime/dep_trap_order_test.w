// rules: ct.trap.stmt ct.must.exec stmt.eval.own stmt.term.def expr.order.ltr stmt.assign.order trap.report.clause
// kind: test
// Trap statements execute their statement in source order up to the
// trapping operation, then trap; a trapping excluded operand traps only
// when it is evaluated.
fmt :: import "std/fmt"
bin :: import "std/bin"

first_off :: fn($t: type) -> int { return field_info(t, 0).offset }

// the branches of an if ... else if
term_branch :: fn($t: type, k: int) -> int {
    if k == 1 {
        return field_info(t, 0).offset
    } else if k == 2 {
        return field_info(t, 1).offset
    }
    return 7
}
// in a defer
term_defer :: fn($t: type, want: bool) -> int {
    k := 0
    {
        defer { if want { k = field_info(t, 0).offset } }
        k = 7
    }
    return k - 7
}
// in an else block
else_clause :: fn($t: type, s: ?string) -> string {
    x := s else { return field_info(t, 0).name }
    return x
}
// in an assert message
assert_msg :: fn($t: type, good: bool) -> int {
    assert(good, "bad field %", field_info(t, 0).name)
    return 0
}
// the right operand of &&
and_right :: fn($t: type, want: bool) -> bool {
    return want && field_info(t, 0).offset == 0
}
// a detail operand
D :: struct { pub at: int }
Failed :: error "failed"
detail :: fn($t: type, e: Error) -> Error(D) {
    return e, D.{ at = field_info(t, 0).offset }
}
// after a conditional return
after_return :: fn($t: type, early: bool) -> int {
    if early { return 1 }
    return field_info(t, 0).offset
}
// the operands before the trapping one are evaluated (and their checks)
log :: fn(sys: *System, s: string) -> int {
    _ = fmt.print(sys.stdout, "%\n", s)
    return 0
}
pair :: fn(x: int, y: int) -> int { return x + y }
order :: fn($t: type, sys: *System, a: []int, i: int, deep: bool) -> int {
    if deep { return pair(log(sys, "about to read") + a[i], field_info(t, 0).offset) }
    return 0
}
// the arguments of a call of an invalid instantiation
same :: fn(sys: *System, x: $T, y: T, deep: bool) -> bool {
    if deep { return bin.equal(x + log(sys, "comparing"), y) }
    return false
}
// an assignment's place, without its check; a compound assignment loads it
assign :: fn($t: type, a: []int, i: int, deep: bool) {
    if deep { a[i] = field_info(t, 0).offset }
}
op_assign :: fn($t: type, a: []int, i: int, deep: bool) {
    if deep { a[i] += field_info(t, 0).offset }
}
// a compound assignment to a local
op_assign_local :: fn($t: type, n: int) -> int {
    s := 0
    if n > 0 { s += field_info(t, 0).offset }
    return s
}

test "not reached" {
    k := 0
    e: Error = ok
    assert(term_branch(int, k) == 7)
    assert(term_defer(int, k != 0) == 0)
    assert(else_clause(int, "ab") == "ab")
    assert(assert_msg(int, k == 0) == 0)
    assert(!and_right(int, k != 0))
    assert(detail(int, e) == ok)
    assert(after_return(int, k == 0) == 1)
    assert(op_assign_local(int, k) == 0)
}
test "else if" {
    k := 2
    _ = term_branch(int, k)
}
test "defer" {
    k := 1
    _ = term_defer(int, k != 0)
}
test "else block" {
    s: ?string = none
    _ = else_clause(int, s)
}
test "assert message" {
    k := 1
    _ = assert_msg(int, k == 0)
}
test "right operand" {
    k := 1
    _ = and_right(int, k != 0)
}
test "detail operand" {
    e: Error = Failed
    _ = detail(int, e)
}
test "after return" {
    k := 0
    _ = after_return(int, k != 0)
}
test "source order" (sys: *System) {
    a := [2]int.{ 1, 2 }
    k := 5
    _ = order(int, sys, a[..], k, k > 0)
}
test "arguments first" (sys: *System) {
    k := 1
    _ = same(sys, 1, 2, k > 0)
}
test "assignment" {
    a := [2]int.{ 1, 2 }
    k := 5
    assign(int, a[..], k, k > 0)
}
test "compound assignment" {
    a := [2]int.{ 1, 2 }
    k := 5
    op_assign(int, a[..], k, k > 0)
}
test "compound assignment to a local" {
    k := 1
    _ = op_assign_local(int, k)
}
