// debug.w: w lex, w dump-ast (debugging) and the --stats of check and parse.

write_stats :: fn(sys: *System, p: *load.Program, names: *intern.Interner, t_load: i64, t_check: i64,
                  units: int, bodies: int) {
    lines := 0
    toks := 0
    nodes := 0
    for i in 0..p.files.n {
        for ch in p.files.items[i].src.bytes {
            if ch == '\n' { lines += 1 }
        }
        toks += p.files.items[i].lexed.toks.n
        nodes += p.files.items[i].parsed.tree.nodes.n
    }
    w := sys.stdout
    _ = fmt.print(w, "files   %\nmodules %\nbytes   %\nlines   %\ntokens  %\nnodes   %\nnames   %\n",
        p.files.n, p.modules.n, p.bytes, lines, toks, nodes, intern.count(names))
    _ = fmt.print(w, "lex     % ms\nparse   % ms\nload    % ms (including reading)\n", p.t_lex / 1000000, p.t_parse / 1000000, t_load / 1000000)
    if p.t_lex + p.t_parse > 0 {
        _ = fmt.print(w, "lex+parse % klines/s, % MB/s\n", cast(i64, lines) * 1000000 / (p.t_lex + p.t_parse),
            cast(i64, p.bytes) * 1000 / (p.t_lex + p.t_parse))
    }
    if t_check > 0 {
        _ = fmt.print(w, "check   % ms (% units, % bodies), % klines/s\n", t_check / 1000000, units, bodies,
            cast(i64, lines) * 1000000 / t_check)
    }
}

// "w1: cannot read PATH: OP: MSG" (exit status 1).
read_failed :: fn(sys: *System, path: string, err: Error, d: fs.Detail) -> int {
    _ = fmt.print(sys.stderr, "w1: cannot read %: ", path)
    _ = fs.show(sys.stderr, err, fs.Detail.{ op = d.op })
    _ = io.write_str(sys.stderr, "\n")
    return 1
}

// w1 lex FILE: one line per token, "LINE:COL KIND [TEXT]"; automatic
// semicolons are marked "(auto)".
dump_tokens :: fn(sys: *System, path: string) -> int {
    a := sys.alloc
    bytes, err, d := fs.read_all(sys.fs, a, path)
    if err != ok { return read_failed(sys, path, err, d) }
    defer mem.free_slice(a, bytes)
    names := intern.init(a)
    defer intern.release(&names)
    src := source.make(path, path, bytes)
    defer source.release(&src, a)
    lx := lex.lex(bytes, &names, a)
    defer lex.release(&lx, a)
    w := sys.stdout
    for i in 1..lx.toks.n {
        t := lx.toks.items[i]
        line, col := source.line_col(&src, a, cast(int, t.pos))
        _ = fmt.print(w, "%:% %", line, col, lex.kind_name(t.kind))
        switch t.kind {
        case .ident: _ = fmt.print(w, " %", intern.name(&names, t.aux))
        case .int_lit: _ = fmt.print(w, " %", lx.ints.items[t.aux])
        case .char_lit: _ = fmt.print(w, " U+%", t.aux)
        case .string_lit: _ = fmt.print(w, " \"%\"", lex.string_value(&lx, cast(u32, i)))
        case .float_lit:
            sp := lx.floats.items[t.aux]
            _ = io.write_str(w, " ")
            _ = io.write(w, bytes[cast(int, sp.start)..cast(int, sp.start + sp.len)])
        case .semi:
            if (t.flags & lex.AUTO) != 0 { _ = io.write_str(w, " (auto)") }
        else:
        }
        _ = io.write_str(w, "\n")
    }
    if lx.err_code != 0 {
        line, col := source.line_col(&src, a, lx.err_off)
        cn: [5]u8
        _ = fmt.print(w, "%:%: ", line, col)
        _ = io.write(w, diag.code_name(lx.err_code, &cn))
        _ = fmt.print(w, " %\n", lx.err_msg)
        return 1
    }
    return 0
}

// w1 dump-ast FILE
dump_tree :: fn(sys: *System, path: string) -> int {
    a := sys.alloc
    bytes, err, d := fs.read_all(sys.fs, a, path)
    if err != ok { return read_failed(sys, path, err, d) }
    defer mem.free_slice(a, bytes)
    ar := mem.arena(a, 65536)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    names := intern.init(a)
    defer intern.release(&names)
    src := source.make(path, path, bytes)
    defer source.release(&src, a)
    lx := lex.lex(bytes, &names, a)
    defer lex.release(&lx, a)
    ds: diag.Diags
    defer diag.release(&ds, a)
    if lx.err_code != 0 {
        diag.add(&ds, a, 0, lx.err_off, lx.err_code, lx.err_msg)
    } else {
        pr := parse.parse(&lx, &names, a, &ma)
        defer parse.release(&pr, a)
        if pr.err_code != 0 {
            diag.add(&ds, a, 0, pr.err_off, pr.err_code, pr.err_msg)
        } else {
            b := str.builder(a)
            ast.dump(&pr.tree, &lx, &names, &b)
            s := str.finish(&b)
            _ = io.write_str(sys.stdout, s)
            str.free(a, s)
            return 0
        }
    }
    one: [1]source.Source
    one[0] = src
    _ = diag.write(&ds, one[..], a, sys.stderr, .human)
    return 1
}
