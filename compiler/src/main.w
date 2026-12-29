// w1 — the self-hosted W compiler: the driver (spec §20.2).
//
//   w1 check [flags] <prog>      load, parse and check the program
//   w1 run|test|build …          (not yet implemented in milestone 6a)
//   w1 lex <file.w>              token dump (debugging)
//   w1 parse [--stats] <prog>    lex and parse only (benchmarks, tests)
//   w1 dump-ast <file.w>         the syntax tree as an s-expression
//
// The driver owns every capability; each phase receives only what it needs
// (an allocator, the source bytes, a writer).  See compiler/README.md.
fmt    :: import "std/fmt"
io     :: import "std/io"
fs     :: import "std/fs"
mem    :: import "std/mem"
str    :: import "std/str"
time   :: import "std/time"
vec    :: import "vec"
intern :: import "intern"
source :: import "source"
diag   :: import "diag"
lex    :: import "lex"
ast    :: import "ast"
parse  :: import "parse"
load   :: import "load"

USAGE :: "usage: w1 <command> [flags] <dir|file.w> [args...]\ncommands: check, run, test, build (spec §20.2); lex, parse, dump-ast (debugging)\n"

Options :: struct {
    cmd:    string
    prog:   string
    format: diag.Format
    lib:    bool
    stats:  bool
}

starts_with :: fn(s: string, p: string) -> bool {
    return len(s) >= len(p) && s[..len(p)] == p
}

is_number :: fn(s: string) -> bool {
    if len(s) == 0 { return false }
    for i in 0..len(s) {
        if s[i] < '0' || s[i] > '9' { return false }
    }
    return true
}

// Flags with a value (build.driver.flags), which may also be written
// `--name value`.
takes_value :: fn(name: string) -> bool {
    return name == "--diag-format" || name == "--audit" || name == "--ct-steps" ||
        name == "--target" || name == "-o" || name == "--instrument" || name == "--trace-out" ||
        name == "--profile-summary" || name == "--profile" || name == "--profile-compiler"
}

main :: fn(sys: *System) -> int {
    args := sys.args
    if len(args) < 2 {
        _ = io.write_str(sys.stderr, USAGE)
        return 2
    }
    o := Options.{ cmd = args[1] }
    i := 2
    while i < len(args) && starts_with(args[i], "-") {
        a := args[i]
        name := a
        value := ""
        has_value := false
        for k in 0..len(a) {
            if a[k] == '=' {
                name = a[..k]
                value = a[k + 1..]
                has_value = true
                break
            }
        }
        if !has_value && takes_value(name) {
            if i + 1 >= len(args) {
                _ = fmt.print(sys.stderr, "w1: flag % needs a value\n", name)
                return 2
            }
            i += 1
            value = args[i]
        }
        if !takes_value(name) && has_value {
            _ = fmt.print(sys.stderr, "w1: flag % takes no value\n", name)
            return 2
        }
        if name == "--diag-format" {
            if value == "codes" {
                o.format = .codes
            } else if value == "human" {
                o.format = .human
            } else {
                _ = fmt.print(sys.stderr, "w1: unknown diagnostic format '%'\n", value)
                return 2
            }
        } else if name == "--lib" {
            o.lib = true
        } else if name == "--stats" {
            o.stats = true
        } else if name == "--audit" && value != "on" && value != "off" ||
                  name == "--ct-steps" && !is_number(value) ||
                  name == "--target" && value != "c" && value != "linux-aarch64" && value != "linux-x86_64" ||
                  name == "--instrument" && value != "off" && value != "zones" && value != "functions" {
            _ = fmt.print(sys.stderr, "w1: invalid value '%' for %\n", value, name)
            return 2
        } else if takes_value(name) || name == "--release" || name == "--all" || name == "--test" {
            // accepted; not used by the commands of this milestone
        } else {
            _ = fmt.print(sys.stderr, "w1: unknown flag %\n", a)
            return 2
        }
        i += 1
    }
    if i >= len(args) {
        _ = io.write_str(sys.stderr, USAGE)
        return 2
    }
    o.prog = args[i]
    if o.cmd == "check" { return front(sys, &o, true) }
    if o.cmd == "parse" { return front(sys, &o, false) }
    if o.cmd == "lex" { return dump_tokens(sys, o.prog) }
    if o.cmd == "dump-ast" { return dump_tree(sys, o.prog) }
    if o.cmd == "run" || o.cmd == "test" || o.cmd == "build" {
        _ = fmt.print(sys.stderr, "w1: '%' is not implemented yet (milestone 6a: only 'check')\n", o.cmd)
        return 2
    }
    _ = fmt.print(sys.stderr, "w1: unknown command '%'\n%", o.cmd, USAGE)
    return 2
}

// One file of the program after the front end.
Unit :: struct {
    lexed:  lex.Lexed
    parsed: parse.Parsed
    ok:     bool        // lexed and parsed without error
}

