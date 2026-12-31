# 14. Project: a word-frequency tool

This chapter builds a complete program, `wf`, which prints the most
frequent words of some text files or of its standard input. It uses
most of what the earlier chapters introduced: a module with an opaque
type, an iterator, a map and a list, a generic function with a
contract, error details across layers, and tests that check for leaks.

```
wf/
  main.w              the command: arguments, files, output
  words/
    words.w           splitting text into words, counting, sorting
    words_test.w      the module's tests
```

## Running it

The chapter's directory has a poem by Edward Lear, and a file that is
not UTF-8:

<!-- output: 14-project/wf.out -->
```console
$ w1 run wf -n 5 lear.txt
5 a
5 pussy
4 are
4 the
4 you
(67 words)
$ printf 'to be or not to be\n' | w1 run wf -n 3
2 be
2 to
1 not
(6 words)
$ w1 run wf -n 3 lear.txt latin1.txt missing.txt
wf: latin1.txt: byte 3: invalid UTF-8
wf: open missing.txt: not found
5 a
5 pussy
4 are
(67 words)
[exit status 1]
$ w1 run wf -n x
usage: wf [-n N] [FILE...]
[exit status 2]
$ w1 test --all wf
test "words are runs of letters" ... ok
test "counting ignores case" ... ok
test "top sorts by count, then alphabetically" ... ok
3 passed, 0 failed
```

## The `words` module

<!-- example: 14-project/wf/words/words.w -->
```w
// Words of a text, and how often each occurs.

list :: import "std/list"
map  :: import "std/map"
mem  :: import "std/mem"
str  :: import "std/str"

// ---- splitting a text into words ----------------------------------------

// An iterator over the words of a text: runs of letters, digits and
// apostrophes, where every non-ASCII rune counts as a letter.
pub Words :: struct {
    text: string
    pos:  int
}

// Returns an iterator over the words of text.
pub words :: fn(text: string) -> Words {
    return .{ text = text, pos = 0 }
}

is_word_rune :: fn(r: rune) -> bool {
    return (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') ||
           (r >= '0' && r <= '9') || r == '\'' || r >= 0x80
}

// Returns the next word, a view of the text, or none at the end.
pub next :: fn(it: *Words) -> ?string {
    start := -1
    while it.pos < len(it.text) {
        r, size := str.decode(it.text, it.pos)
        if is_word_rune(r) {
            if start < 0 { start = it.pos }
        } else if start >= 0 {
            return it.text[start..it.pos]
        }
        it.pos += size
    }
    if start >= 0 {
        return it.text[start..]
    }
    return none
}

// ---- counting ---------------------------------------------------------------

pub Entry :: struct {
    pub word:  string
    pub count: int
}

// The number of times each word occurs, ignoring ASCII case.
pub Counter :: struct {
    alloc:   *Allocator
    entries: list.List(Entry)                       // owns the words
    index:   map.Map(string, int, map.hash_string)  // word -> entry
    total:   int
}

// Returns an empty counter that allocates from a; free it with release.
pub counter :: fn(a: *Allocator) -> Counter {
    return .{
        alloc = a,
        entries = list.init(Entry, a),
        index = map.init(string, int, map.hash_string, a),
    }
}

// Frees c's memory.
pub release :: fn(c: *Counter) {
    for e in list.items(&c.entries) {
        str.free(c.alloc, e.word)
    }
    list.release(&c.entries)
    map.release(&c.index)
}

// Returns word in lower case, in memory from a.
lower :: fn(a: *Allocator, word: string) -> (string, Error) {
    b := str.builder(a)
    for r in word {
        lr := r
        if r >= 'A' && r <= 'Z' { lr = cast(rune, cast(u32, r) + 32) }
        err := str.append_rune(&b, lr)
        if err != ok {
            str.builder_release(&b)
            return _, err
        }
    }
    return str.finish(&b), ok
}

// Counts one occurrence of word.
pub add :: fn(c: *Counter, word: string) -> Error
    requires len(word) > 0
    ensures  c.total == old(c.total) + 1
{
    key, err := lower(c.alloc, word)
    if err != ok { return err }
    if i := map.get(&c.index, key) {
        str.free(c.alloc, key)                      // c has its own copy
        list.items(&c.entries)[i].count += 1
        c.total += 1
        return ok
    }
    err = list.push(&c.entries, .{ word = key, count = 1 })
    if err != ok {
        str.free(c.alloc, key)
        return err
    }
    err = map.put(&c.index, key, list.count(&c.entries) - 1)
    if err != ok {
        _ = list.pop(&c.entries)
        str.free(c.alloc, key)
        return err
    }
    c.total += 1
    return ok
}

// Counts every word of text.
pub add_text :: fn(c: *Counter, text: string) -> Error {
    it := words(text)
    while w := next(&it) {
        err := add(c, w)
        if err != ok { return err }
    }
    return ok
}

// Returns the number of words counted.
pub total :: fn(c: *Counter) -> int {
    return c.total
}

// Returns how often word occurred (in lower case).
pub count :: fn(c: *Counter, word: string) -> int {
    if i := map.get(&c.index, word) { return list.get(&c.entries, i).count }
    return 0
}

// ---- the most frequent words ------------------------------------------------

// More frequent first; equally frequent words in alphabetical order.
before :: fn(x: Entry, y: Entry) -> bool {
    if x.count != y.count { return x.count > y.count }
    return str.compare(x.word, y.word) < 0
}

is_sorted :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool) -> bool {
    for i in 1..len(xs) {
        if less(xs[i], xs[i - 1]) { return false }
    }
    return true
}

// Sorts xs by less, stably (insertion sort: for short slices).
sort :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool)
    ensures is_sorted(xs, less)
{
    for i in 1..len(xs) {
        x := xs[i]
        j := i
        while j > 0 && less(x, xs[j - 1]) {
            xs[j] = xs[j - 1]
            j -= 1
        }
        xs[j] = x
    }
}

// Returns at most n entries, the most frequent first, in memory from a;
// free the slice with mem.free_slice. The words are views into c.
pub top :: fn(c: *Counter, a: *Allocator, n: int) -> (entries: []Entry, err: Error)
    requires n >= 0
    ensures  len(entries) <= n
{
    all := list.items(&c.entries)
    sorted, err := mem.make(Entry, a, len(all))
    if err != ok { return _, err }
    mem.copy(sorted, all)
    sort(sorted, before)
    if len(sorted) <= n { return sorted, ok }
    result, err2 := mem.make(Entry, a, n)
    if err2 != ok {
        mem.free_slice(a, sorted)
        return _, err2
    }
    mem.copy(result, sorted[..n])
    mem.free_slice(a, sorted)
    return result, ok
}
```

