# 13. Building programs and profiling

So far every program ran in w1's interpreter, which starts instantly
and is the quickest way to try things. For a program you want to ship,
w1 has two backends: a C translation that runs anywhere a C89 compiler
does, and a native code generator for Linux on 64-bit ARM. All three
behave the same way, down to the bytes of their trap reports.

## One program, three ways to run it

<!-- example: 13-building/primes.w -->
```w
fmt :: import "std/fmt"

// The number of primes below n, by trial division.
count_primes :: fn(n: int) -> int {
    count := 0
    for k in 2..n {
        prime := true
        d := 2
        while d * d <= k {
            if k % d == 0 {
                prime = false
                break
            }
            d += 1
        }
        if prime { count += 1 }
    }
    return count
}

main :: fn(sys: *System) -> int {
    limits := [_]int.{ 10, 1000, 100_000 }
    for n in limits {
        _ = fmt.print(sys.stdout, "% primes below %\n", count_primes(n), n)
    }
    audit(count_primes(10) == 4)
    xs := [_]int.{ 1, 2, 3 }
    return xs[len(sys.args) + 2]        // traps when run without arguments
}
```

<!-- output: 13-building/primes.out -->
```console
$ w1 run primes.w
4 primes below 10
168 primes below 1000
9592 primes below 100000
trap: bounds: index 3 out of range for length 3
  at primes.w:28:12 in main.main
[exit status 134]
```

**The C target.** `w1 build --target=c` writes the whole program,
runtime included, as a single strict-C89 file. Compile it with any C
compiler:

```console
$ w1 build --target=c -o primes.c primes.w
$ cc -std=c89 -O2 -o primes primes.c -lm
$ ./primes
4 primes below 10
168 primes below 1000
9592 primes below 100000
trap: bounds: index 3 out of range for length 3
  at primes.w:28:12 in main.main
$ echo $?
134
```

The C file compiles cleanly with `-std=c89 -pedantic-errors`. Every
check of the W program is in it, written out before the operation it
guards, so no C undefined behaviour can be reached from safe W code. A C
compiler with no 64-bit integer type works too
(`-DW_EMULATE_I64`). This is how w1 itself is distributed:
`bootstrap/w1.c` is w1 translated by itself.

**The native target.** On aarch64 Linux, w1 writes an executable
directly, with no assembler, linker or C library:

```console
$ w1 build --target=linux-aarch64 -o primes primes.w
$ file primes
primes: ELF 64-bit LSB executable, ARM aarch64, version 1 (SYSV), statically linked, not stripped
$ ./primes
4 primes below 10
168 primes below 1000
9592 primes below 100000
trap: bounds: index 3 out of range for length 3
  at primes.w:28:12 in main.main
```

The runtime of the native target, from the allocator to the trap
reports, is written in W (`std/rt`) on raw Linux system calls. On a
Raspberry Pi 5, the native program counts the primes more than 20 times
faster than the interpreter does.

(The transcripts of this section are not run by `make tutorial-check`,
which only uses the interpreter to stay fast.)

## Build modes

Every check stays on in every build mode: bounds, generations,
overflow, contracts, asserts. A check you switch off in production is a
check that is missing where it matters most. The one exception is the
one you choose: `audit` checks (chapter 3) run in the default debug
mode and in tests, and `--release` turns them off.

```console
$ w1 build --release --target=c -o primes.c primes.w
```

`--audit=on` or `--audit=off` overrides the mode's default.

When a program needs code that differs between targets, it asks the
compiler: `build_option("target")` is `"c"`, `"linux-aarch64"` or
`"interp"`, known at compile time, and an `if` on it keeps only the
branch that applies (both are checked on every target). That is how
the standard library's file system code chooses between Linux system
calls and the C library.

## Instrumentation and profiling

<!-- update after M7 -->

Profiling is built into the language: you mark the zones of a program
that you want timed, and they cost nothing unless instrumentation is
turned on with `--instrument=zones`. Instrumentation is moving from
the `#zone` statement of today to the macros of a new module,
`std/prof` (`@prof.zone("name") { … }` and `@prof.count`); this section
will show them once they have landed. Two outputs exist either way:

- `--profile-summary=PATH` writes a deterministic summary: how often
  each zone was entered and the totals of each counter, with no
  timings, so it is identical on every run and every backend, and can
  be compared in a test;
- `--trace-out=PATH` writes a trace in the Chrome trace-event format,
  which opens in Perfetto or `chrome://tracing`.

See [the Tour](../tour/README.md) and spec §23 for the current form.

Next: [14. Project: a word-frequency tool](14-project.md).
