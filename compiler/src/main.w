// w1 — the self-hosted W compiler: the driver (spec §20.2).
//
//   w1 check [flags] <prog>      load, parse and check the program
//   w1 run [flags] <prog> [args]  check, then run main in the interpreter (ir.md §7)
//   w1 test [flags] <prog>       check, then run the root module's tests
//   w1 build [--target=c|linux-aarch64] [--cc=CC] [-o OUT] [--test [--all]] <prog>
//                                an executable: by default the C file (cgen,
//                                design.md §13.1) compiled by cc; --target=c
//                                the C89 file only; linux-aarch64 native code
//   w1 dump-ir [--all] [--target=T] <prog>    the IR of the root module's functions (ir.md §6);
//                                --target: every function a build for T emits
//   w1 lex <file.w>              token dump (debugging)
//   w1 parse [--stats] <prog>    lex and parse only (benchmarks, tests)
//   w1 dump-ast <file.w>         the syntax tree as an s-expression
//   w1 expand [--at [PATH:]L:C] [--depth N] <prog>
//                                check, then write each macro expansion (debugging)
//   w1 --help                    the commands and the lint flags (USAGE), on standard output
//
// main.w parses the arguments; the driver (driver/) runs the command.
fmt    :: import "std/fmt"
io     :: import "std/io"
driver :: import "driver"

// The help text (`--help`, and after a usage error). User-facing text
// cites no spec sections (compiler/README.md "Conventions").
USAGE :: "usage: w1 <command> [flags] <dir|file.w> [args...]\n\ncommands:\n  check   check a program\n  run     check and run main\n  test    run the tests\n  build   build an executable (--target=c: a C file)\n\nlints (check, run, test, build):\n  --lint=on|off|deny  run the lints the sources enable (#lint), run none,\n                      or make their reports errors\n  --lint-add=EXPR     also run the lint EXPR on every module of the project,\n                      e.g. lint.switch_else: every else of a switch on an\n                      enum or union, with the members it covers\n\ndebugging: expand, lex, parse, dump-ast, dump-ir\n"

Options :: driver.Options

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
        name == "--target" || name == "-o" || name == "--instrument" || name == "--trace-out" || name == "--error-trace" ||
        name == "--profile-summary" || name == "--profile" || name == "--profile-compiler" || name == "--std" ||
        name == "--cc" || name == "--lint" || name == "--at" || name == "--depth" || name == "--lint-trace" ||
        name == "--lint-add" || name == "--def-check"
}

// The name of flag argument a (before any `=`).
flag_name :: fn(a: string) -> string {
    for k in 0..len(a) {
        if a[k] == '=' { return a[..k] }
    }
    return a
}

// Was flag `name` already given among the flags args[2 .. i]
// (build.driver.usage: a flag may be given once)?
repeated :: fn(args: []string, i: int, name: string) -> bool {
    j := 2
    while j < i {
        n := flag_name(args[j])
        if n == name { return true }
        if n == args[j] && takes_value(n) { j += 1 }     // --name value
        j += 1
    }
    return false
}

// May flag `name` be given to command cmd (build.driver.flags: a flag
// marked with commands belongs to those; the others to every command)?
flag_for :: fn(name: string, cmd: string) -> bool {
    if name == "--def-check" { return cmd == "check" }     // (not the debugging commands either)
    if cmd != "check" && cmd != "run" && cmd != "test" && cmd != "build" { return true }   // debugging commands
    if name == "--lib" { return cmd == "check" }
    if name == "--all" { return cmd == "test" || cmd == "build" }
    if name == "--test" || name == "--target" || name == "-o" || name == "--cc" { return cmd == "build" }
    return true
}

