// expand.w: w1 expand (each macro expansion in canonical form) and
// --trace-ct (one line per compile-time evaluation).

// ---- w1 expand [--at [PATH:]L:C] [--depth N] PROG --------------------------------------------------

// Writes the expansions of the checked program c to stdout in expansion
// order, each nested one under the one whose code contains it:
//
//   @gen at t.w:12:1 (K=2):
//     check_@2 :: fn(x: int) { assert(x > 0) }
//     #insert at t.w:14:5:
//       ...
//
// An item of the result per line, in the canonical text (code.ast.format),
// a hidden declaration's name as NAME@K.  --at selects the expansions of
// the invocation at that position and the ones nested in them; --depth N
// shows N levels.
write_expansions :: fn(sys: *System, c: *check.Checker, o: *Options) -> int {
    n := c.exps.n
    // the expansions nested in each (in expansion order): kids[first[i]..]
    // linked by next
    first := vec.make(int, sys.alloc, n)
    last := vec.make(int, sys.alloc, n)
    next := vec.make(int, sys.alloc, n)
    defer {
        vec.free_slice(sys.alloc, first)
        vec.free_slice(sys.alloc, last)
        vec.free_slice(sys.alloc, next)
    }
    for i in 0..n {
        first[i] = -1
        next[i] = -1
        p := c.exps.items[i].parent
        if p < 0 { continue }
        if first[p] < 0 { first[p] = i } else { next[last[p]] = i }
        last[p] = i
    }
    found := false
    for i in 0..n {
        x := c.exps.items[i]
        top := false
        if o.at != "" {
            top = at_matches(c, x, o.at, sys.alloc)
        } else {
            top = x.parent < 0 && !c.prog.modules.items[c.prog.files.items[x.file].module].std
        }
        if !top { continue }
        found = true
        write_tree(sys, c, o, i, 0, first, next)
    }
    if !found && o.at != "" {
        _ = fmt.print(sys.stderr, "w1: no expansion at %\n", o.at)
        return 1
    }
    return 0
}

// Writes expansion i at level lv (0: top) and the ones nested in it.
write_tree :: fn(sys: *System, c: *check.Checker, o: *Options, i: int, lv: int, first: []int, next: []int) {
    if o.depth > 0 && lv >= o.depth { return }
    b := str.builder(sys.alloc)
    write_one(c, i, lv, &b, sys.alloc)
    _ = io.write_str(sys.stdout, str.finish(&b))
    str.builder_release(&b)
    k := first[i]
    while k >= 0 {
        write_tree(sys, c, o, k, lv + 1, first, next)
        k = next[k]
    }
}

// Whether the invocation of x is at position at: "L:C" or "PATH:L:C",
// PATH a file's display path or its suffix after a '/'.
at_matches :: fn(c: *check.Checker, x: check.Exp, at: string, a: *Allocator) -> bool {
    b := str.builder(a)
    defer str.builder_release(&b)
    check.write_exp_pos(c, x, &b)
    p := str.finish(&b)
    if p == at { return true }
    if len(at) >= len(p) { return false }
    tail := p[len(p) - len(at)..]
    return tail == at && (p[len(p) - len(at) - 1] == '/' || p[len(p) - len(at) - 1] == ':' && is_lc(at))
}

// Whether at is "L:C" (no path).
is_lc :: fn(at: string) -> bool {
    colons := 0
    for ch in at {
        if ch == ':' { colons += 1 } else if ch < '0' || ch > '9' { return false }
    }
    return colons == 1
}

// Writes expansion i, indented by ind levels.
write_one :: fn(c: *check.Checker, i: int, ind: int, b: *str.Builder, a: *Allocator) {
    x := c.exps.items[i]
    indent(b, ind)
    check.write_exp(c, i, b)
    k := check.exp_k(c, i)
    if k != "" {
        _ = str.append(b, " (K=")
        _ = str.append(b, k)
        _ = str.append(b, ")")
    }
    _ = str.append(b, ":\n")
    tr := syn.file_tree(c.prog, x.file)
    rn := check.renamer(c)
    if x.root == 0 {
        indent(b, ind + 1)
        _ = str.append(b, "(nothing)\n")
    } else if x.list {
        for it in ast.list_items(tr.t, x.root) {
            indent(b, ind + 1)
            _, _ = syn.write_node_as(a, c.names, &c.tt, tr, it, b, rn, 0)
            _ = str.append(b, "\n")
        }
    } else {
        indent(b, ind + 1)
        _, _ = syn.write_node_as(a, c.names, &c.tt, tr, x.root, b, rn, 0)
        _ = str.append(b, "\n")
    }
}

indent :: fn(b: *str.Builder, n: int) {
    for _ in 0..n { _ = str.append(b, "  ") }
}

// ---- --trace-ct --------------------------------------------------------------------------------------

Tracer :: struct {
    sys:   *System
    depth: int      // evaluations running
}

trace_events :: fn(t: *Tracer) -> ct.Events {
    return ct.Events.{ ctx = to_any(t), begin = trace_begin, end = trace_end }
}

trace_begin :: fn(ctx: any, c: *check.Checker, q: *check.CtQuery) {
    from_any(Tracer, ctx).depth += 1
}

// One line per run of an evaluation, when it ends, to stderr:
//
//   ct: @gen t.w:5:1: ok, 1203 steps
//   ct:   expr t.w:2:20: ok, 3 steps          (ran within the next less indented)
//   ct: expr t.w:9:14 (run 2): ok, 40 steps   (again, after checking a body it needed)
trace_end :: fn(ctx: any, c: *check.Checker, q: *check.CtQuery, st: check.CtStatus, steps: i64) {
    t := from_any(Tracer, ctx)
    t.depth -= 1
    b := str.builder(t.sys.alloc)
    defer str.builder_release(&b)
    _ = str.append(&b, "ct: ")
    for _ in 0..t.depth { _ = str.append(&b, "  ") }
    check.write_ct_query(c, q, &b)
    if q.round > 0 {
        _ = str.append(&b, " (run ")
        _ = str.append_int(&b, cast(i64, q.round + 1))
        _ = str.append(&b, ")")
    }
    _ = str.append(&b, ": ")
    switch st {
    case .ok: _ = str.append(&b, "ok")
    case .trap: _ = str.append(&b, "trap")
    case .steps: _ = str.append(&b, "step limit")
    case .need:
        _ = str.append(&b, "needs the body of ")
        _ = str.append(&b, check.fn_name(c, q.need))
        _ = str.append(&b, " checked first")
    case .foreign: _ = str.append(&b, "calls a #foreign function")
    case .whole: _ = str.append(&b, "needs the whole program")
    case .refs: _ = str.append(&b, "the value has references")
    case .incomplete: _ = str.append(&b, "needs an incomplete type")
    else: _ = str.append(&b, "failed")
    }
    _ = str.append(&b, ", ")
    _ = str.append_int(&b, steps)
    if steps == 1 { _ = str.append(&b, " step\n") } else { _ = str.append(&b, " steps\n") }
    _ = io.write_str(t.sys.stderr, str.finish(&b))
}