**The iterator.** `Words` holds the text and a position, and `next`
returns the next word as a **view** of the text, a substring that copies
nothing, or `none` at the end. A caller loops with
`while w := next(&it) { … }`. This is the shape of every iterator in W
(and in the standard library): a struct, a constructor named for what
it yields, and a `next` that returns an optional. `str.decode` decodes
the rune at a byte offset and returns its size, so the loop can step
through UTF-8 by hand; cutting at ASCII characters keeps every slice on
a code point boundary.

The rule for what makes a word is deliberately simple: ASCII letters,
digits and apostrophes, and every non-ASCII rune. That puts `é` inside
words, but an em dash too; telling them apart needs Unicode tables,
which this chapter leaves out.

**The counter.** `Counter`'s fields are all internal: users create it
with `counter`, feed it with `add_text`, ask with `count`, `total` and
`top`, and free it with `release`. It keeps every distinct word once, as
an `Entry` in a `list.List`, and a `map.Map` from each word to its
entry's index. The list **owns** the strings; the map's keys are the
same strings, so `release` frees each word once.

`add` lower-cases its word into a new string (`str.Builder` with
`append_rune`), then looks it up. If the word is known, it frees the new
copy and increments the entry. Its `ensures` clause states the one
thing every call does, whatever path it takes: `total` goes up by one.

Every allocating path cleans up after a failure: if `list.push` or
`map.put` returns `OutOfMemory`, `add` frees the key (and takes the
entry back off the list) before it returns the error, so the counter is
unchanged. That is the standard library's rule too, and it is what lets
a caller continue after an error.

**Sorting.** `sort` is generic over the element type and takes the
comparison as a compile-time parameter, `$less`. That makes each call
of `less` a direct call, and keeps `is_sorted` pure, so the postcondition
`ensures is_sorted(xs, less)` can call it. A function *value* could not
be called there, because a call through a function value could do
anything. Insertion sort is quadratic, which is fine for the few
thousand distinct words of a text, and the contract checks the result
on every call.

