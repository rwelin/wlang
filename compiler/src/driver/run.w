// run.w: w run, w test and w dump-ir (ir.md §6, §7).

sources :: fn(prog: *load.Program, a: *Allocator) -> []source.Source {
    srcs := vec.make(source.Source, a, prog.files.n)
    for i in 0..prog.files.n { srcs[i] = prog.files.items[i].src }
    return srcs
}

// w dump-ir: the root module's functions and tests (--all: every module's
// functions and the selected tests, test.decl.selected).
pub dump_ir :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    if o.target != "" { return dump_built(sys, prog, c, o) }
    a := sys.alloc
    m := ir.init(a, &c.tt)
    defer ir.release(&m)
    lw := lower.init(c, &m, audits(o), instrumented(o), a)
    defer lower.release(&lw)
    srcs := sources(prog, a)
    defer vec.free_slice(a, srcs)
    ar := mem.arena(a, 65536)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    for fi in 0..c.fns.n {
        f := c.fns.items[fi]
        if !o.all && f.module != 0 { continue }
        if f.flags & (check.F_GENERIC | check.F_FOREIGN | check.F_DEFCODE) != 0 || f.flags & check.F_DONE == 0 { continue }
        if check.ct_only(c, fi) || f.code != .none_ { continue }     // compile-time only (type functions, macros)
        g := lower.func_of(&lw, fi)
        _ = lower.lower(&lw, g)
        b := str.builder(&ma)
        ir.dump_func(&m, g, srcs, &b)
        _ = io.write_str(sys.stdout, str.finish(&b))
    }
    for i in 0..c.tests.n {
        g := lower.test_func(&lw, i)
        _ = lower.lower(&lw, g)
        b := str.builder(&ma)
        ir.dump_func(&m, g, srcs, &b)
        _ = io.write_str(sys.stdout, str.finish(&b))
    }
    return 0
}

// w dump-ir --target=T: every function a build for T emits, std/rt's,
// instances and trace-free variants included, as the code generators get
// them (lowered and cleaned); for linux-aarch64 with the code offset of
// each block (tools/asmdiff.py checks native code against it).
dump_built :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    if o.target == "linux-aarch64" {
        // with each block's code offset
        srcs := sources(prog, a)
        defer vec.free_slice(a, srcs)
        no := native.Options.{ audits = audits(o), instrument = instrumented(o), dump_ir = true, srcs = srcs }
        r := native.generate(prog, c, &no, a)
        if r.msg != "" {
            _ = fmt.print(sys.stderr, "w1: cannot build %: %\n", o.prog, r.msg)
            return 1
        }
        vec.free_slice(a, r.bin)
        _ = io.write_str(sys.stdout, r.ir)
        str.free(a, r.ir)
        return 0
    }
    p := bk.init(prog, c, audits(o), instrumented(o), a)
    defer bk.release(&p)
    msg := bk.roots(&p, false)
    if msg == "" { msg = bk.close(&p, "") }
    if msg != "" {
        _ = fmt.print(sys.stderr, "w1: cannot build %: %\n", o.prog, msg)
        return 1
    }
    srcs := sources(prog, a)
    defer vec.free_slice(a, srcs)
    ar := mem.arena(a, 65536)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    for f in vec.view(&p.funcs) {
        b := str.builder(&ma)
        ir.dump_func(p.m, f, srcs, &b)
        _ = io.write_str(sys.stdout, str.finish(&b))
    }
    return 0
}

pub run :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    m := ir.init(a, &c.tt)
    defer ir.release(&m)
    lw := lower.init(c, &m, audits(o), instrumented(o), a)
    defer lower.release(&lw)
    mf := lower.main_func(&lw)
    it := interp.init(a, &m, prog, c.names, sys, to_any(&lw), lower.lower_cb, lower.member_cb)
    defer interp.release(&it)
    it.instrument = instrumented(o)
    it.tracing = !o.trace_off
    if instrumented(o) { interp.rec_start(&it) }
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
    vec.push_str(&b, a, "interp: ")
    vec.push_dec(&b, a, n)
    vec.push_str(&b, a, " instructions in ")
    vec.push_int(&b, a, ns / 1000000)
    vec.push_str(&b, a, " ms")
    if ns > 0 {
        vec.push_str(&b, a, ", ")
        vec.push_dec(&b, a, n * 1000 / cast(u64, ns))
        vec.push_str(&b, a, " M instructions/s")
    }
    vec.push_str(&b, a, "\n")
    _ = io.write(sys.stderr, vec.view(&b))
}

// Instrumentation output (instr.out.when): after main returns, after a
// trap (after the report) or after all tests.  Failures are ignored.
outputs :: fn(sys: *System, it: *interp.Interp, o: *Options) {
    if !instrumented(o) { return }
    a := sys.alloc
    trace := o.trace_out
    if trace == "" && o.summary_out == "" { trace = "w-trace.json" }
    b: vec.Vec(u8)
    defer vec.free(&b, a)
    vo := interp.VecOut.{ v = &b, a = a }
    w := interp.writer(&vo)
    if trace != "" {
        interp.trace(it, &w)
        _ = fs.write_all(sys.fs, trace, vec.view(&b))
    }
    if o.summary_out != "" {
        b.n = 0
        interp.summary(it, &w)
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
    lw := lower.init(c, &m, audits(o), instrumented(o), a)
    defer lower.release(&lw)
    it := interp.init(a, &m, prog, c.names, sys, to_any(&lw), lower.lower_cb, lower.member_cb)
    defer interp.release(&it)
    it.instrument = instrumented(o)
    it.tracing = !o.trace_off
    if instrumented(o) { interp.rec_start(&it) }
    passed := 0
    failed := 0
    // a test's report lines follow its result line
    out: vec.Vec(u8)
    defer vec.free(&out, a)
    vo := interp.VecOut.{ v = &out, a = a }
    ow := interp.writer(&vo)
    for i in 0..c.tests.n {
        g := lower.test_func(&lw, i)
        report.test_start(sys.stdout, m.funcs.items[cast(int, g)].name)
        out.n = 0
        pass := interp.run_test(&it, g, &ow)
        if pass { passed += 1 } else { failed += 1 }
        report.test_result(sys.stdout, pass)
        _ = io.write(sys.stdout, vec.view(&out))
    }
    report.test_totals(sys.stdout, passed, failed)
    outputs(sys, &it, o)
    if failed > 0 { return 1 }
    return 0
}
