# 6. Memory

W has no garbage collector. You allocate memory from an allocator and
free it yourself, as in C. Unlike C, a mistake doesn't corrupt memory:
using freed memory, or a local whose function has returned, is caught
at the access and reported as a trap. This chapter shows how to manage
memory in W, and what happens when you get it wrong.

## Allocators

Memory comes from an **allocator**, a capability of type `*Allocator`.
`main` gets the program's heap as `sys.alloc`, and a function that
allocates takes an allocator as a parameter, so the signature tells you
it allocates. The standard library follows this rule strictly: a std
function allocates only if it takes an `a: *Allocator`.

<!-- example: 06-memory/heap.w -->
```w
fmt  :: import "std/fmt"
list :: import "std/list"
mem  :: import "std/mem"

Point :: struct { x: int; y: int }

main :: fn(sys: *System) -> int {
    out := sys.stdout

    // One value on the heap. mem.new takes the initial value.
    p, err := mem.new(sys.alloc, Point.{ x = 1, y = 2 })
    if err != ok {
        return 1
    }
    defer mem.free(sys.alloc, p)

    // A slice of 8 zeroed ints.
    xs: []int                                 // mem.make's T comes from here
    xs, err = mem.make(sys.alloc, 8)          // assigns err again
    if err != ok {
        return 1
    }
    defer mem.free_slice(sys.alloc, xs)
    for &x, i in xs {
        x.* = i * i
    }

    // A growable array; it keeps its allocator, and release frees it.
    squares: list.List(int) = list.init(sys.alloc)
    defer list.release(&squares)
    for x in xs {
        if x % 2 == 0 {
            if list.push(&squares, x) != ok {
                return 1
            }
        }
    }
    _ = fmt.print(out, "p = (%, %), xs[7] = %\n", p.x, p.y, xs[7])
    _ = fmt.print(out, "% even squares, the last is %\n",
                  list.count(&squares), list.last(&squares))
    return 0
}
```

<!-- output: 06-memory/heap.out -->
```console
$ w1 run heap.w
p = (1, 2), xs[7] = 49
4 even squares, the last is 36
```

- `mem.new(a, v)` allocates one value and initialises it with `v`; it
  returns a `*T`.
- `mem.make(a, n)` allocates a zeroed slice of `n` elements; it
  returns a `[]T`. `T` comes from the variable the slice is stored into,
  so `xs: []int` is declared first (chapter 12).
- Allocation can fail, so both return an `Error` (`mem.OutOfMemory`)
  that you must handle. The second call assigns the same `err` again
  with `=`: `xs` and `err` are both declared already.
- `mem.free` and `mem.free_slice` give the memory back.
- `list.List(T)` stores the allocator it was made with, so freeing it
  is `list.release(&l)`. The standard library is consistent about these
  names: `release` for objects that keep their allocator, `free(a, v)`
  for values that don't.
- W has no methods and no indexing of a `List`: `list.get(&l, i)`,
  `list.last(&l)` and `list.set(&l, i, v)` read and write elements, and
  `list.items(&l)` is the elements as a slice, so
  `list.items(&l)[i].count += 1` updates one in place (until the list
  grows).

## `defer`

`defer s` runs `s` when the enclosing **block** is left, by any path:
the end of the block, `break`, `continue` or `return`. Several defers
run in reverse order. Writing the `free` right after the allocation
that it undoes is the W idiom: you can see at a glance that every
allocation is paired, and no early return can skip it.

<!-- example: 06-memory/defer.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    out := sys.stdout
    for i in 0..2 {
        defer _ = fmt.print(out, "  leave iteration %\n", i)
        defer _ = fmt.print(out, "  (deferred second, runs first)\n")
        _ = fmt.print(out, "iteration %\n", i)
        if i == 1 {
            _ = fmt.print(out, "  returning early\n")
            return 0
        }
    }
    return 0
}
```

<!-- output: 06-memory/defer.out -->
```console
$ w1 run defer.w
iteration 0
  (deferred second, runs first)
  leave iteration 0
iteration 1
  returning early
  (deferred second, runs first)
  leave iteration 1
```

The scope is the block, not the function (unlike Go's `defer`): the
deferred prints of the loop body run at the end of each iteration.
A `defer` costs nothing at run time; the compiler copies the deferred
statement to each exit path.

A trap is not a way out of a block: it ends the program (or the test)
at once, and no defers run. A trap means a bug, and code that cleans up
after a bug would run on state that is already wrong.

## Checked references

Every pointer and slice in W carries, besides the address, the
*generation* of the memory it refers to. Each allocation has a small
header holding its current generation; freeing the allocation increases
it. Each access through a reference compares the two, which takes a
handful of instructions, and traps if they differ:

<!-- example: 06-memory/uaf.w -->
```w
fmt :: import "std/fmt"
mem :: import "std/mem"

Node :: struct { value: int; next: ?*Node }

main :: fn(sys: *System) -> int {
    n, err := mem.new(sys.alloc, Node.{ value = 42 })
    if err != ok {
        return 1
    }
    alias := n
    _ = fmt.print(sys.stdout, "value = %\n", alias.value)
    mem.free(sys.alloc, n)
    _ = fmt.print(sys.stdout, "value = %\n", alias.value)    // use after free
    return 0
}
```

<!-- output: 06-memory/uaf.out -->
```console
$ w1 run uaf.w
value = 42
trap: stale: reference expects generation 1, heap header has generation 2
  at uaf.w:14:46 in main.main
