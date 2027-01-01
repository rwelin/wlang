# 11. Tests

Tests are part of the language: a `test` block sits next to the code it
tests, `w1 test` runs it, and the test runner checks for memory leaks
on the way. You have seen tests once already, against a fake file
system in chapter 9; this chapter looks at them properly.

## Writing tests

<!-- example: 11-tests/roman.w -->
```w
check :: import "std/check"
str   :: import "std/str"

VALUES  :: [_]int.{ 1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1 }
NUMERAL :: [_]string.{ "M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I" }

// n in Roman numerals, in memory from a; free it with str.free.
roman :: fn(a: *Allocator, n: int) -> (string, Error)
    requires n > 0 && n < 4000
{
    b := str.builder(a)
    rest := n
    for v, i in VALUES {
        while rest >= v {
            err := str.append(&b, NUMERAL[i])
            if err != ok {
                str.builder_release(&b)
                return _, err
            }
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
    @check.table(expect,
        .{ sys.alloc, 4, "IV" },
        .{ sys.alloc, 9, "IX" },
        .{ sys.alloc, 14, "XIV" },
        .{ sys.alloc, 1994, "MCMXCIV" },
        .{ sys.alloc, 3999, "MMMCMXCIX" })
}
```

<!-- output: 11-tests/roman.out -->
```console
$ w1 test roman.w
test "single numerals" ... ok
test "subtractive forms" ... ok
2 passed, 0 failed
```

- `test "name" { … }` declares a test at module scope. With a parameter
  `(sys: *System)`, it gets a `System` of its own.
- Tests are not functions: nothing can call them, and they are not part
  of the program when you `w1 run` or build it. `w1 test` runs the tests
  of the root module in source order; `w1 test --all` the tests of every
  module of the project.
- A test passes if it returns without trapping, and, if it took `sys`,
  without leaking memory.
- `VALUES` and `NUMERAL` are constant arrays. A constant's initialiser
  is evaluated by the compiler, and the result is stored in read-only
  data.

`assert` is enough to write a test, but when an assert fails it can
only show its condition. `std/check` has **macros** (chapter 13) that
read the source of their operands, so a failure shows the expression
*and* its values: `@check.eq(a, b)`, `@check.ne`, `@check.near` for
floats and `@check.contains` for slices. `@check.table(f, rows…)`
calls `f` once per row, and a failure inside `f` is reported at the
row's line, so you can see which row it was.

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
  can do something about.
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
allocations succeed and whose later ones fail with `OutOfMemory`: run
an operation with n = 0, 1, 2, … until it succeeds, and check after
each failure that nothing leaked and nothing is half-changed. And
`testing.faulty_reader` hands out its data in small pieces and can
fail at a chosen offset, which tests every consumer of a stream against
short reads and I/O errors. Chapter 15 has an out-of-memory sweep.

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

Next: [12. Generics and compile-time execution](12-comptime.md).
