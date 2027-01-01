// std/check: test assertions that show their operands (spec §18.13).
//
// Each macro is a statement that evaluates its operands once each, left to
// right, and traps `assert` with a message that has the operands' source
// text and their values; the trap is located at the invocation. The
// operands' types must be formattable by `fmt`.
//
// Errors: `NotARow` (a failure of `@check.table`).
ast :: import "std/ast"

// Is e an untyped literal: an integer, float or character literal, or a
// unary `-` or `~` or parentheses of one?  Such an operand takes the type
// of the other operand (`@check.eq(x, 1)` with `x: u8`).
untyped :: fn(e: code) -> bool {
    n := ast.node(e)
    if n.int_lit != none || n.float_lit != none || n.char_lit != none { return true }
    if p := n.paren { return untyped(p) }
    if u := n.unary { return (u.op == .neg || u.op == .bit_not) && untyped(u.operand) }
    return false
}

// The declarations `left := a` and `right := b`, an untyped literal
// declared with the other operand's type.
operands :: fn(a: code, b: code) -> code {
    if untyped(b) && !untyped(a) {
        return #quote {
            left := $(a)
            right : type_of(left) = $(b)
        }
    }
    if untyped(a) && !untyped(b) {
        // a literal has no effects: declaring it second is not observable
        return #quote {
            right := $(b)
            left : type_of(right) = $(a)
        }
    }
    return #quote {
        left := $(a)
        right := $(b)
    }
}

// Checks that a == b: `@check.eq(sum(xs), 6)`.
pub eq :: fn(a: code, b: code) -> code {
    return #quote {
        $(operands(a, b))
        assert(left == right, "check.eq(%, %): % != %", $(ast.text(a)), $(ast.text(b)), left, right)
    }
}

// Checks that a != b: `@check.ne(id(p), id(q))`.
pub ne :: fn(a: code, b: code) -> code {
    return #quote {
        $(operands(a, b))
        assert(left != right, "check.ne(%, %): both are %", $(ast.text(a)), $(ast.text(b)), left)
    }
}

// Checks that floats a and b differ by at most tol:
// `@check.near(mean(xs), 2.5, 1e-9)`.
pub near :: fn(a: code, b: code, tol: code) -> code {
    t := #quote { tolerance := $(tol) }
    if untyped(tol) { t = #quote { tolerance : type_of(left) = $(tol) } }
    return #quote {
        $(operands(a, b))
        $(t)
        diff := left - right
        if diff < 0 { diff = -diff }
        assert(diff <= tolerance, "check.near(%, %, %): % and % differ by more than %",
            $(ast.text(a)), $(ast.text(b)), $(ast.text(tol)), left, right, tolerance)
    }
}

// Checks that some element of the slice or array xs equals x:
// `@check.contains(names, "main")`.
pub contains :: fn(xs: code, x: code) -> code {
    it := #quote { item := $(x) }
    if untyped(x) { it = #quote { item : type_of(items[0]) = $(x) } }
    return #quote {
        items := $(xs)
        $(it)
        found := false
        for e in items {
            if e == item {
                found = true
                break
            }
        }
        assert(found, "check.contains(%, %): % not found", $(ast.text(xs)), $(ast.text(x)), item)
    }
}

// Checks that the optional x is none: `@check.is_none(find(xs, 9))`.
// (`none` is a keyword, so the macro cannot be named `check.none`.)
pub is_none :: fn(x: code) -> code {
    return #quote {
        opt := $(x)
        if v := opt { assert(opt == none, "check.is_none(%): has value %", $(ast.text(x)), v) }
    }
}

// Checks that the optional x has a value: `@check.is_some(env(p, "HOME"))`.
pub is_some :: fn(x: code) -> code {
    return #quote {
        opt := $(x)
        assert(opt != none, "check.is_some(%): is none", $(ast.text(x)))
    }
}

// A row of `@check.table` is not a literal `.{…}` without a type and
// without element names.
pub NotARow :: error "a row of check.table must be a literal .{…}"

// Calls f once per row: `@check.table(f, .{a1, b1}, .{a2, b2})` is
// `f(a1, b1); f(a2, b2)`, each call located at its row, so a check that
// fails inside f is reported there. When f is a call, its arguments come
// before every row's: `@check.table(expect(sys.alloc), .{4, "IV"})` is
// `expect(sys.alloc, 4, "IV")` (so a function value that a call returns
// cannot be the f of a table).
//
// Errors: `NotARow` at a row that is not a literal `.{…}` (without a
// type and without element names).
pub table :: fn(f: code, rows: ..code) -> (code, Error(ast.Failure)) {
    callee := f
    fixture := ast.list()
    if c := ast.node(f).call {
        callee = c.callee
        fixture = c.args
    }
    calls := ast.list()
    for row in rows {
        if lit := ast.node(row).composite {
            if ast.category(lit.type) != .absent { return ast.absent(), NotARow, ast.Failure.{ at = row, note = "expected .{…} without a type" } }
            for i in 0..ast.count(lit.elems) {
                if ast.node(ast.at(lit.elems, i)).field_init != none {
                    return ast.absent(), NotARow, ast.Failure.{ at = row, note = "expected .{…} without element names" }
                }
            }
            call := ast.with_pos(#quote($(callee)($(..ast.concat(fixture, lit.elems)))), row)
            calls = ast.concat(calls, #quote { $(call) })
        } else {
            return ast.absent(), NotARow, ast.Failure.{ at = row, note = "expected .{…}" }
        }
    }
    return calls, ok
}
