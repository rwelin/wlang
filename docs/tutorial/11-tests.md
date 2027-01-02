# 11. Tests

Tests are part of the language: a `test` block sits next to the code it
tests, `w1 test` runs it, and the test runner checks for memory leaks
on the way. You have seen tests once already, against a fake file
system in chapter 9; this chapter looks at them properly.

## Writing tests

<!-- example: 11-tests/roman.w -->
```w
check   :: import "std/check"
str     :: import "std/str"
testing :: import "std/testing"

VALUES  :: [_]int.{ 1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1 }
NUMERAL :: [_]string.{ "M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I" }

// n in Roman numerals, in memory from a; free it with str.free.
roman :: fn(a: *Allocator, n: int) -> (string, Error)
    requires n > 0 && n < 4000
{
    b := str.builder(a)
    defer str.builder_release(&b)      // does nothing after finish
    rest := n
    for v, i in VALUES {
        while rest >= v {
            str.append(&b, NUMERAL[i]) else return
            rest -= v
        }
    }
    return str.finish(&b), ok
}

test "single numerals" (sys: *System) {
    s, err := roman(sys.alloc, 1000)
    assert(err == ok)
    defer str.free(sys.alloc, s)
    assert(s == "M")
}

// One check per row; a failing row is reported at its own line.
expect :: fn(a: *Allocator, n: int, want: string) {
    s, err := roman(a, n)
    @check.eq(err, ok)
    defer str.free(a, s)
    @check.eq(s, want)
}

test "subtractive forms" (sys: *System) {
    @check.table(expect(sys.alloc),
        .{ 4, "IV" },
        .{ 9, "IX" },
        .{ 14, "XIV" },
        .{ 1994, "MCMXCIV" },
        .{ 3999, "MMMCMXCIX" })
}

// Every allocation roman makes fails once: each failure must free what
// roman allocated, or the leak checker fails the test.
test "roman survives running out of memory" (sys: *System) {
    n := 0
    while true {
        f := testing.failing(sys.alloc, n)    // n allocations succeed, then they fail
        a := testing.allocator(&f)
        s, err := roman(&a, 3888)             // MMMDCCCLXXXVIII: the longest numeral
        if err == ok {
            @check.eq(len(s), 15)
            str.free(&a, s)
            break
        }
        @check.eq(err, testing.OutOfMemory)
        n += 1
    }
    @check.eq(n, 1)          // roman made one allocation
}
```

<!-- output: 11-tests/roman.out -->
```console
$ w1 test roman.w
test "single numerals" ... ok
test "subtractive forms" ... ok
test "roman survives running out of memory" ... ok
3 passed, 0 failed
```

- `test "name" { … }` declares a test at module scope. With a parameter
  `(sys: *System)`, it gets a `System` of its own.
- Tests are not functions: nothing can call them, and they are not part
  of the program when you `w1 run` or build it. `w1 test` runs the tests
  of the root module in source order; `w1 test --all` the tests of every
  module of the project.
- A test passes if it returns without trapping, and, if it took `sys`,
  without leaking memory.
- `roman` frees its builder with `str.builder_release`, deferred so
  that every early return frees it; after `str.finish` has handed the
  string over, it does nothing. The convention of chapter 6 would call
  it `release`, but `std/str` has more than one type, so its tear-down
  functions carry the type's name.
- `VALUES` and `NUMERAL` are constant arrays. A constant's initialiser
  is evaluated by the compiler, and the result is stored in read-only
  data.

`assert` is enough to write a test, but when an assert fails it can
only show its condition. `std/check` has **macros** (chapter 13) that
read the source of their operands, so a failure shows the expression
*and* its values: `@check.eq(a, b)`, `@check.ne`, `@check.near` for
floats, `@check.contains` for slices, and `@check.is_none(x)` and
`@check.is_some(x)` for optionals. `@check.table(f, rows…)` calls `f`
once per row, and a failure inside `f` is reported at the row's line,
so you can see which row it was. When `f` is a call, as
`expect(sys.alloc)` here, its arguments come first in every row's call.
The rows look like composite literals without a type, but they are not
values: they are code that `check.table` turns into the calls
`expect(sys.alloc, 4, "IV")` and so on, which is why a macro can do it
and a function couldn't.

