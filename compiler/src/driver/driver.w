// driver: the driver commands (spec §20.2) on parsed arguments (main.w
// parses them): loading, checking and the back end of each command.
//
// driver.w  Options, the front end (load, parse, check) and the dispatch
// run.w     w run, w test and w dump-ir (the interpreter, ir.md §6, §7)
// build.w   w build (the C and native targets)
// debug.w   w lex, w dump-ast and --stats
// expand.w  w1 expand and --trace-ct
//
// The driver owns every capability; each phase receives only what it
// needs (an allocator, the source bytes, a writer).  See compiler/README.md.
fmt    :: import "std/fmt"
str    :: import "std/str"
io     :: import "std/io"
mem    :: import "std/mem"
fs     :: import "std/fs"
time   :: import "std/time"
proc   :: import "std/proc"
report :: import "std/rt/report"
vec    :: import "vec"
intern :: import "intern"
source :: import "source"
diag   :: import "diag"
lex    :: import "lex"
ast    :: import "ast"
parse  :: import "parse"
load   :: import "load"
check  :: import "check"
ir     :: import "ir"
lower  :: import "lower"
ct     :: import "ct"
interp :: import "interp"
cgen   :: import "cgen"
native :: import "native"
bk     :: import "backend"

// A command and its flags (build.driver.flags).
pub Options :: struct {
    pub cmd:     string     // check, run, test, build, dump-ir, lex, parse, dump-ast
    pub prog:    string     // the program path (build: the default output name)
    pub args:    []string   // program arguments (w run: prog and what follows)
    pub format:  diag.Format
    pub lib:     bool       // --lib (w test: always)
    pub stats:   bool       // --stats
    pub release: bool
    pub audit_mode: int     // --audit: 0 the mode's default, 1 on, 2 off
    pub std:     string     // --std DIR
    pub all:     bool       // --all (dump-ir, build --test)
    pub instrument: string  // --instrument (build_option("instrument"); "" is "off")
    pub trace_off: bool     // --error-trace=off (err.trace.off)
    pub trace_out:   string
    pub summary_out: string
    pub ct_steps: i64       // --ct-steps (0: the default)
    pub lint:    check.LintMode     // --lint
    pub lint_add: string    // --lint-add=EXPR ("": none)
    pub target:  string     // build --target: c or linux-aarch64 (c when exe)
    pub exe:     bool       // build without --target: C, then an executable by cc
    pub cc:      string     // build --cc: the C compiler (default $CC, else cc)
    pub out:     string     // build -o
    pub test_build: bool    // build --test
    pub trace_ct: bool      // --trace-ct
    pub at:      string     // expand --at
    pub depth:   int        // expand --depth (0: all)
    pub lint_trace: string  // --lint-trace=NAME
    pub explain: bool       // --explain-expansion
    pub def_check: bool     // check --def-check=report
}

// Runs command o.cmd (a valid command with valid flags); the exit status.
pub command :: fn(sys: *System, o: *Options) -> int {
    if o.cmd == "lex" { return dump_tokens(sys, o.prog) }
    if o.cmd == "dump-ast" { return dump_tree(sys, o.prog) }
    if o.cmd == "test" || o.cmd == "build" && o.test_build || o.cmd == "expand" { o.lib = true }
    return front(sys, o, o.cmd != "parse")
}

// Whether audits are checked (--audit, else on unless --release).
audits :: fn(o: *Options) -> bool { return o.audit_mode == 1 || o.audit_mode == 0 && !o.release }

// build_option("instrument") (ct.build.option): "off" for w check.
instrument_option :: fn(o: *Options) -> string {
    if o.cmd == "check" || o.instrument == "" { return "off" }
    return o.instrument
}

// Whether instrumentation is recorded (instr.flag.instrument).
pub instrumented :: fn(o: *Options) -> bool { return instrument_option(o) != "off" }

// build_option("target") (ct.build.target): the build's target, "" when
// the program is interpreted (run, test, check, dump-ir without --target).
build_target :: fn(o: *Options) -> string {
    if o.cmd == "build" || o.cmd == "dump-ir" { return o.target }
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
        // build.driver.prog: not a .w file or a directory with one
        _ = fmt.print(sys.stderr, "w1: cannot load %: %\n", o.prog, error_message(err))
        return 2
    }
    root.runtime = o.cmd == "build" || o.cmd == "dump-ir" && o.target != ""   // dump-ir --target: as built
    if do_check { root.lint_add = o.lint_add }

    names := intern.init(a)
    defer intern.release(&names)
    t0 := time.monotonic_ns(sys.clock)
    std := std_root(sys, o, &ma)
    if do_check && !fs.exists(sys.fs, load.join(&ma, std, "core")) {
        _ = fmt.print(sys.stderr, "w1: cannot find the standard library (looked in %); use --std DIR or set W_STD\n", std)
        return 2
    }
    prog, lerr, ld := load.load(&root, std, do_check, sys.fs, &names, sys.clock, a, &ma)
    defer load.release(&prog, a)
    if lerr != ok {
        _ = fmt.print(sys.stderr, "w1: cannot read %: ", ld.file)
        _ = fs.show(sys.stderr, lerr, ld.fs)
        _ = io.write_str(sys.stderr, "\n")
        // a file of the root module that cannot be read: build.driver.prog
        if prog.files.n < root.files.n { return 2 }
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
        tr := Tracer.{ sys = sys }
        if o.trace_ct { cte.events = trace_events(&tr) }
        c := check.check(&prog, &names, &ds, check.Options.{ lib = o.lib, all_tests = o.all,
            audits = audits(o), clock = sys.clock,
            ct = ct.hooks(&cte), ct_steps = o.ct_steps, instrument = instrument_option(o), lint = o.lint, trace_off = o.trace_off,
            target = build_target(o), explain = o.explain, lint_trace = o.lint_trace, lint_out = sys.stderr,
            def_check = o.def_check }, a, &ma)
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
            if o.def_check {
                _ = fmt.print(sys.stdout, "check: definition checks % us (% generics, % reports)\n", c.def_ns / 1000,
                    c.n_defs, c.defreps.n)
            }
        }
        if o.def_check { write_def_reports(sys, &prog, &c) }
        if o.cmd == "expand" {
            status := write_expansions(sys, &c, o)
            check.release(&c)
            if diag.total(&ds) > 0 { write_diags(sys, o, &prog, &ds) }
            if diag.count(&ds) > 0 { return 1 }
            return status
        }
        if diag.count(&ds) == 0 && o.cmd != "check" {
            // lint warnings come before the program's output (diag.lint.status)
            if diag.total(&ds) > 0 { write_diags(sys, o, &prog, &ds) }
            status := backend(sys, o, &prog, &c)
            check.release(&c)
            return status
        }
        check.release(&c)
    }
    if o.stats { write_stats(sys, &prog, &names, t1 - t0, t_check, n_units, n_bodies) }
    if diag.total(&ds) > 0 { write_diags(sys, o, &prog, &ds) }
    if diag.count(&ds) > 0 { return 1 }
    return 0
}

