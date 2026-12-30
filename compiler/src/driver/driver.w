// driver: the back half of the driver commands (spec §20.2) on a checked
// program: `w dump-ir`, `w run` and `w test` (ir.md §6, §7).
str    :: import "std/str"
io     :: import "std/io"
mem    :: import "std/mem"
vec    :: import "vec"
source :: import "source"
load   :: import "load"
check  :: import "check"
types  :: import "types"
ir     :: import "ir"
lower  :: import "lower"
interp :: import "interp"
fs     :: import "std/fs"
time   :: import "std/time"
cgen   :: import "cgen"
native :: import "native"


pub Options :: struct {
    pub audits:      bool
    pub instrument:  bool
    pub trace_out:   string
    pub summary_out: string
    pub args:        []string
    pub all:         bool
    pub stats:       bool       // w run --stats: interpreter throughput on stderr
    pub out:         string     // build -o
    pub tests:       bool       // build --test
    pub lib:         bool       // build --lib
    pub prog:        string     // the program path (build: the default output name)
    pub target:      string     // build: c or linux-aarch64
}

// w build --target=c: the program as one C89 file (spec §14.13).
pub build :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    if o.target == "linux-aarch64" { return build_native(sys, prog, c, o) }
    co := cgen.Options.{ audits = o.audits, instrument = o.instrument, trace_out = o.trace_out,
        summary_out = o.summary_out, tests = o.tests, all = o.all, lib = o.lib }
    r := cgen.generate(prog, c, &co, a)
    if r.msg != "" {
        b := str.builder(a)
        _ = str.append(&b, "w1: cannot build ")
        _ = str.append(&b, o.prog)
        _ = str.append(&b, ": ")
        _ = str.append(&b, r.msg)
        _ = str.append(&b, "\n")
        m := str.finish(&b)
        _ = io.write_str(sys.stderr, m)
        str.free(a, m)
        return 1
    }
    defer vec.free_slice(a, r.c)
    path := o.out
    if path == "" { path = default_output(a, o.prog) }
    err := fs.write_all(sys.fs, path, r.c)
    if err != ok {
        b := str.builder(a)
        _ = str.append(&b, "w1: cannot write ")
        _ = str.append(&b, path)
        _ = str.append(&b, ": ")
        _ = str.append(&b, error_message(err))
        _ = str.append(&b, "\n")
        m := str.finish(&b)
        _ = io.write_str(sys.stderr, m)
        str.free(a, m)
        return 1
    }
    return 0
}

// w build --target=linux-aarch64: a static executable (docs/native-aarch64.md).
build_native :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    no := native.Options.{ audits = o.audits, instrument = o.instrument, trace_out = o.trace_out,
        summary_out = o.summary_out, tests = o.tests, all = o.all }
    r := native.generate(prog, c, &no, a)
    if r.msg != "" {
        b := str.builder(a)
        _ = str.append(&b, "w1: cannot build ")
        _ = str.append(&b, o.prog)
        _ = str.append(&b, ": ")
        _ = str.append(&b, r.msg)
        _ = str.append(&b, "\n")
        m := str.finish(&b)
        _ = io.write_str(sys.stderr, m)
        str.free(a, m)
        return 1
    }
    defer vec.free_slice(a, r.bin)
    path := o.out
    if path == "" { path = default_name(a, o.prog, "") }
    err := write_executable(sys.fs, path, r.bin)
    if err != ok {
        b := str.builder(a)
        _ = str.append(&b, "w1: cannot write ")
        _ = str.append(&b, path)
        _ = str.append(&b, ": ")
        _ = str.append(&b, error_message(err))
        _ = str.append(&b, "\n")
        m := str.finish(&b)
        _ = io.write_str(sys.stderr, m)
        str.free(a, m)
        return 1
    }
    return 0
}

// fs.write_all, but the file becomes executable (core.fs.executable).
write_executable :: fn(f: *fs.Fs, path: string, bytes: []u8) -> Error {
    file, err := fs.open(f, path, .write_executable)
    if err != ok { return err }
    err = fs.write(f, file, bytes)
    cerr := fs.close(f, file)
    if err != ok { return err }
    return cerr
}

// NAME.c for the program path DIR/NAME or DIR/NAME.w.
default_output :: fn(a: *Allocator, p: string) -> string { return default_name(a, p, ".c") }

// NAME + ext for the program path DIR/NAME or DIR/NAME.w.
default_name :: fn(a: *Allocator, p: string, ext: string) -> string {
    e := len(p)
    while e > 1 && p[e - 1] == '/' { e -= 1 }
    st := e
    while st > 0 && p[st - 1] != '/' { st -= 1 }
    name := p[st..e]
    if len(name) > 2 && name[len(name) - 2..] == ".w" { name = name[..len(name) - 2] }
    b := str.builder(a)
    _ = str.append(&b, name)
    _ = str.append(&b, ext)
    return str.finish(&b)
}

sources :: fn(prog: *load.Program, a: *Allocator) -> []source.Source {
    srcs := vec.make(source.Source, a, prog.files.n)
    for i in 0..prog.files.n { srcs[i] = prog.files.items[i].src }
    return srcs
}