Test blocks are like Go's `TestXxx` functions, named by a string and
without a `*testing.T`. A failed check is a trap, so a test stops at its
first failed check (as with Go's `t.Fatal`, not `t.Error`), and the run
goes on with the next test.

## When tests fail

<!-- example: 11-tests/mistakes.w -->
```w
check :: import "std/check"
fmt   :: import "std/fmt"
mem   :: import "std/mem"

average :: fn(xs: []int) -> int
    requires len(xs) > 0
{
    total := 0
    for x in xs { total += x }
    return total / len(xs)
}

test "average of three" {
    xs := [_]int.{ 1, 2, 4 }
    @check.eq(average(xs[..]), 2)
}

test "average rounds down" {
    xs := [_]int.{ -1, -2 }
    @check.eq(average(xs[..]), -2)
}

test "forgot to free" (sys: *System) {
    xs: []int
    xs, err := mem.make(sys.alloc, 10)
    assert(err == ok)
    _ = fmt.print(sys.stdout, "made % ints\n", len(xs))
    assert(average(xs) == 0)
}

test "empty input" {
    none_yet : []int
    _ = average(none_yet)
}
```

<!-- output: 11-tests/mistakes.out -->
```console
$ w1 test mistakes.w
test "average of three" ... ok
test "average rounds down" ... FAIL
trap: assert: check.eq(average(xs[..]), -2): -1 != -2
  at mistakes.w:20:5 in test "average rounds down"
  condition: left == right
  written by the quote at std/check/check.w:48:9
  in the expansion of @check.eq at mistakes.w:20:5
test "forgot to free" ... FAIL
leak: 1 allocation was not freed
  80 bytes allocated at mistakes.w:25:16 in test "forgot to free"
--- output
made 10 ints
---
test "empty input" ... FAIL
trap: requires: precondition failed
  at mistakes.w:6:14 in main.average
  condition: len(xs) > 0
  called from mistakes.w:33:9
1 passed, 3 failed
[exit status 1]
```

Four tests, three kinds of failure:

- **A check.** `@check.eq` shows the source of both operands and both
  values: integer division truncates towards zero, so the average of
  -1 and -2 is -1, not -2. (The test is wrong, not `average`; tests are
  code too.)
- **A leak.** The test's `sys.alloc` records every allocation. When the
  test returns, anything still allocated fails it, and the report names
  the size and the call that allocated it: the `mem.make` on line 25.
  The location is the innermost call outside `std`, which is the one you
  can do something about. A trap inside std gets the same help: after
  the std position, a `called from` line names that call (chapter 15).
- **A broken contract.** `average` requires a non-empty slice, and the
  test broke the contract. A trapping test fails without stopping the
  run: the next test starts with a fresh stack.

The output a failing test wrote, here `made 10 ints`, is shown between
`--- output` and `---`. Output of passing tests is not shown, so a test
can print as much as it likes while you debug it.

The test `System` has the real `fs`, `clock` and `process`; its
`stdout` and `stderr` are captured, and `args` is empty. Tests that
must not touch the disk take a fake, as in chapter 9. Tests run in debug
mode, so `audit` checks are on.

## Testing the error paths

The paths a program takes when something fails are the ones that run
least, so they hide the most bugs. `std/testing` has two fakes for
them. `testing.failing(parent, n)` is an allocator whose first `n`
allocations succeed and whose later ones fail with `OutOfMemory`. The
last test of `roman.w` uses it for an **out-of-memory sweep**: it runs
`roman` with n = 0, 1, 2, … until it succeeds, so every allocation
`roman` makes fails once. After each failure the test checks the error,
and the leak checker checks that the failed call freed what it had
allocated. Like the arena of chapter 6, the failing allocator is a
state, `f`, and an `Allocator` made from it, `a`.

A `testing.Faulty` reader (`r := testing.reader(&f)`) hands out its data
in small pieces and can fail at a chosen offset, which tests every consumer of a stream against
short reads and I/O errors. Chapter 15 has a larger out-of-memory
sweep.

## Where to put tests

Put a module's tests in the module, in the same file or in a
`NAME_test.w` file next to it: tests can use the module's internal
declarations, so they can test helpers that aren't `pub`. The standard
library does this (`std/list/list_test.w`). Its documentation examples
are tests too, in a module `examples` beside each module
(`std/fmt/examples`): each test named `"example: …"` appears in the
module's page in `docs/std`, and `make std-test` runs them all.

Contracts and tests work together. A `requires` or `ensures` is checked
on every call a test makes, so a test of the outer function also
tests every contract of the functions it calls: write the contract
once, and every test checks it.

## In short

- `test "name" { … }` blocks run with `w1 test`; with `(sys: *System)`
  a test gets a leak-checked allocator.
- `@check.eq` and friends show the source and the values of a failed
  check; `@check.table` reports the failing row.
- A failed check is a trap: the test stops there, and the run goes on.
- `testing.failing` makes every allocation fail once, for
  out-of-memory sweeps.

## Exercises

1. Test `str.parse_int` with two `@check.table`s: one for numbers
   that parse, one for strings that don't, with the offset of the
   error.
2. Write a function that makes two allocations, and an out-of-memory
   sweep that proves it frees the first when the second fails.

Solutions: [chapter 11](solutions.md#chapter-11).

Next: [12. Generics and compile-time execution](12-comptime.md).