`top` copies the entries, sorts them and returns at most `n` of them in
memory from the caller's allocator. Its doc comment says what a caller
must know: how to free the result (`mem.free_slice`), and that the
words are views into the counter, valid while it lives.

## The tests

<!-- example: 14-project/wf/words/words_test.w -->
```w
check :: import "std/check"

test "words are runs of letters" {
    it := words("Don't panic—the café's open, 24/7!")
    expected := [_]string.{ "Don't", "panic—the", "café's", "open", "24", "7" }
    for want in expected {
        @check.eq(unwrap(next(&it)), want)
    }
    @check.eq(next(&it) == none, true)
}

test "counting ignores case" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "The cat saw the other cat. THE END"), ok)
    @check.eq(total(&c), 8)
    @check.eq(count(&c, "the"), 3)
    @check.eq(count(&c, "cat"), 2)
    @check.eq(count(&c, "dog"), 0)
}

test "top sorts by count, then alphabetically" (sys: *System) {
    c := counter(sys.alloc)
    defer release(&c)
    @check.eq(add_text(&c, "b a c b a b"), ok)
    top2, err := top(&c, sys.alloc, 2)
    @check.eq(err, ok)
    defer mem.free_slice(sys.alloc, top2)
    @check.eq(len(top2), 2)
    @check.eq(top2[0].word, "b")
    @check.eq(top2[1].word, "a")
    @check.eq(top2[1].count, 2)
}
```

`words_test.w` is another file of the module `words`, so the tests can
call `count` and `words` directly and see internal declarations. All
files of a module share one namespace, imports included: this file uses
`mem`, imported by `words.w`, and importing it again would be an error.
The tests that take `sys` check for leaks, so `release` and the
`mem.free_slice` of `top`'s result are tested too.

## The command

<!-- example: 14-project/wf/main.w -->
```w
// wf: prints the most frequent words of its input.
//
//     wf [-n N] [FILE...]
//
// With no FILE, wf reads standard input.

fmt   :: import "std/fmt"
fs    :: import "std/fs"
io    :: import "std/io"
mem   :: import "std/mem"
str   :: import "std/str"
words :: import "words"

pub Usage :: error "usage: wf [-n N] [FILE...]"

Options :: struct {
    top:   int
    files: []string
}

parse_count :: fn(s: string) -> (int, Error) {
    if len(s) == 0 || len(s) > 6 { return _, Usage }
    n := 0
    for c in s {
        if c < '0' || c > '9' { return _, Usage }
        n = n * 10 + cast(int, cast(u32, c) - '0')
    }
    return n, ok
}

parse_args :: fn(args: []string) -> (Options, Error) {
    opts := Options.{ top = 10, files = args }
    if len(args) >= 1 && args[0] == "-n" {
        if len(args) < 2 { return _, Usage }
        n, err := parse_count(args[1])
        if err != ok { return _, err }
        opts.top = n
        opts.files = args[2..]
    }
    return opts, ok
}

// Reads all of r, in memory from a.
read_stream :: fn(r: *io.Reader, a: *Allocator) -> ([]u8, Error) {
    data : []u8                        // empty: mem.grow can start from it
    buf : [4096]u8
    while true {
        n, err := io.read(r, buf[..])
        if err == ok && n == 0 {
            return data, ok
        }
        more := data
        if err == ok {
            more, err = mem.grow(a, data, len(data) + n, 0)
        }
        if err != ok {
            mem.free_slice(a, data)
            return _, err
        }
        mem.copy(more[len(data)..], buf[..n])
        data = more
    }
}

// Where counting failed: reading a file, decoding its text, or another
// step (the zero value).
pub Detail :: union {
    other
    read: fs.Detail
    text: str.Utf8Detail
}

show :: fn(w: *io.Writer, err: Error, name: string, d: Detail) -> Error {
    switch d {
    case .read(r): return fs.show(w, err, r)
    case .text(u): return fmt.print(w, "%: byte %: %", name, u.offset, error_message(err))
    case .other:   return fmt.print(w, "%: %", name, error_message(err))
    }
}

// Counts the words of data, which is named name.
count_bytes :: fn(c: *words.Counter, a: *Allocator, data: []u8) -> Error(Detail) {
    text, err, ud := str.from_bytes(a, data)
    if err != ok { return err, .text(ud) }
    defer str.free(a, text)
    return words.add_text(c, text)
}

count_file :: fn(c: *words.Counter, sys: *System, path: string) -> Error(Detail) {
    data, err, d := fs.read_all(sys.fs, sys.alloc, path)
    if err != ok { return err, .read(d) }
    defer mem.free_slice(sys.alloc, data)
    return count_bytes(c, sys.alloc, data)
}

count_stdin :: fn(c: *words.Counter, sys: *System) -> Error(Detail) {
    data, err := read_stream(sys.stdin, sys.alloc)
    if err != ok { return err }
    defer mem.free_slice(sys.alloc, data)
    return count_bytes(c, sys.alloc, data)
}

main :: fn(sys: *System) -> int {
    opts, err := parse_args(sys.args[1..])
    if err != ok {
        _ = fmt.print(sys.stderr, "%\n", error_message(err))
        return 2
    }
    c := words.counter(sys.alloc)
    defer words.release(&c)
    status := 0
    if len(opts.files) == 0 {
        cerr, d := count_stdin(&c, sys)
        if cerr != ok {
            _ = show(sys.stderr, cerr, "-", d)
            _ = io.write_str(sys.stderr, "\n")
            return 1
        }
    }
    for path in opts.files {
        cerr, d := count_file(&c, sys, path)
        if cerr != ok {
            _ = io.write_str(sys.stderr, "wf: ")
            _ = show(sys.stderr, cerr, path, d)
            _ = io.write_str(sys.stderr, "\n")
            status = 1
        }
    }
    top, terr := words.top(&c, sys.alloc, opts.top)
    if terr != ok { return 1 }
    defer mem.free_slice(sys.alloc, top)
    for e in top {
        _ = fmt.print(sys.stdout, "% %\n", e.count, e.word)
    }
    _ = fmt.print(sys.stdout, "(% words)\n", words.total(&c))
    return status
}
```

