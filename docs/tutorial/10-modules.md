# 10. Modules and the standard library

Programs grow beyond one file. W's unit of organisation is the
**module**: a directory of `.w` files that share one namespace. This
chapter builds a program with a module of its own, shows how `pub`
draws the line between a module and its users, and then tours the
standard library.

## A program in a directory

A program can be a directory. Its `.w` files form the **root module**,
which holds `main`, and each subdirectory you import is another module:

```
shop/
  main.w          the root module
  stock/
    stock.w       the module "stock"
```

<!-- example: 10-modules/shop/stock/stock.w -->
```w
// The stock of a shop: how many of each item are left.

list :: import "std/list"

pub OutOfStock :: error "not enough items in stock"

pub Item :: struct {
    pub name: string
    count:    int          // internal: only this module can change it
}

pub Stock :: struct {
    items: list.List(Item)
}

pub init :: fn(a: *Allocator) -> Stock {
    return .{ items = list.init(a) }
}

pub release :: fn(s: *Stock) {
    list.release(&s.items)
}

pub add :: fn(s: *Stock, name: string, count: int) -> Error
    requires count > 0
{
    for &it in list.items(&s.items) {
        if it.name == name {
            it.count += count
            return ok
        }
    }
    return list.push(&s.items, .{ name = name, count = count })
}

pub take :: fn(s: *Stock, name: string, count: int) -> Error
    requires count > 0
{
    for &it in list.items(&s.items) {
        if it.name == name && it.count >= count {
            it.count -= count
            return ok
        }
    }
    return OutOfStock
}

pub count :: fn(s: *Stock, name: string) -> int {
    for it in list.items(&s.items) {
        if it.name == name { return it.count }
    }
    return 0
}
```

<!-- example: 10-modules/shop/main.w -->
```w
fmt   :: import "std/fmt"
stock :: import "stock"

main :: fn(sys: *System) -> int {
    s := stock.init(sys.alloc)
    defer stock.release(&s)
    if stock.add(&s, "apple", 5) != ok { return 1 }
    if stock.add(&s, "pear", 2) != ok { return 1 }
    orders := [_]int.{ 3, 3 }
    for n in orders {
        err := stock.take(&s, "apple", n)
        _ = fmt.print(sys.stdout, "take % apples: %\n", n, error_message(err))
    }
    _ = fmt.print(sys.stdout, "apples left: %, pears left: %\n",
                  stock.count(&s, "apple"), stock.count(&s, "pear"))
    return 0
}
```

<!-- output: 10-modules/shop.out -->
```console
$ w1 run shop
take 3 apples: no error
take 3 apples: not enough items in stock
apples left: 2, pears left: 2
```

- `stock :: import "stock"` is a constant like any other. A path that
  starts with `std/` names a standard module; any other path is a
  directory relative to the **project directory**: the program's
  directory, or the directory of a single-file program.
- Everything a module declares is internal to it unless marked `pub`.
- All files of a module share one namespace, and the order of
  declarations doesn't matter: a function can call one declared further
  down, or in another file of the module.
- The namespace includes the imports: an import in one file of a module
  is visible in all of them, and another file must not import the same
  module again. (Go programmers expect imports per file; in W they are
  module declarations like any other.)
- A module's **main file** is the one named after its directory,
  `stock/stock.w`, and its first comment is the module's documentation.

`error_message(ok)` is `"no error"`, which is what the first line of
the output shows.

`Stock` is created by `stock.init` and torn down by `stock.release`,
the same naming as `list.init` and `list.release`. Plain functions,
named consistently, do what constructors, destructors and methods do
elsewhere.

## `pub` on fields

`pub` applies to each **field** separately, independently of the
struct. `Item` is public, its `name` field is public, but its `count`
is internal, so only `stock` can change it; `Stock`'s only field is
internal, so `Stock` is opaque. Here is a program that tries to get
around that:

<!-- example: 10-modules/peek.w -->
```w
stock :: import "shop/stock"
list  :: import "std/list"

plum :: fn() -> stock.Item {
    return stock.Item.{ name = "plum", count = 100 }
}

kinds :: fn(s: *stock.Stock) -> int {
    return list.count(&s.items)
}

main :: fn(sys: *System) -> int {
    return 0
}
```

<!-- output: 10-modules/peek.out -->
```console
$ w1 check peek.w
peek.w:5:12: error[E0315]: outside its module, a struct with internal fields has only the empty literal
        return stock.Item.{ name = "plum", count = 100 }
               ^
peek.w:9:26: error[E0314]: the field 'items' is internal to its module
        return list.count(&s.items)
                             ^
[exit status 1]
```

Outside its module, a struct with internal fields can't be built with a
literal (except the empty one, `.{}`, which gives zero values), and its
internal fields can't be read or written. So a module can keep its
invariants: no other code can make an `Item` with a negative count.
This is all the encapsulation W has, and all it needs: no classes and
no `private` sections, just a module and the fields it exports.

The two errors are in different functions, and both are reported.
Within one function, w1 stops at the first error that later errors
could be consequences of, such as a type error, so it never reports a
cascade. Errors that can't cause others, such as an ignored `Error`,
don't stop it: three ignored errors followed by a type error are all
four reported. (Spec §0.4 has the rule, for *units*: a
function body, a module-scope declaration and so on.)

## The standard library

The standard library ships as W source in `std/`, and its reference is
[docs/std](../std/README.md), generated from the doc comments. The
modules you will use first:

