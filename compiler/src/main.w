// w1 — the self-hosted W compiler: the driver (spec §20.2).
//
//   w1 check [flags] <prog>      load, parse and check the program
//   w1 run [flags] <prog> [args]  check, then run main in the interpreter (ir.md §7)
//   w1 test [flags] <prog>       check, then run the root module's tests
//   w1 build --target=c [-o OUT.c] [--test [--all] | --lib] <prog>
//                                the program as one C89 file (cgen, design.md §13.1)
//   w1 dump-ir [--all] <prog>    the IR of the root module's functions (ir.md §6)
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
check  :: import "check"
proc   :: import "std/proc"
ir     :: import "ir"
lower  :: import "lower"
driver :: import "driver"
ct     :: import "ct"

USAGE :: "usage: w1 <command> [flags] <dir|file.w> [args...]\ncommands: check, run, test, build (spec §20.2); lex, parse, dump-ast, dump-ir (debugging)\n"

Options :: struct {
    cmd:    string
    prog:   string
    format: diag.Format
    lib:    bool
    stats:  bool
    release: bool
    audit_mode: int     // 0: the mode's default, 1: on, 2: off
    std:    string      // --std DIR
    all:    bool        // dump-ir --all
    instrument: bool    // --instrument=zones
    trace_out: string
    summary_out: string
    ct_steps: i64
    args:   []string    // program arguments (w run)
    target: string      // build --target
    out:    string      // build -o
    test_build: bool    // build --test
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
        name == "--profile-summary" || name == "--profile" || name == "--profile-compiler" || name == "--std" ||
        name == "--cc"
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
        } else if name == "--std" {
            o.std = value
        } else if name == "--audit" && value != "on" && value != "off" ||
                  name == "--ct-steps" && !is_number(value) ||
                  name == "--target" && value != "c" && value != "linux-aarch64" && value != "linux-x86_64" ||
                  name == "--instrument" && value != "off" && value != "zones" && value != "functions" {
            _ = fmt.print(sys.stderr, "w1: invalid value '%' for %\n", value, name)
            return 2
        } else if name == "--release" {
            o.release = true
        } else if name == "--audit" {
            o.audit_mode = 2
            if value == "on" { o.audit_mode = 1 }
        } else if name == "--instrument" {
            o.instrument = value == "zones"
        } else if name == "--trace-out" {
            o.trace_out = value
        } else if name == "--profile-summary" {
            o.summary_out = value
        } else if name == "--all" {
            o.all = true
        } else if name == "--ct-steps" {
            o.ct_steps = 0
            for ch in value {
                d := cast(i64, ch) - 48
                if o.ct_steps > (0x7FFF_FFFF_FFFF_FFFF - d) / 10 {
                    o.ct_steps = 0x7FFF_FFFF_FFFF_FFFF
                    break
                }
                o.ct_steps = o.ct_steps * 10 + d
            }
            if o.ct_steps == 0 { o.ct_steps = 1 }
        } else if name == "--target" {
            o.target = value
        } else if name == "-o" {
            o.out = value
        } else if name == "--test" {
            o.test_build = true
        } else if takes_value(name) {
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
    o.args = args[i..]
    if o.cmd == "check" || o.cmd == "run" || o.cmd == "test" || o.cmd == "dump-ir" {
        if o.cmd == "test" { o.lib = true }
        return front(sys, &o, true)
    }
    if o.cmd == "parse" { return front(sys, &o, false) }
    if o.cmd == "lex" { return dump_tokens(sys, o.prog) }
    if o.cmd == "dump-ast" { return dump_tree(sys, o.prog) }
    if o.cmd == "build" {
        if o.target != "c" && o.target != "linux-aarch64" {
            // w1 has no way to run a C compiler (the System cannot spawn processes)
            _ = io.write_str(sys.stderr, "w1: build needs --target=c (w1 writes the C file; compile it with a C89 compiler and -lm) or --target=linux-aarch64 (a static executable)\n")
            return 2
        }
        if o.test_build { o.lib = true }
        return front(sys, &o, true)
    }
    _ = fmt.print(sys.stderr, "w1: unknown command '%'\n%", o.cmd, USAGE)
    return 2
}

// build_option("target") (ct.build.target): the build's target, "" when
// the program is interpreted (run, test, check, dump-ir).
build_target :: fn(o: *Options) -> string {
    if o.cmd == "build" { return o.target }
    return ""
}