- `main` handles the arguments and the output, and gives every other
  function only the capabilities it needs: `count_file` reads through
  `sys.fs`, `read_stream` through a reader.
- `parse_args` returns an `Options` or `Usage`. `main` prints the
  message and returns 2, the conventional exit status for a usage error.
- `read_stream` reads standard input to its end, growing its buffer
  with `mem.grow` (which can start from an empty slice).
- `count_bytes` turns bytes into a string with `str.from_bytes`, which
  rejects invalid UTF-8 with the offset of the first bad byte. The
  string must be valid for the word iterator's slicing to be safe, and
  the type system guarantees it is.
- `Detail` is the detail of the counting functions: which step failed,
  with the callee's own detail as payload. Its first variant has no
  payload, so the zero value, which a caller gets for an error returned
  without a detail (an `OutOfMemory` from `add_text`), is `.other`.
  `return words.add_text(c, text)` forwards an `Error` without a detail
  from a function that returns `Error(Detail)`, which chapter 7 showed
  is allowed: there is no detail to lose.
- A file that can't be read doesn't stop the program: `main` reports
  it, counts the other files, and exits with 1.

## What the checks caught

The first version of `add` looked like this:

```w
    if n := map.get(&c.counts, key) {
        str.free(c.alloc, key)                      // the map has its own copy
        c.total += 1
        return map.put(&c.counts, key, n + 1)
    }
```

It frees the string `key` and then passes it to `map.put`, a classic
use after free. In C it might well have worked, until it didn't. The
first test run said:

```console
$ w1 test --all wf
test "words are runs of letters" ... ok
test "counting ignores case" ... FAIL
trap: stale: reference expects generation 1, heap header has generation 2
  at std/map/map.w:61:28 in std/map.hash_string
```

The trap is in the standard library, where the stale string was first
read, but it names the kind of bug exactly: a string was used after it
was freed, and `add` has only one `str.free`. The version above, in
which the list owns the words, is the fix.

## Where to go from here

Things to try with `wf`:

- add a `-i` option that keeps case, by passing a flag through to the
  counter;
- replace the insertion sort with a merge sort, keeping the
  postcondition: it will tell you if you get it wrong;
- build it with `w1 build --target=linux-aarch64` or `--target=c` and
  run it on a large file;
- write a fake `io.Reader` and test `read_stream` with input that
  arrives in small pieces.

For the parts of W this tutorial only touched, read
[the Tour](../tour/README.md) for an overview with every feature, the
[standard library reference](../std/README.md), and the
[specification](../spec.md) when you need the exact rule.