// w dump-ir: the root module's functions and tests (--all: every module's).
pub dump_ir :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    m := ir.init(a, &c.tt)
    defer ir.release(&m)
    lw := lower.init(c, &m, o.audits, o.instrument, a)
    defer lower.release(&lw)
    srcs := sources(prog, a)
    defer vec.free_slice(a, srcs)
    ar := mem.arena(a, 65536)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    for fi in 0..c.fns.n {
        f := c.fns.items[fi]
        if !o.all && f.module != 0 { continue }
        if f.flags & (check.F_GENERIC | check.F_FOREIGN) != 0 || f.flags & check.F_DONE == 0 { continue }
        if check.ct_only(c, fi) { continue }     // compile-time only (type functions)
        g := lower.func_of(&lw, fi)
        _ = lower.lower(&lw, g)
        b := str.builder(&ma)
        ir.dump_func(&m, g, srcs, &b)
        _ = io.write_str(sys.stdout, str.finish(&b))
    }
    for i in 0..c.tests.n {
        if !o.all && prog.files.items[c.test_files.items[i]].module != 0 { continue }
        g := lower.test_func(&lw, i)
        _ = lower.lower(&lw, g)
        b := str.builder(&ma)
        ir.dump_func(&m, g, srcs, &b)
        _ = io.write_str(sys.stdout, str.finish(&b))
    }
    return 0
}

pub run :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    m := ir.init(a, &c.tt)
    defer ir.release(&m)
    lw := lower.init(c, &m, o.audits, o.instrument, a)
    defer lower.release(&lw)
    mf := lower.main_func(&lw)
    it := interp.init(a, &m, prog, c.names, sys, to_any(&lw), lower.lower_cb)
    defer interp.release(&it)
    lower.core_errors(&lw, &it.errs)
    it.instrument = o.instrument
    if o.instrument { interp.rec_start(&it) }
    t0 := time.monotonic_ns(sys.clock)
    status, ok := interp.run_main(&it, mf, o.args, lw.main_site)
    t1 := time.monotonic_ns(sys.clock)
    if !ok { _ = io.write(sys.stderr, interp.trap_report(&it)) }
    outputs(sys, &it, o)
    if o.stats { run_stats(sys, it.icount, t1 - t0) }
    return status
}

run_stats :: fn(sys: *System, n: u64, ns: i64) {
    a := sys.alloc
    b: vec.Vec(u8)
    defer vec.free(&b, a)
    interp.ap(&b, a, "interp: ")
    interp.apu(&b, a, n)
    interp.ap(&b, a, " instructions in ")
    interp.api(&b, a, ns / 1000000)
    interp.ap(&b, a, " ms")
    if ns > 0 {
        interp.ap(&b, a, ", ")
        interp.apu(&b, a, n * 1000 / cast(u64, ns))
        interp.ap(&b, a, " M instructions/s")
    }
    interp.ap(&b, a, "\n")
    _ = io.write(sys.stderr, vec.view(&b))
}

// Instrumentation output (instr.out.when): after main returns, after a
// trap (after the report) or after all tests.  Failures are ignored.
outputs :: fn(sys: *System, it: *interp.Interp, o: *Options) {
    if !o.instrument { return }
    a := sys.alloc
    trace := o.trace_out
    if trace == "" && o.summary_out == "" { trace = "w-trace.json" }
    if trace != "" {
        b: vec.Vec(u8)
        defer vec.free(&b, a)
        interp.trace(it, &b)
        _ = fs.write_all(sys.fs, trace, vec.view(&b))
    }
    if o.summary_out != "" {
        b: vec.Vec(u8)
        defer vec.free(&b, a)
        interp.summary(it, &b)
        if o.summary_out == "-" {
            _ = io.write(sys.stderr, vec.view(&b))
        } else {
            _ = fs.write_all(sys.fs, o.summary_out, vec.view(&b))
        }
    }
}

// w test: every test of the root module (spec §19, ir.md §7.4).
pub run_tests :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    m := ir.init(a, &c.tt)
    defer ir.release(&m)
    lw := lower.init(c, &m, o.audits, o.instrument, a)
    defer lower.release(&lw)
    it := interp.init(a, &m, prog, c.names, sys, to_any(&lw), lower.lower_cb)
    defer interp.release(&it)
    lower.core_errors(&lw, &it.errs)
    it.instrument = o.instrument
    if o.instrument { interp.rec_start(&it) }
    passed := 0
    failed := 0
    out: vec.Vec(u8)
    defer vec.free(&out, a)
    for i in 0..c.tests.n {
        if prog.files.items[c.test_files.items[i]].module != 0 { continue }
        g := lower.test_func(&lw, i)
        out.n = 0
        interp.ap(&out, a, m.funcs.items[cast(int, g)].name)
        interp.ap(&out, a, " ... ")
        _ = io.write(sys.stdout, vec.view(&out))
        out.n = 0
        if interp.run_test(&it, g, &out) {
            passed += 1
            _ = io.write_str(sys.stdout, "ok\n")
        } else {
            failed += 1
            _ = io.write_str(sys.stdout, "FAIL\n")
        }
        _ = io.write(sys.stdout, vec.view(&out))
    }
    out.n = 0
    interp.api(&out, a, cast(i64, passed))
    interp.ap(&out, a, " passed, ")
    interp.api(&out, a, cast(i64, failed))
    interp.ap(&out, a, " failed\n")
    _ = io.write(sys.stdout, vec.view(&out))
    outputs(sys, &it, o)
    if failed > 0 { return 1 }
    return 0
}
