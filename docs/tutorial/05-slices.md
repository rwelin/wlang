# 5. Arrays, slices and strings

Most W code works on sequences through **slices**: views of elements
that live somewhere else. Strings are a kind of slice too, with one
extra promise: their bytes are always valid UTF-8.

## Arrays and slices

<!-- example: 05-slices/slices.w -->
```w
fmt :: import "std/fmt"

// Doubles every element in place: for &x gives a pointer to each.
double_all :: fn(xs: []int) {
    for &x in xs {
        x.* *= 2
    }
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    a := [5]int.{ 1, 2, 3, 4, 5 }     // an array: five ints, a value
    b := a                            // copies all five
    mid := a[1..4]                    // a slice: a view of a[1], a[2], a[3]
    double_all(mid)
    _ = fmt.print(out, "a = % % % % %\n", a[0], a[1], a[2], a[3], a[4])
    _ = fmt.print(out, "b = % % % % %\n", b[0], b[1], b[2], b[3], b[4])
    _ = fmt.print(out, "len(mid) = %, mid[0] = %\n", len(mid), mid[0])

    whole := a[..]                    // a[0..5]
    tail := whole[3..]                // a[3..5]
    _ = fmt.print(out, "tail has % elements, the last is %\n", len(tail), tail[len(tail) - 1])
    _ = fmt.print(out, "tail[2] = %\n", tail[2])
    return 0
}
```

<!-- output: 05-slices/slices.out -->
```console
$ w1 run slices.w
a = 1 4 6 8 5
b = 1 2 3 4 5
len(mid) = 3, mid[0] = 4
tail has 2 elements, the last is 5
trap: bounds: index 2 out of range for length 2
  at slices.w:23:41 in main.main
[exit status 134]
```

- `[5]int` is an **array**: five `int`s stored inline. Arrays are values,
  so `b := a` copies all of them, and `b` doesn't see later changes to
  `a`. `[_]int.{ … }` takes the length from the literal.
- `[]int` is a **slice**: a reference to elements plus a length. Slicing
  `a[1..4]` copies nothing; `mid` *views* `a[1]`, `a[2]` and `a[3]`, so
  `double_all(mid)` changed `a`. `a[..]` views the whole array,
  `whole[3..]` everything from index 3.
- `for x in xs` gives copies of the elements, `for x, i in xs` their
  indexes too, and `for &x in xs` a pointer to each element, through
  which the loop can change it.
- `len(s)` is the number of elements.
- A range `a..b` is half-open, from `a` up to but not including `b`,
  in a `for` as in a slice; in a slice either end may be left out.
  There is no inclusive form like Rust's `..=`.

After `mid := a[1..4]` and `double_all(mid)`, the memory looks like
this:

```
    a (an array: the ints themselves)       b (a copy)
    +---+---+---+---+---+                   +---+---+---+---+---+
    | 1 | 4 | 6 | 8 | 5 |                   | 1 | 2 | 3 | 4 | 5 |
    +---+---+---+---+---+                   +---+---+---+---+---+
          ^
          |
    mid (a slice: a reference and a length)
    +-----+-------+
    | ref | len 3 |
    +-----+-------+
```

Every index is checked against the length, so reading past the end is a
trap, never a read of whatever lies behind the array. The report says
which index and which length.

Slices have no capacity and can't grow. A growable array is a library
type, `list.List(T)` from `std/list`, which you meet in the next
chapter, because growing needs an allocator.

## Strings

A `string` is an immutable view of bytes that are always **valid UTF-8**.
The compiler checks literals, and every function that makes a string
from bytes checks them (`str.from_bytes`, chapter 8). So no code ever
has to wonder whether a string is valid.

