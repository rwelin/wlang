// std/check: test assertions that show their operands (spec §18.13).
//
// Each macro is a statement that evaluates its operands once each, left to
// right, and traps `assert` with a message that has the operands' source
// text and their values; the trap is located at the invocation. The
// operands' types must be formattable by `fmt`.
//
// Errors: `NotARow` (a failure of `@check.table`).
ast :: import "std/ast"

// Checks that a == b: `@check.eq(sum(xs), 6)`.
pub eq :: fn(a: code, b: code) -> code {
    return #quote {
        left := $(a)
        right := $(b)
        assert(left == right, "check.eq(%, %): % != %", $(ast.text(a)), $(ast.text(b)), left, right)
    }
}

// Checks that a != b: `@check.ne(id(p), id(q))`.
pub ne :: fn(a: code, b: code) -> code {
    return #quote {
        left := $(a)
        right := $(b)
        assert(left != right, "check.ne(%, %): both are %", $(ast.text(a)), $(ast.text(b)), left)
    }
}

// Checks that floats a and b differ by at most tol:
// `@check.near(mean(xs), 2.5, 1e-9)`.
pub near :: fn(a: code, b: code, tol: code) -> code {
    return #quote {
        left := $(a)
        right := $(b)
        tolerance := $(tol)
        diff := left - right
        if diff < 0 { diff = -diff }
        assert(diff <= tolerance, "check.near(%, %, %): % and % differ by more than %",
            $(ast.text(a)), $(ast.text(b)), $(ast.text(tol)), left, right, tolerance)
    }
}

// Checks that some element of the slice or array xs equals x:
// `@check.contains(names, "main")`.
pub contains :: fn(xs: code, x: code) -> code {
    return #quote {
        items := $(xs)
        item := $(x)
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

// A row of `@check.table` is not a literal `.{…}`.
pub NotARow :: error "a row of check.table must be a literal .{…}"

// Calls f once per row: `@check.table(f, .{a1, b1}, .{a2, b2})` is
// `f(a1, b1); f(a2, b2)`, each call located at its row, so a check that
// fails inside f is reported there.
//
// Errors: `NotARow` at a row that is not a literal `.{…}`.
pub table :: fn(f: code, rows: ..code) -> (code, Error(ast.Failure)) {
    calls := ast.list()
    for row in rows {
        if lit := ast.node(row).composite {
            call := ast.with_pos(#quote($(f)($(..lit.elems))), row)
            calls = ast.concat(calls, #quote { $(call) })
        } else {
            return ast.absent(), NotARow, ast.Failure.{ at = row, note = "expected .{…}" }
        }
    }
    return calls, ok
}