// Loads, lexes and parses the program (with `check`: every module reachable
// through imports, and std/core; without: the root module only) and, with
// `check`, checks it.  Returns the exit status.
front :: fn(sys: *System, o: *Options, do_check: bool) -> int {
    a := sys.alloc
    ar := mem.arena(a, 65536)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    root, err := load.find_root(sys.fs, &ma, o.prog)
    if err != ok {
        _ = fmt.print(sys.stderr, "w1: cannot load %: %\n", o.prog, error_message(err))
        return 1
    }
    root.runtime = o.cmd == "build" && o.target == "linux-aarch64"

    names := intern.init(a)
    defer intern.release(&names)
    t0 := time.monotonic_ns(sys.clock)
    prog, lerr, ld := load.load(&root, std_root(sys, o, &ma), do_check, sys.fs, &names, sys.clock, a, &ma)
    defer load.release(&prog, a)
    if lerr != ok {
        _ = fmt.print(sys.stderr, "w1: cannot read %: ", ld.file)
        _ = fs.show(sys.stderr, lerr, ld.fs)
        _ = io.write_str(sys.stderr, "\n")
        return 1
    }
    t1 := time.monotonic_ns(sys.clock)
    ds: diag.Diags
    defer diag.release(&ds, a)
    for fi in 0..prog.files.n {
        f := &prog.files.items[fi]
        if f.lexed.err_code != 0 {
            diag.add(&ds, a, fi, f.lexed.err_off, f.lexed.err_code, f.lexed.err_msg)
        } else if f.parsed.err_code != 0 {
            diag.add(&ds, a, fi, f.parsed.err_off, f.parsed.err_code, f.parsed.err_msg)
        }
    }
    // diag.report.syntax_first: with any lexical or syntax error, nothing else
    t_check: i64 = 0
    n_units := 0
    n_bodies := 0
    if do_check && diag.count(&ds) == 0 && !syntactic_laters(&prog, &ds, a, &ma) {
        tc := time.monotonic_ns(sys.clock)
        cte := ct.init(a, sys)
        c := check.check(&prog, &names, &ds, check.Options.{ lib = o.lib, all_tests = o.all,
            audits = o.audit_mode == 1 || o.audit_mode == 0 && !o.release, clock = sys.clock,
            ct = ct.hooks(&cte), ct_steps = o.ct_steps, instrument = o.instrument,
            target = build_target(o) }, a, &ma)
        n_evals := cte.evals
        ct.release(&cte)
        t_check = time.monotonic_ns(sys.clock) - tc
        n_units = c.n_units
        n_bodies = c.n_bodies
        if o.stats {
            _ = fmt.print(sys.stdout, "check: declarations % ms, bodies % ms, purity/contracts/main % ms\n",
                c.times.decls / 1000000, c.times.bodies / 1000000, c.times.rest / 1000000)
            n_inst := 0
            for i in 1..c.insts.n {
                if c.insts.items[i].fn_ >= 0 { n_inst += 1 }
            }
            _ = fmt.print(sys.stdout, "check: % instantiations, % compile-time evaluations\n", n_inst, n_evals)
        }
        if diag.count(&ds) == 0 && o.cmd != "check" {
            status := backend(sys, o, &prog, &c)
            check.release(&c)
            return status
        }
        check.release(&c)
    }
    if o.stats { write_stats(sys, &prog, &names, t1 - t0, t_check, n_units, n_bodies) }
    if diag.count(&ds) > 0 {
        srcs := vec.make(source.Source, a, prog.files.n)
        defer vec.free_slice(a, srcs)
        for i in 0..prog.files.n { srcs[i] = prog.files.items[i].src }
        _ = diag.write(&ds, srcs, a, sys.stderr, o.format)
        return 1
    }
    return 0
}

// run, test and dump-ir on a checked program without errors.
backend :: fn(sys: *System, o: *Options, prog: *load.Program, c: *check.Checker) -> int {
    audits := o.audit_mode == 1 || o.audit_mode == 0 && !o.release
    dopt := driver.Options.{ audits = audits, instrument = o.instrument, trace_out = o.trace_out,
        summary_out = o.summary_out, args = o.args, all = o.all, stats = o.stats, out = o.out,
        tests = o.test_build, lib = o.lib && !o.test_build, prog = o.prog, target = o.target }
    if o.cmd == "dump-ir" { return driver.dump_ir(sys, prog, c, &dopt) }
    if o.cmd == "run" { return driver.run(sys, prog, c, &dopt) }
    if o.cmd == "build" { return driver.build(sys, prog, c, &dopt) }
    return driver.run_tests(sys, prog, c, &dopt)
}

// The std root (§20.2): --std DIR, else $W_STD, else <dir of argv0>/../../std
// (the compiler's build directory is compiler/build).
std_root :: fn(sys: *System, o: *Options, ma: *Allocator) -> string {
    if len(o.std) > 0 { return o.std }
    if e := proc.env(sys.process, "W_STD") {
        if len(e) > 0 { return e }
    }
    d, _ := load.split_path(sys.args[0])
    return load.join(ma, d, "../../std")
}

// v0.later.syntactic: if some file contains a [later] construct recognised
// from the syntax alone, E0001 at every one of them and nothing else.
// Returns whether there was one.
syntactic_laters :: fn(p: *load.Program, ds: *diag.Diags, a: *Allocator, ma: *Allocator) -> bool {
    any_ := false
    for fi in 0..p.files.n {
        f := &p.files.items[fi]
        for j in 0..f.parsed.later.n {
            l := f.parsed.later.items[j]
            if l.checked { continue }
            any_ = true
            b := str.builder(ma)
            _ = str.append(&b, l.what)
            _ = str.append(&b, " by this v0 implementation")
            diag.add(ds, a, fi, cast(int, f.lexed.toks.items[l.tok].pos), 1, str.finish(&b))
        }
    }
    return any_
}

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