| module | for |
|---|---|
| `std/fmt` | `fmt.print`, `fmt.append`, `fmt.sprint`; `pad`, `hex`, `fixed` for layout |
| `std/io` | `Reader`, `Writer`: byte streams |
| `std/fs` | files and directories through `sys.fs` |
| `std/str` | `Builder`, `find`, `cut`, `trim`, `split`, `fields`, `lines`, `parse_int`, `parse_float`, conversions from bytes |
| `std/mem` | `new`, `make`, `free`, arenas, the tracking allocator |
| `std/list` | `List(T)`, the growable array |
| `std/map` | `Map(K, V, hash)`, the hash map |
| `std/sort` | sorting and binary search, generic over the element type |
| `std/pool` | generational handles for linked data |
| `std/bufio` | buffered input and output: `read_line`, `flush` |
| `std/unicode` | properties of code points: `is_letter`, `to_lower` |
| `std/path`, `std/hash` | slash-separated paths; hashes and checksums |
| `std/time`, `std/proc` | the clock, dates; the environment and child processes |
| `std/cli`, `std/log` | command-line flags and a usage text; levelled log lines |
| `std/check`, `std/testing` | test assertions that show their operands; a failing allocator, a faulty reader and fakes (chapter 11) |
| `std/meta`, `std/ast`, `std/lint` | types and code as data (chapters 12 and 13) |
| `std/derive`, `std/enums`, `std/flags`, `std/soa` | macros that declare code from a type (chapter 13) |
| `std/prof` | profiling zones and counters (chapter 14) |

Also in std: `std/math` and `std/bits` (exact float and bit
operations), `std/pqueue` (a priority queue), `std/encoding` (hex,
base64, UTF-16), `std/bin` (binary fields and varints), `std/random`,
`std/diag` (diagnostic sinks for tools), `std/thread` (only a stub
today) and the low-level `std/raw` and `std/c`.

## Collections

Three generic modules do most of the everyday work: `list.List(T)`, the
growable array, `map.Map(K, V, ops)`, the hash map, and `std/sort`.
Here they count the words of a text:

<!-- example: 10-modules/tally.w -->
```w
fmt  :: import "std/fmt"
list :: import "std/list"
map  :: import "std/map"
sort :: import "std/sort"
str  :: import "std/str"

main :: fn(sys: *System) -> int {
    text := "the cat and the dog and the bird"

    // word -> count; the keys are views of text, which outlives the map
    counts: map.Map(string, int, map.STRING) = map.init(sys.alloc)
    defer map.release(&counts)
    // the distinct words, in the order they first appear
    words: list.List(string) = list.init(sys.alloc)
    defer list.release(&words)

    total := 0
    it := str.fields(text)
    while w := str.fields_next(&it) {
        total += 1
        if n := map.get_ptr(&counts, w) {
            n.* += 1                                 // a pointer into the map
            continue
        }
        if map.put(&counts, w, 1) != ok { return 1 }
        if list.push(&words, w) != ok { return 1 }
    }
    _ = fmt.print(sys.stdout, "% words, % distinct, the first is \"%\"\n",
                  total, map.count(&counts), list.get(&words, 0))

    sort.sort(list.items(&words), sort.less_string)  // sorts the list in place
    for w in list.items(&words) {
        _ = fmt.print(sys.stdout, "% %\n", fmt.pad(-6, w), unwrap(map.get(&counts, w)))
    }
    return 0
}
```

<!-- output: 10-modules/tally.out -->
```console
$ w1 run tally.w
8 words, 5 distinct, the first is "the"
and    2
bird   1
cat    1
dog    1
the    3
```

- `map.Map(string, int, map.STRING)` is a map from strings to ints.
  Its third argument, `map.STRING`, says how to hash and compare the
  keys; `map.INT` is the one for `int` keys. `map.init(a)` and
  `list.init(a)` take their types from the variable they initialise.
- `map.get` returns a copy of the value as an optional, and
  `map.get_ptr` a pointer to it, through which `n.* += 1` changes the
  value in the map. The pointer is checked like any other: it goes
  stale once the map grows or is released.
- `map.put` and `list.push` allocate, so they can fail.
- `list.items(&l)` is the list's elements as a slice, valid until the
  list next grows. `sort.sort(xs, less)` sorts a slice in place, with
  `less` as a compile-time argument (chapter 12); `sort.less_string`
  and `sort.less_int` are the usual orders.
- A container never owns the strings you put in it: here the keys are
  views of `text`. When the keys must outlive their source, copy them
  with `str.clone` and free them yourself, as chapter 15 does.

Each module follows the conventions of
[std/STYLE.md](../../std/STYLE.md), which are worth adopting in your own
modules too. The ones you have met so far:

- a function allocates only if it takes an `*Allocator`, and no std
  function takes the whole `*System`;
- the capabilities come first in a parameter list, then the allocator,
  then the inputs: `fs.read_all(f, a, path)`;
- a constructor is named for its type (`str.builder`, `mem.arena`);
  generic containers use `init(a)`, which takes its type from the
  variable it initialises; `release` tears down an object
  that keeps its allocator, `free(a, v)` frees a value that doesn't;
- the errors are the common ones of `std/core` wherever they fit, and a
  module with an error detail has a `show` function.

Each page in `docs/std` gives the signatures with their contracts, so
the reference also tells you what a function requires of you.

## In short

- A module is a directory; its files share one namespace, imports
  included.
- `pub` exports declarations and fields one by one; a struct with
  internal fields is opaque outside its module.
- w1 reports the errors of every function, up to the first one that
  could cause others.
- `list`, `map` and `sort` are the everyday collections; they don't
  own what you store in them.

## Exercises

1. Count the letters of `"mississippi"` with a `map.Map(int, int,
   map.INT)` keyed by code point, and print them in order.
2. Write `dedupe(a, xs: []string)` that returns the distinct strings in
   the order they first appear, using a map as a set.

Solutions: [chapter 10](solutions.md#chapter-10).

Next: [11. Tests](11-tests.md).
