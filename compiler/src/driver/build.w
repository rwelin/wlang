// build.w: w build (spec §14.13, §20.2).

// w build: the program as one C89 file (--target=c, design.md §13.1) or
// as a static executable (--target=linux-aarch64, docs/native-aarch64.md).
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
        co := cgen.Options.{ audits = audits(o), instrument = instrumented(o), trace_out = o.trace_out,
            summary_out = o.summary_out, tests = o.test_build, lib = o.lib && !o.test_build }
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