// The reports of --def-check=report, to stdout: one line each,
// `path:line:col: Ecode: generic: pending={…}: expected-pending={…}: message`
// (the message's later lines indented).
write_def_reports :: fn(sys: *System, prog: *load.Program, c: *check.Checker) {
    w := sys.stdout
    for r in vec.view(&c.defreps) {
        l := 0
        col := 0
        path := "?"
        if r.file >= 0 {
            s := &prog.files.items[r.file].src
            l, col = source.line_col(s, sys.alloc, r.off)
            path = s.display
        }
        _ = fmt.print(w, "%:%:%: E", path, l, col)
        if r.code < 1000 { _ = io.write_str(w, "0") }
        if r.code < 100 { _ = io.write_str(w, "0") }
        if r.code < 10 { _ = io.write_str(w, "0") }
        _ = fmt.print(w, "%: ", r.code)
        t := r.text
        k := 0
        for i in 0..len(t) {
            if t[i] == '\n' {
                _ = io.write_str(w, t[k..i])
                _ = io.write_str(w, " | ")
                k = i + 1
            }
        }
        _ = io.write_str(w, t[k..])
        _ = io.write_str(w, "\n")
    }
}

// Writes the diagnostics to stderr.
write_diags :: fn(sys: *System, o: *Options, prog: *load.Program, ds: *diag.Diags) {
    a := sys.alloc
    srcs := vec.make(source.Source, a, prog.files.n)
    defer vec.free_slice(a, srcs)
    for i in 0..prog.files.n { srcs[i] = prog.files.items[i].src }
    _ = diag.write(ds, srcs, a, sys.stderr, o.format)
}

// The back end of a command on a checked program without errors.
backend :: fn(sys: *System, o: *Options, prog: *load.Program, c: *check.Checker) -> int {
    if o.cmd == "dump-ir" { return dump_ir(sys, prog, c, o) }
    if o.cmd == "run" { return run(sys, prog, c, o) }
    if o.cmd == "build" { return build(sys, prog, c, o) }
    return run_tests(sys, prog, c, o)
}

// The std root (§20.2): --std DIR, else $W_STD, else ../../std from the
// directory of the running executable (w1 is build/bin/w1).
std_root :: fn(sys: *System, o: *Options, ma: *Allocator) -> string {
    if len(o.std) > 0 { return o.std }
    if e := proc.env(sys.process, "W_STD") {
        if len(e) > 0 { return e }
    }
    return load.join(ma, exe_dir(sys, ma), "../../std")
}

// The directory of the running executable: that of argv[0], or, when it
// has no '/' (w1 started through PATH), the first directory of $PATH that
// holds a file of that name (as the shell found it; "." if none does).
exe_dir :: fn(sys: *System, ma: *Allocator) -> string {
    a0 := sys.args[0]
    for c in a0 {
        if c == '/' {
            d, _ := load.split_path(a0)
            return d
        }
    }
    path := ""
    if p := proc.env(sys.process, "PATH") { path = p }
    start := 0
    for i in 0..len(path) + 1 {
        if i < len(path) && path[i] != ':' { continue }
        d := path[start..i]
        start = i + 1
        if len(d) == 0 { d = "." }
        fi, err := fs.stat(sys.fs, load.join(ma, d, a0))
        if err == ok && fi.kind == .file { return d }
    }
    return "."
}

// conf.later.report: if some file contains a [later] construct recognised
// from the syntax alone, E0001 at the first one of each such file and
// nothing else.  Returns whether there was one.
syntactic_laters :: fn(p: *load.Program, ds: *diag.Diags, a: *Allocator, ma: *Allocator) -> bool {
    any_ := false
    for fi in 0..p.files.n {
        f := &p.files.items[fi]
        if f.parsed.later == 0 { continue }
        any_ = true
        b := str.builder(ma)
        _ = str.append(&b, f.parsed.later_what)
        _ = str.append(&b, " yet (a [later] feature)")
        diag.add(ds, a, fi, cast(int, f.lexed.toks.items[f.parsed.later].pos), 1, str.finish(&b))
    }
    return any_
}