[exit status 134]
```

`alias` is a copy of `n`, and both went stale at the moment of the
`mem.free`. So did every pointer into the middle of the node, and every
slice of it: they all share the allocation's header. An allocator never
hands out memory again under a generation an old reference could
expect, so a stale reference can't read a newer object by accident.

The trap report has the same shape as every other: the kind (`stale`),
what was found (`heap header has generation 2`), and the exact position,
line 14, column 46: `alias.value`.

Safe W code can't make a reference any other way than from an
allocation or a variable: there is no pointer arithmetic, no conversion
from integers to pointers, and no untagged union. That's why checking
generations is enough.

## References to locals

In C, returning the address of a local compiles, and using it is
undefined behaviour; Rust rejects it. W allows it, and checks it:

<!-- example: 06-memory/escape.w -->
```w
fmt :: import "std/fmt"

counter :: fn() -> *int {
    n := 0
    return &n          // allowed: the reference is checked
}

main :: fn(sys: *System) -> int {
    p := counter()
    _ = fmt.print(sys.stdout, "taking the address of a local is fine\n")
    p.* += 1           // but counter's frame is gone
    return 0
}
```

<!-- output: 06-memory/escape.out -->
```console
$ w1 run escape.w
taking the address of a local is fine
trap: stale: reference expects generation 1, frame header has generation 2 (the local's frame has ended)
  at escape.w:11:5 in main.main
[exit status 134]
```

A local whose address is taken lives in memory with a generation, like
a heap allocation, and that generation increases when the function
returns. A reference that outlives the local is simply stale. This needs
no escape analysis and no lifetime annotations. The cost is small: only
locals whose address is taken are kept in memory this way, and the
others stay in registers as usual. (Spec §14.6 has the mechanism.)

## Arenas

Freeing many small objects one by one is slow and easy to get wrong. An
**arena** hands out memory from large chunks and frees it all at once.
It is just another allocator, so any code that takes an `*Allocator`
can use one.

<!-- example: 06-memory/arena.w -->
```w
fmt  :: import "std/fmt"
list :: import "std/list"
mem  :: import "std/mem"

// Collects the lengths of the words of a line, in memory from a.
word_lengths :: fn(a: *Allocator, line: string) -> (list.List(int), Error) {
    lengths: list.List(int) = list.init(a)
    n := 0
    for c in line {
        if c == ' ' {
            if n > 0 {
                err := list.push(&lengths, n)
                if err != ok { return _, err }
            }
            n = 0
        } else {
            n += 1
        }
    }
    if n > 0 {
        err := list.push(&lengths, n)
        if err != ok { return _, err }
    }
    return lengths, ok
}

main :: fn(sys: *System) -> int {
    lines := [_]string.{ "the quick brown fox", "jumps over", "the lazy dog" }
    ar := mem.arena(sys.alloc, 4096)
    defer mem.arena_release(&ar)
    a := mem.arena_allocator(&ar)

    first : []int
    for line, i in lines {
        lengths, err := word_lengths(&a, line)
        if err != ok { return 1 }
        _ = fmt.print(sys.stdout, "% words, the first has % letters\n",
                      list.count(&lengths), list.get(&lengths, 0))
        if i == 0 { first = list.items(&lengths) }
        mem.arena_reset(&ar)       // frees everything from this line at once
    }
    _ = fmt.print(sys.stdout, "%\n", first[0])
    return 0
}
```

<!-- output: 06-memory/arena.out -->
```console
$ w1 run arena.w
4 words, the first has 3 letters
2 words, the first has 5 letters
3 words, the first has 3 letters
trap: stale: reference expects generation 1, heap header has generation 4
  at arena.w:42:38 in main.main
[exit status 134]
```

`main` needs two names for the arena: `ar` is the arena itself, its
chunks and its bookkeeping, and `a` is an `Allocator`, the small
capability struct that every allocating function takes, whose `data`
points at `ar`:

```
    word_lengths(&a, line)
                  |
                  v
    a: Allocator               ar: mem.Arena               sys.alloc
    +----------------+         +---------------+           (the program's heap)
    | data ------------------> | parent ---------------->  +---------------+
    | alloc, free... |         | chunks ---+   |           | alloc, free...|
    +----------------+         +-----------|---+           +---------------+
                                           v
                                [chunk] -> [chunk]         memory from sys.alloc
```

Both must stay alive while the arena is used, which is why they are
locals of `main`. Chapter 9 explains what a capability struct is; every
allocator wrapper in the standard library (`mem.tracking`,
`testing.failing`) works the same way: a state, and an `Allocator` made
from a pointer to it.

`word_lengths` knows nothing about arenas. On failure it returns `_`
for the list: a placeholder for a result that has no meaningful value
(chapter 7).

Freeing a single object in an arena does nothing, and `mem.arena_reset`
increases the generation of every chunk, which invalidates every
reference into the arena at once: `first` still pointed into the first
line's list, and its use is caught. The standard library's allocating
functions are all written to be correct when `free` does nothing, so
they work in an arena.

More allocators and memory tools are in the standard library:

- `mem.tracking(parent)` wraps any allocator and counts live blocks and
  bytes; the tests of chapter 11 use the same idea to find leaks;
- `std/pool` stores values in slots and hands out compact *handles*
  instead of pointers, for graphs and other linked data; a handle to a
  removed value is detected the same way, by a generation.

## In short

- Memory comes from an `*Allocator`; a function that allocates takes
  one.
- `defer` runs at the end of the block, on every way out but a trap.
- Every reference carries a generation, so use after free and
  references to dead locals trap at the access.
- An arena frees everything at once, and `arena_reset` makes every old
  reference into it stale.

## Exercises

1. What does this do: make a slice of 4 ints, take `tail := xs[2..]`,
   free `xs`, then read `tail[0]`? Predict the report, then run it.
2. Write `duplicate(a: *Allocator, xs: []int) -> ([]int, Error)` and
   call it once with `sys.alloc` and once with an arena.

Solutions: [chapter 6](solutions.md#chapter-6).

Next: [7. Errors](07-errors.md).