<!-- example: 05-slices/strings.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    out := sys.stdout
    s := "Grüße, W"
    runes := 0
    for c in s {
        runes += 1
    }
    _ = fmt.print(out, "% bytes, % runes\n", len(s), runes)
    for c, i in s[0..6] {
        _ = fmt.print(out, "% at byte %\n", c, i)
    }
    _ = fmt.print(out, "s[0] is the byte %\n", s[0])

    if at := str.find(s, ", ") {
        _ = fmt.print(out, "before the comma: \"%\"\n", s[..at])
    }
    _ = fmt.print(out, "equal: %, starts with \"Gr\": %\n", s == "Grüße, W", str.starts_with(s, "Gr"))

    // Strings are immutable; build new ones with a str.Builder.
    // (The appends can fail with OutOfMemory; this example ignores it.)
    b := str.builder(sys.alloc)
    for i in 0..3 {
        if i > 0 {
            _ = str.append(&b, ", ")
        }
        _ = fmt.append(&b, "item %", i + 1)
    }
    joined := str.finish(&b)
    defer str.free(sys.alloc, joined)
    _ = fmt.print(out, "% (% bytes)\n", joined, len(joined))
    return 0
}
```

<!-- output: 05-slices/strings.out -->
```console
$ w1 run strings.w
10 bytes, 8 runes
G at byte 0
r at byte 1
ü at byte 2
ß at byte 4
s[0] is the byte 71
before the comma: "Grüße"
equal: true, starts with "Gr": true
item 1, item 2, item 3 (22 bytes)
```

- `len(s)` counts **bytes**: `ü` and `ß` take two each.
- `for c in s` iterates **runes**, decoding UTF-8 as it goes, and
  `for c, i in s` gives each rune's **byte** offset, so `i` skips 3
  after the two-byte `ü`. Go's `for i, c := range s` does the same;
  in Rust it is `s.char_indices()`.
- `s[i]` is a byte (`u8`; 71 is `G`), and a string's bytes can't be
  assigned.
- `s[a..b]` is a substring, a view without a copy; `==` compares
  contents.
- `std/str` has the basic string functions: `find`, `starts_with`,
  `compare`, `clone`, and the `Builder`.

`std/str` also takes strings apart without copying them. Its
iterators return views, one piece at a time:

<!-- example: 05-slices/pieces.w -->
```w
fmt :: import "std/fmt"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    out := sys.stdout
    // Iterators over the pieces of a string; each piece is a view.
    it := str.fields("  the quick   brown fox ")
    while w := str.fields_next(&it) {
        _ = fmt.print(out, "[%]", w)
    }
    _ = fmt.print(out, "\n")

    parts := str.split("a,b,,c", ",")
    while p := str.split_next(&parts) {
        _ = fmt.print(out, "<%>", p)
    }
    _ = fmt.print(out, "\n")

    key, value, found := str.cut("lang = W ", "=")
    _ = fmt.print(out, "% \"%\" \"%\"\n", found, str.trim(key), str.trim(value))
    _ = fmt.print(out, "% runes, ends with \"fox\": %\n",
                  str.rune_count("Grüße"), str.ends_with("brown fox", "fox"))
    return 0
}
```

<!-- output: 05-slices/pieces.out -->
```console
$ w1 run pieces.w
[the][quick][brown][fox]
<a><b><><c>
true "lang" "W"
5 runes, ends with "fox": true
```

`str.fields` splits at runs of white space, `str.split` at every
separator (so it yields the empty piece between `,,`), and `str.lines`
at line ends. Each iterator follows the same pattern: a constructor
that returns a small struct, and a `_next` function that returns the
next piece as an optional, so `while p := str.split_next(&parts)` stops
at the end. `str.cut` splits once and says whether it found the
separator; `str.trim` drops white space at both ends.

There is no `+` on strings: concatenation allocates, and W never
allocates behind your back. To build a string, append to a
`str.Builder`. It takes an **allocator** (`sys.alloc`, the program's
heap), and `str.finish` hands you the finished string, which you own and
free. `defer` schedules the `str.free` for the end of the block, so it
can't be forgotten on any path out. Chapter 6 is about both.
`fmt.append` is `fmt.print` into a builder.

Because a string is always valid UTF-8, slicing must cut at a
character boundary:

<!-- example: 05-slices/boundary.w -->
```w
fmt :: import "std/fmt"

main :: fn(sys: *System) -> int {
    s := "Grüße"
    for n in 1..5 {
        _ = fmt.print(sys.stdout, "first % bytes: %\n", n, s[..n])
    }
    return 0
}
```

<!-- output: 05-slices/boundary.out -->
```console
$ w1 run boundary.w
first 1 bytes: G
first 2 bytes: Gr
trap: string boundary: index 3 is not on a code point boundary
  at boundary.w:6:60 in main.main
[exit status 134]
```

Byte 3 is the middle of `ü`, so `s[..3]` would not be valid UTF-8, and
it traps (`string boundary`) instead of producing a broken string.

Strings and byte slices are separate types with no implicit conversion
between them. Files and streams deal in `[]u8`; you turn bytes into a
string with `str.from_bytes`, which checks them and can fail.

## In short

- An array `[N]T` is a value; a slice `[]T` is a view with a length.
- Every index is bounds-checked; ranges `a..b` are half-open.
- A `string` is immutable, valid UTF-8; `len` counts bytes, `for`
  iterates runes, and slicing must cut at a rune boundary.
- `std/str` has the string functions and the `Builder`; there is no
  `+` on strings.

## Exercises

1. Write `is_palindrome(s: string) -> bool` for ASCII text, with
   indexing.
2. Write `join(a: *Allocator, parts: []string, sep: string)` with a
   `str.Builder`, and free the builder on every error path.

Solutions: [chapter 5](solutions.md#chapter-5).

Next: [6. Memory](06-memory.md).
