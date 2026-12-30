# std/path

Slash-separated paths. They are spelled as POSIX and the `Fs`
capability spell them. The functions are lexical: they look at the text only, never at a
file system, so ".." after a symbolic link is not resolved. `base`,
`dir` and `ext` return views; `clean` and `join` allocate. `match`
matches shell-style patterns.

Errors: `InvalidData` for a malformed pattern, with a `Detail`;
`OutOfMemory`.

```w
p := "src/lib/parse.w"
assert(path.dir(p) == "src/lib" && path.base(p) == "parse.w" && path.ext(p) == ".w")
```

Declarations: [`InvalidData`](#invaliddata) · [`Writer`](#writer) · [`is_abs`](#is_abs) · [`base`](#base) · [`dir`](#dir) · [`ext`](#ext) · [`clean`](#clean) · [`join`](#join) · [`Detail`](#detail) · [`show`](#show) · [`match`](#match)

## `InvalidData`

```w
pub InvalidData :: core.InvalidData
```

A pattern is malformed.

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `is_abs`

```w
pub is_abs :: fn(p: string) -> bool
```

Reports whether p is absolute (starts with "/").

Pure.

## `base`

```w
pub base :: fn(p: string) -> string
```

Returns the last element of p: base("a/b.w") is "b.w", base("a/b/") is
"b", base("/") is "/" and base("") is ".".

The result is a view into p (or a constant). Pure.

## `dir`

```w
pub dir :: fn(p: string) -> string
```

Returns p without its last element and the slashes before it:
dir("a/b/c") is "a/b", dir("a") is ".", dir("/a") is "/", dir("a//b/")
is "a" (as POSIX dirname).

The result is a view into p (or a constant). Pure.

## `ext`

```w
pub ext :: fn(p: string) -> string
```

Returns the extension of the last element of p: from its last "." on,
or "" if it has none: ext("a/b.tar.gz") is ".gz", ext("a.d/b") is "".

The result is a view into p. Pure.

## `clean`

```w
pub clean :: fn(a: *Allocator, p: string) -> (string, Error)
```

Returns the shortest path that names what p names, lexically: one
slash between elements, no "." elements, no ".." after an element that
is not "..", and no ".." at the start of an absolute path; "." for an
empty result. clean("a//b/./../c/") is "a/c", clean("/../x") is "/x".

In a new allocation from a: free it with `str.free`. Errors:
`OutOfMemory`.

## `join`

```w
pub join :: fn(a: *Allocator, parts: ..string) -> (string, Error)
```

Returns the elements of parts joined with "/" and cleaned (`clean`);
empty parts are left out, and "" if all are empty: join(a, "a", "../b",
"c/") is "b/c".

In a new allocation from a: free it with `str.free`. Errors:
`OutOfMemory`.

Example:

```w
j, err := path.join(sys.alloc, "/usr", "lib/", "../share")
assert(err == ok)
defer str.free(sys.alloc, j)
assert(j == "/usr/share")
```

## `Detail`

```w
pub Detail :: struct {
    pub offset: int     // the offset in the pattern
}
```

Where a pattern is malformed: the detail of `match`.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "pattern byte OFFSET: MSG" (no
newline).

Errors: the writer's.

## `match`

```w
pub match :: fn(pattern: string, name: string) -> (bool, Error(Detail))
```

Reports whether name matches the shell pattern pattern as a whole: "*"
matches any run of characters but "/", "?" any one character but "/",
"[abc]", "[a-z]" and "[^a-z]" one character of (or not of) a set, and
"\c" the character c.

Characters are code points. Errors: `InvalidData` for a malformed
pattern (an unclosed "[", a "\" at its end), at the offending byte;
the pattern is checked even where name does not get that far. Cost:
O(len(pattern) * len(name)). Pure.

Example:

```w
m, err := path.match("*_test.w", "str_test.w")
assert(err == ok && m)
_, err, d := path.match("[a-", "x")
assert(err == path.InvalidData && d.offset == 0)
```