// Loads, lexes and parses the root module; with `check`, also reports the
// errors of the later phases that milestone 6a implements.  Returns the
// exit status.
front :: fn(sys: *System, o: *Options, check: bool) -> int {
    a := sys.alloc
    ar := mem.arena(a, 65536)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    root, err := load.find_root(sys.fs, &ma, o.prog)
    if err != ok {
        _ = fmt.print(sys.stderr, "w1: cannot load %: %\n", o.prog, error_message(err))
        return 1
    }
    names := intern.init(a)
    defer intern.release(&names)
    srcs: vec.Vec(source.Source)
    units: vec.Vec(Unit)
    defer free_units(a, &srcs, &units)
    ds: diag.Diags
    defer diag.release(&ds, a)
    t0 := time.monotonic_ns(sys.clock)
    t_lex: i64 = 0
    t_parse: i64 = 0
    total_bytes := 0
    for fi in 0..root.files.n {
        f := root.files.items[fi]
        bytes, rerr := fs.read_all(sys.fs, a, f.path)
        if rerr != ok {
            _ = fmt.print(sys.stderr, "w1: cannot read %: %\n", f.path, error_message(rerr))
            return 1
        }
        total_bytes += len(bytes)
        vec.push(&srcs, a, source.make(f.path, f.display, bytes))
        ta := time.monotonic_ns(sys.clock)
        lx := lex.lex(bytes, &names, a)
        tb := time.monotonic_ns(sys.clock)
        t_lex += tb - ta
        u := Unit.{ lexed = lx }
        if lx.err_code != 0 {
            diag.add(&ds, a, fi, lx.err_off, lx.err_code, lx.err_msg)
        } else {
            u.parsed = parse.parse(&u.lexed, &names, a, &ma)
            t_parse += time.monotonic_ns(sys.clock) - tb
            if u.parsed.err_code != 0 {
                diag.add(&ds, a, fi, u.parsed.err_off, u.parsed.err_code, u.parsed.err_msg)
            } else {
                u.ok = true
            }
        }
        vec.push(&units, a, u)
    }
    t1 := time.monotonic_ns(sys.clock)
    // diag.report.syntax_first: with any lexical or syntax error, nothing else
    if check && diag.count(&ds) == 0 { later_checks(o, &root, &names, &units, &ds, a, &ma) }
    if o.stats { write_stats(sys, &srcs, &units, &names, total_bytes, t_lex, t_parse, t1 - t0) }
    if diag.count(&ds) > 0 {
        _ = diag.write(&ds, vec.view(&srcs), a, sys.stderr, o.format)
        return 1
    }
    return 0
}

free_units :: fn(a: *Allocator, srcs: *vec.Vec(source.Source), units: *vec.Vec(Unit)) {
    for i in 0..units.n {
        u := &units.items[i]
        lex.release(&u.lexed, a)
        parse.release(&u.parsed, a)
    }
    for i in 0..srcs.n {
        s := &srcs.items[i]
        source.release(s, a)
        mem.free_slice(a, s.bytes)
    }
    vec.free(units, a)
    vec.free(srcs, a)
}

// The checks after parsing that milestone 6a performs: [later] constructs
// found by the parser (E0001) and a missing `main` (E0002).  The checker
// of milestone 6b replaces this.
later_checks :: fn(o: *Options, root: *load.Root, names: *intern.Interner, units: *vec.Vec(Unit),
                   ds: *diag.Diags, a: *Allocator, ma: *Allocator) {
    main_id := intern.intern_string(names, "main")
    has_main := false
    syntactic := 0
    for fi in 0..units.n {
        u := &units.items[fi]
        for j in 0..u.parsed.later.n {
            if !u.parsed.later.items[j].checked { syntactic += 1 }
        }
    }
    for fi in 0..units.n {
        u := &units.items[fi]
        for j in 0..u.parsed.later.n {
            l := u.parsed.later.items[j]
            // v0.later.syntactic: with a syntactic [later] construct, only those
            if syntactic > 0 && l.checked { continue }
            b := str.builder(ma)
            _ = str.append(&b, l.what)
            _ = str.append(&b, " are not supported by this v0 implementation")
            diag.add(ds, a, fi, cast(int, u.lexed.toks.items[l.tok].pos), 1, str.finish(&b))
        }
        t := &u.parsed.tree
        decls := t.nodes.items[t.root].a
        for d in ast.list_items(t, decls) {
            node := t.nodes.items[d]
            if node.kind == .const_decl && u.lexed.toks.items[node.tok].aux == main_id { has_main = true }
        }
    }
    if !has_main && !o.lib && syntactic == 0 {
        diag.add(ds, a, 0, 0, 2, "the program has no 'main :: fn(sys: *System) -> int'")
    }
}

write_stats :: fn(sys: *System, srcs: *vec.Vec(source.Source), units: *vec.Vec(Unit), names: *intern.Interner,
                  bytes: int, t_lex: i64, t_parse: i64, t_total: i64) {
    lines := 0
    toks := 0
    nodes := 0
    for i in 0..srcs.n {
        for c in srcs.items[i].bytes {
            if c == '\n' { lines += 1 }
        }
        toks += units.items[i].lexed.toks.n
        nodes += units.items[i].parsed.tree.nodes.n
    }
    w := sys.stdout
    _ = fmt.print(w, "bytes   %\nlines   %\ntokens  %\nnodes   %\nnames   %\n", bytes, lines, toks, nodes, intern.count(names))
    _ = fmt.print(w, "lex     % ms\nparse   % ms\ntotal   % ms (including reading)\n", t_lex / 1000000, t_parse / 1000000, t_total / 1000000)
    if t_lex + t_parse > 0 {
        _ = fmt.print(w, "lex+parse % klines/s, % MB/s\n", cast(i64, lines) * 1000000 / (t_lex + t_parse),
            cast(i64, bytes) * 1000 / (t_lex + t_parse))
    }
}

// w1 lex FILE: one line per token, "LINE:COL KIND [TEXT]"; automatic
// semicolons are marked "(auto)".
dump_tokens :: fn(sys: *System, path: string) -> int {
    a := sys.alloc
    bytes, err := fs.read_all(sys.fs, a, path)
    if err != ok {
        _ = fmt.print(sys.stderr, "w1: cannot read %: %\n", path, error_message(err))
        return 1
    }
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
    bytes, err := fs.read_all(sys.fs, a, path)
    if err != ok {
        _ = fmt.print(sys.stderr, "w1: cannot read %: %\n", path, error_message(err))
        return 1
    }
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
