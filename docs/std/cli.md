# std/cli

Command-line flags. A program describes its flags in a table
of `Flag`s; `parse` reads the arguments, records in each flag how often
it was given and its last value, and returns the operands; `given`,
`text` and `int_value` read the table, and `usage` prints it. The
syntax is POSIX's with long names: `-v`, `-abc` (several flags that
take no value), `-o FILE` or `-oFILE`, `--out FILE` or `--out=FILE`;
the first operand or `--` ends the flags, and `-` alone is an operand.

Errors: `UnknownFlag`, `MissingValue` and `InvalidValue`, with a
`Detail` naming the argument and the flag; `show` prints it.

```w
flags := [3]cli.Flag.{
    cli.Flag.{ name = "verbose", short = 'v', help = "say what happens" },
    cli.Flag.{ name = "out", short = 'o', value = "FILE", help = "write to FILE" },
    cli.Flag.{ name = "jobs", short = 'j', value = "N", help = "run N jobs" },
}
args := [5]string.{ "-v", "--out=a.txt", "-j4", "in.txt", "-x" }
rest, err := cli.parse(flags[..], args[..])
assert(err == ok && len(rest) == 2 && rest[0] == "in.txt")
assert(cli.given(flags[..], "verbose") && cli.text(flags[..], "out", "-") == "a.txt")
jobs, err2 := cli.int_value(flags[..], "jobs", 1)
assert(err2 == ok && jobs == 4)
_ = cli.usage(sys.stdout, flags[..])
//   -v, --verbose   say what happens
//   -o, --out FILE  write to FILE
//   -j, --jobs N    run N jobs
```

Declarations: [`Writer`](#writer) · [`UnknownFlag`](#unknownflag) · [`MissingValue`](#missingvalue) · [`InvalidValue`](#invalidvalue) · [`Flag`](#flag) · [`Detail`](#detail) · [`parse`](#parse) · [`index`](#index) · [`given`](#given) · [`text`](#text) · [`int_value`](#int_value) · [`usage`](#usage) · [`show`](#show)

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`usage`, `show`).

## `UnknownFlag`

```w
pub UnknownFlag  :: error "unknown flag"
```

An argument names no flag of the table.

## `MissingValue`

```w
pub MissingValue :: error "missing value"
```

A flag that takes a value is the last argument.

## `InvalidValue`

```w
pub InvalidValue :: error "invalid value"
```

A flag's value is malformed, or a flag that takes none was given one.

## `Flag`

```w
pub Flag :: struct {
    pub name:  string   // the long name: "out" for --out ("" for none)
    pub short: u8       // the short name: 'o' for -o (0 for none)
    pub value: string   // the value's name in `usage` ("FILE"); "" if the flag takes no value
    pub help:  string   // one line for `usage`
    pub count: int      // set by parse: how often the flag was given
    pub text:  string   // set by parse: its last value (a view into the arguments)
}
```

A flag: what the program accepts (set by the program) and what `parse`
found (set by `parse`).

## `Detail`

```w
pub Detail :: struct {
    pub arg:  string    // the argument (or for InvalidValue the value) as given
    pub flag: string    // the flag's long name, or "" (an unknown flag; a flag without one)
}
```

What went wrong, and where (`show`).

## `parse`

```w
pub parse :: fn(flags: []Flag, args: []string) -> ([]string, Error(Detail))
```

Parses args (the arguments after the program name, `sys.args[1..]`):
sets count and text of every flag of flags, and returns the operands,
the arguments after the flags (a view into args).

Errors: `UnknownFlag` (arg: the argument), `MissingValue` (arg and
flag: the flag's), `InvalidValue` for a value given to a flag that
takes none (arg: the value). Pure.

## `index`

```w
pub index :: fn(flags: []Flag, name: string) -> int
```

The index of the flag named name (its long name, or its short name as
a one-byte string); -1 if none.

Pure.

## `given`

```w
pub given :: fn(flags: []Flag, name: string) -> bool
    requires index(flags, name) >= 0
```

Returns whether the flag name (long, or short as a one-byte string) was
given.

Pure.

## `text`

```w
pub text :: fn(flags: []Flag, name: string, dflt: string) -> string
    requires index(flags, name) >= 0
```

Returns the last value of the flag name, or dflt if it was not given.

The result is a view into the arguments (or dflt). Pure.

## `int_value`

```w
pub int_value :: fn(flags: []Flag, name: string, dflt: i64) -> (i64, Error(Detail))
    requires index(flags, name) >= 0
```

Returns the last value of the flag name as a decimal integer (with an
optional sign), or dflt if it was not given.

Errors: `InvalidValue` (arg: the value; flag: the flag's long name) if
the value is not such an integer or is outside `i64`. Pure.

## `usage`

```w
pub usage :: fn(w: *Writer, flags: []Flag) -> Error
```

Writes one line per flag to w: two spaces, `-s, --name VALUE` (the
names it has), padded to a common column, two spaces and its help.

Errors: the writer's.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w: "--FLAG: MSG" when d names a flag
(for InvalidValue followed by " 'VALUE'"), else "ARG: MSG", for example
"-x: unknown flag".

No newline is written. Errors: the writer's.

Example:

```w
flags := [1]cli.Flag.{ cli.Flag.{ name = "out", short = 'o', value = "FILE" } }
args := [1]string.{ "--color" }
_, err, d := cli.parse(flags[..], args[..])
assert(err == cli.UnknownFlag && d.arg == "--color")
_ = cli.show(sys.stderr, err, d)    // --color: unknown flag
```

