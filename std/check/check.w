// std/check — test assertions that show their operands (spec §18.13,
// std.macro.check): statement macros whose trap message has the source
// text of the operands and their values.
ast :: import "std/ast"

// @check.eq(a, b): a == b.
pub eq :: fn(a: code, b: code) -> code {
    return #quote {
        left := $(a)
        right := $(b)
        assert(left == right, "check.eq(%, %): % != %", $(ast.text(a)), $(ast.text(b)), left, right)
    }
}

// @check.ne(a, b): a != b.
pub ne :: fn(a: code, b: code) -> code {
    return #quote {
        left := $(a)
        right := $(b)
        assert(left != right, "check.ne(%, %): both are %", $(ast.text(a)), $(ast.text(b)), left)
    }
}

// @check.near(a, b, tol): abs(a - b) <= tol (floats).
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

// @check.contains(xs, x): some element of the slice or array xs equals x.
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

pub NotARow :: error "a row of check.table must be a literal .{…}"

// @check.table(f, .{a1, b1}, .{a2, b2}, …): f(a1, b1); f(a2, b2); … with
// each call located at its row.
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
