# 14. Building programs and profiling

So far every program ran in w1's interpreter, which starts instantly
and is the quickest way to try things. For a program you want to ship,
w1 has two backends: a C translation that runs anywhere a C89 compiler
does, and a native code generator for Linux on 64-bit ARM. All three
behave the same way, down to the bytes of their trap reports:

```
    prog.w and the std modules it imports
          |
          v
    w1: parse, resolve names, check types and contracts,
        run compile-time code
          |
          +------------------+------------------------+
          v                  v                        v
    interpreter         one C89 file             aarch64 ELF executable
    (w1 run)            (--target=c)             (--target=linux-aarch64;
                             |                    runtime: std/rt)
                             v
                        cc -> executable
```

Everything before the split is the same for every backend: parsing,
name resolution, type and contract checking, and all compile-time
evaluation. So a program that checks, checks everywhere, and its
constants are the same everywhere.

## One program, three ways to run it

<!-- example: 14-building/primes.w -->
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

<!-- output: 14-building/primes.out -->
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

One thing the C target leaves out: for a trap inside std, the
`called from` line that names your call (chapter 15). Finding that call
needs a record of the current call site, one store before each call
your code makes,
which the C target pays only in test builds (`w1 build --test`).

Without `--target`, `w1 build -o primes primes.w` does both steps for
you: it writes `primes.c`, runs the C compiler on it (the one `--cc=`
names, else `$CC`, else `cc`), and removes the C file. w1 starts the C
compiler through its own `System`'s `Process` capability, the same
`proc.spawn` a W program uses (chapter 9).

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
reports, is written in W (`std/rt`) on raw Linux system calls. Both
compiled targets run the program many times faster than the
interpreter: use `w1 run` to try things, and a build for real work.

(Unlike the other transcripts of this tutorial, the ones in this
section are not checked, because they need a C compiler or an aarch64
machine.)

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
`"interp"`, known at compile time.

<!-- example: 14-building/target.w -->
```w
fmt :: import "std/fmt"

// Known while compiling: "interp", "c" or "linux-aarch64".
TARGET :: build_option("target")

backend :: fn() -> string {
    if TARGET == "linux-aarch64" {
        return "native code"
    } else if TARGET == "c" {
        return "C, through a C compiler"
    }
    return "w1's interpreter"
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "running on %\n", backend())
    return 0
}
```

<!-- output: 14-building/target.out -->
```console
$ w1 run target.w
running on w1's interpreter
```

Because `TARGET` is a constant, an `if` on it keeps only the branch
that applies, and costs nothing at run time; every branch is still
checked on every target. That is how the standard library's file
system code chooses between Linux system calls and the C library.

## Instrumentation and profiling

Profiling is a library, `std/prof`, whose macros mark what you want
measured: `@prof.zone("name") { … }` times a block,
`@prof.zoned("name", fn(…) { … })` times every call of a function, and
`@prof.count("name", n)` adds `n` (or 1) to a counter:

<!-- example: 14-building/profile.w -->
```w
fmt :: import "std/fmt"
prof :: import "std/prof"

// The number of primes below n, by trial division.
count_primes :: fn(n: int) -> int {
    found := 0
    @prof.zone("count_primes") {
        for k in 2..n {
            if is_prime(k) { found += 1 }
        }
    }
    return found
}

is_prime :: @prof.zoned("is_prime", fn(k: int) -> bool {
    d := 2
    while d * d <= k {
        @prof.count("divisions")
        if k % d == 0 { return false }
        d += 1
    }
    return true
})

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% primes below 100\n", count_primes(100))
    return 0
}
```

The macros read `build_option("instrument")`. With instrumentation off,
the default, a zone expands to its block and a count to nothing, so a
marked program is exactly as fast as an unmarked one. With
`--instrument=zones` they record events into a buffer that belongs to
the runtime. Recording is not an observable effect, so `is_prime` is
still pure and could be called from a contract.

<!-- output: 14-building/profile.out -->
```console
$ w1 run profile.w
25 primes below 100
$ w1 run --instrument=zones --profile-summary=- profile.w
25 primes below 100
count divisions 235
zone count_primes 1
zone is_prime 98
```

Two outputs exist:

- `--profile-summary=PATH` (`-` for standard error) writes a
  deterministic summary: how often each zone was entered and the total
  of each counter, with no timings, so it is identical on every run and
  every backend, and can be compared in a test;
- `--trace-out=PATH` writes a trace in the Chrome trace-event format,
  with the time of every zone, which opens in Perfetto or
  `chrome://tracing`.

For `w1 build`, instrumentation is chosen at build time: an executable
built without `--instrument=zones` contains no instrumentation code at
all. If the program traps, the zones that are open are closed at the
trap and both outputs are still written.

## In short

- `w1 run` interprets; `w1 build` makes an executable through C or
  natively for aarch64 Linux; all three behave the same.
- Every check stays on in every build mode; `--release` only turns off
  `audit`.
- `build_option("target")` selects code per target at compile time.
- `std/prof` zones and counters cost nothing unless you build with
  `--instrument=zones`.

## Exercises

1. Add a counter of the primes found to `profile.w`, and read it in the
   profile summary.
2. Build `primes.w` with `--target=c` and with `--release`, and check
   that the trap report is the same as the interpreter's. (No solution:
   it needs a C compiler.)

Solutions: [chapter 14](solutions.md#chapter-14).

Next: [15. Project: a word-frequency tool](15-project.md).
