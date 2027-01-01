// build.w: w build (spec §14.13, §20.2).

// w build: the program as one C89 file (--target=c, design.md §13.1), as a
// static executable (--target=linux-aarch64, docs/native-aarch64.md), or
// without --target as an executable compiled from that C file by the C
// compiler (build.driver.target_default).
build :: fn(sys: *System, prog: *load.Program, c: *check.Checker, o: *Options) -> int {
    a := sys.alloc
    msg := ""
    bytes := []u8.{}
    native_ := o.target == "linux-aarch64"
    if native_ {
        no := native.Options.{ audits = audits(o), instrument = instrumented(o), trace_out = o.trace_out,
            summary_out = o.summary_out, tests = o.test_build }
        r := native.generate(prog, c, &no, a)
        msg = r.msg
        bytes = r.bin
    } else {
        head, herr := read_shim(sys, prog, "head.h")
        defer vec.free_slice(a, head)
        body, berr := read_shim(sys, prog, "body.c")
        defer vec.free_slice(a, body)
        if herr != ok || berr != ok { return 1 }
        co := cgen.Options.{ audits = audits(o), instrument = instrumented(o), trace_out = o.trace_out,
            summary_out = o.summary_out, tests = o.test_build, lib = o.lib && !o.test_build,
            head = head, body = body }
        r := cgen.generate(prog, c, &co, a)
        msg = r.msg
        bytes = r.c
    }
    if msg != "" {
        _ = fmt.print(sys.stderr, "w1: cannot build %: %\n", o.prog, msg)
        return 1
    }
    defer vec.free_slice(a, bytes)
    path := o.out
    err := ok
    if native_ {
        if path == "" { path = default_name(a, o.prog, "") }
        err = write_executable(sys.fs, path, bytes)
    } else if o.exe {
        if path == "" { path = default_name(a, o.prog, "") }
        return compile_c(sys, o, path, bytes)
    } else {
        if path == "" { path = default_name(a, o.prog, ".c") }
        err = fs.write_all(sys.fs, path, bytes)
    }
    if err != ok {
        _ = fmt.print(sys.stderr, "w1: cannot write %: %\n", path, error_message(err))
        return 1
    }
    return 0
}

// Reads NAME of the C runtime shim, std/rt/c (the C half of the runtime
// std/rt, around which cgen writes the program).
read_shim :: fn(sys: *System, prog: *load.Program, name: string) -> ([]u8, Error) {
    dir := load.join(sys.alloc, prog.std_root, "rt/c")
    defer str.free(sys.alloc, dir)
    path := load.join(sys.alloc, dir, name)
    defer str.free(sys.alloc, path)
    bytes, err, _ := fs.read_all(sys.fs, sys.alloc, path)
    if err != ok { _ = fmt.print(sys.stderr, "w1: cannot read %: %\n", path, error_message(err)) }
    return bytes, err
}

// Writes the C file PATH.c, runs `CC -std=c89 -O2 -o PATH PATH.c -lm` (CC:
// --cc, else $CC, else cc; its output is w1's) and removes PATH.c.
compile_c :: fn(sys: *System, o: *Options, path: string, c: []u8) -> int {
    a := sys.alloc
    src := str.builder(a)
    _ = str.append(&src, path)
    _ = str.append(&src, ".c")
    cpath := str.finish(&src)
    defer str.free(a, cpath)
    err := fs.write_all(sys.fs, cpath, c)
    if err != ok {
        _ = fmt.print(sys.stderr, "w1: cannot write %: %\n", cpath, error_message(err))
        return 1
    }
    defer _ = fs.remove(sys.fs, cpath)
    cc := o.cc
    if cc == "" {
        cc = "cc"
        if v := proc.env(sys.process, "CC") {
            if v != "" { cc = v }
        }
    }
    args := [6]string.{ "-std=c89", "-O2", "-o", path, cpath, "-lm" }
    child, perr, d := proc.spawn(sys.process, proc.Command.{ path = cc, args = args[..] })
    if perr != ok {
        _ = io.write_str(sys.stderr, "w1: cannot run the C compiler: ")
        _ = proc.show(sys.stderr, perr, d)
        _ = io.write_str(sys.stderr, " (use --target=c to write the C file)\n")
        return 1
    }
    st, werr, wd := proc.wait(sys.process, child)
    if werr != ok {
        _ = io.write_str(sys.stderr, "w1: ")
        _ = proc.show(sys.stderr, werr, wd)
        _ = io.write_str(sys.stderr, "\n")
        return 1
    }
    if !proc.success(st) {
        _ = fmt.print(sys.stderr, "w1: % failed (exit status %, signal %)\n", cc, st.code, st.signal)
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