main :: fn(sys: *System) -> int {
    args := sys.args
    if len(args) < 2 {
        _ = io.write_str(sys.stderr, USAGE)
        return 2
    }
    if args[1] == "--help" {
        // build.driver.help
        _ = io.write_str(sys.stdout, USAGE)
        return 0
    }
    o := Options.{ cmd = args[1] }
    later := ""     // a [later] flag this driver leaves out
    i := 2
    while i < len(args) && starts_with(args[i], "-") {
        a := args[i]
        at := i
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
        if name == "--help" && !has_value {
            _ = io.write_str(sys.stdout, USAGE)
            return 0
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
        if repeated(args, at, name) {
            _ = fmt.print(sys.stderr, "w1: flag % is given twice\n", name)
            return 2
        }
        if !flag_for(name, o.cmd) {
            _ = fmt.print(sys.stderr, "w1: flag % does not apply to w1 %\n", name, o.cmd)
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
        } else if name == "--def-check" {
            // the definition check of every generic, as reports (not in USAGE:
            // a measurement of docs/plans/ct-functions.md M2a)
            if value != "report" {
                _ = fmt.print(sys.stderr, "w1: invalid value '%' for %\n", value, name)
                return 2
            }
            o.def_check = true
        } else if name == "--stats" {
            o.stats = true
        } else if name == "--std" {
            o.std = value
        } else if name == "--audit" && value != "on" && value != "off" ||
                  name == "--ct-steps" && !is_number(value) || name == "--depth" && !is_number(value) ||
                  name == "--target" && value != "c" && value != "linux-aarch64" && value != "linux-x86_64" ||
                  name == "--instrument" && value != "off" && value != "zones" && value != "functions" ||
                  name == "--error-trace" && value != "on" && value != "off" ||
                  name == "--lint" && value != "on" && value != "off" && value != "deny" ||
                  name == "--lint-add" && value == "" {
            _ = fmt.print(sys.stderr, "w1: invalid value '%' for %\n", value, name)
            return 2
        } else if name == "--release" {
            o.release = true
        } else if name == "--audit" {
            o.audit_mode = 2
            if value == "on" { o.audit_mode = 1 }
        } else if name == "--instrument" && value == "functions" || name == "--profile" || name == "--profile-compiler" {
            later = a
        } else if name == "--instrument" {
            o.instrument = value
        } else if name == "--error-trace" {
            o.trace_off = value == "off"
        } else if name == "--lint" {
            o.lint = .on
            if value == "off" { o.lint = .off }
            if value == "deny" { o.lint = .deny }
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
        } else if name == "--cc" {
            o.cc = value
        } else if name == "--trace-ct" {
            o.trace_ct = true
        } else if name == "--explain-expansion" {
            o.explain = true
        } else if name == "--at" {
            o.at = value
        } else if name == "--depth" {
            for ch in value { o.depth = o.depth * 10 + cast(int, ch) - 48 }
        } else if name == "--lint-add" {
            o.lint_add = value
        } else if name == "--lint-trace" {
            o.lint_trace = value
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
    if o.cmd != "run" && i + 1 < len(args) {
        // build.driver.flag_order: only `run` takes arguments after <prog>
        _ = fmt.print(sys.stderr, "w1: unexpected argument '%' after %\n%", args[i + 1], o.prog, USAGE)
        return 2
    }
    if o.cmd == "build" && o.target == "" {
        // build.driver.target_default: the C file, compiled by a C compiler
        o.target = "c"
        o.exe = true
    } else if o.cmd == "build" && o.target != "c" && o.target != "linux-aarch64" {
        _ = io.write_str(sys.stderr, "w1: build needs --target=c (the C file) or --target=linux-aarch64 (a static executable), or no --target (an executable by the C compiler)\n")
        return 2
    }
    if !known_command(o.cmd) {
        _ = fmt.print(sys.stderr, "w1: unknown command '%'\n%", o.cmd, USAGE)
        return 2
    }
    if later != "" {
        // conf.later.report: E0001 before the program is read, at no
        // location (diag.format.codes: the code alone)
        if o.format == .codes {
            _ = io.write_str(sys.stderr, "E0001\n")
        } else {
            _ = fmt.print(sys.stderr, "w1: error[E0001]: % is not supported yet (a [later] feature)\n", later)
        }
        return 1
    }
    return driver.command(sys, &o)
}

known_command :: fn(c: string) -> bool {
    return c == "check" || c == "run" || c == "test" || c == "build" || c == "dump-ir" || c == "lex" ||
        c == "parse" || c == "dump-ast" || c == "expand"
}
