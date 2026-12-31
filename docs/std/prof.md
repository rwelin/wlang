# std/prof

Instrumentation as library macros (spec §18.12, §23.9).

`@prof.zone("parse") { … }` records a zone around a block,
`@prof.count("bytes", n)` adds to a counter, and
`@prof.zoned("lex", fn(…) -> … { … })` is a function literal whose body
is a zone. Under `--instrument=zones` the runtime pairs the events into
zones and writes the trace and the summary (spec §23.6); with
instrumentation off (the default) the macros expand to their block, or
to nothing, so they cost nothing.

Zones and counters are named by the keys of the static registries
`Zone` and `Counter` (spec §13.11).

Errors: `EmptyName`, `TooManyAmounts`, `NotLiteral` (failures of the
macros).

Declarations: [`Zone`](#zone) · [`Counter`](#counter) · [`EmptyName`](#emptyname) · [`TooManyAmounts`](#toomanyamounts) · [`NotLiteral`](#notliteral) · [`zone`](#zone-1) · [`count`](#count) · [`zoned`](#zoned) · [`EventKind`](#eventkind) · [`Stamp`](#stamp) · [`now`](#now) · [`record`](#record)

## `Zone`

```w
pub Zone :: struct {}
```

The static registry of zone names (spec §13.11).

## `Counter`

```w
pub Counter :: struct {}
```

The static registry of counter names.

## `EmptyName`

```w
pub EmptyName :: error "an instrumentation name must not be empty"
```

The name of a zone or counter is "".

## `TooManyAmounts`

```w
pub TooManyAmounts :: error "prof.count takes at most one amount"
```

`@prof.count` has more than one amount.

## `NotLiteral`

```w
pub NotLiteral :: error "prof.zoned needs a function literal with a body"
```

The argument of `@prof.zoned` is not a function literal with a body.

## `zone`

```w
pub zone :: fn(name: string, body: code) -> (code, Error(ast.Failure))
```

Records the zone `name` around a block: `@prof.zone("parse") { … }`
(spec instr.prof.zone). The zone ends on every path out of the block,
after the block's defers.

Errors: `EmptyName` if name is "".

Example:

```w
sum :: fn(xs: []int) -> int {
    s := 0
    @prof.zone("sum") {
        for x in xs { s += x }
        @prof.count("sum.items", len(xs))
    }
    return s
}

xs := [3]int.{ 1, 2, 3 }
assert(sum(xs[..]) == 6)
```

## `count`

```w
pub count :: fn(name: string, amount: ..code) -> (code, Error(ast.Failure))
```

Adds an amount (default 1) to the counter `name`: `@prof.count("calls")`,
`@prof.count("bytes", len(b))` (spec instr.prof.count). The amount is an
`int` and must be pure; it is evaluated only when instrumentation is on.

Errors: `EmptyName` if name is ""; `TooManyAmounts` for more than one
amount.

## `zoned`

```w
pub zoned :: fn(name: string, f: code) -> (code, Error(ast.Failure))
```

The function literal f with its body enclosed in the zone `name`:
`lex :: @prof.zoned("lex", fn(src: string) -> int { … })` (spec
instr.prof.zoned). Its contracts stay outside the zone.

Errors: `EmptyName` if name is ""; `NotLiteral` if f is not a function
literal with a body.

Example:

```w
square :: @prof.zoned("square", fn(x: int) -> int { return x * x })

@prof.count("squares")
assert(square(4) == 16)
```

## `EventKind`

```w
pub EventKind :: enum { begin; end; count }
```

The kind of an event of `record`.

## `Stamp`

```w
pub Stamp :: struct { … }
```

A reading of the runtime's monotonic clock (`now`).

## `now`

```w
pub now :: fn() -> Stamp
```

Reads the runtime's monotonic clock (spec instr.prim.record); a zero
stamp when instrumentation is off.

Pure. The call in the body is the intrinsic (implemented by the
compiler).

## `record`

```w
pub record :: fn(kind: EventKind, id: StaticId, at: Stamp, amount: int)
```

Appends an event to the runtime's buffer of the current thread: the
beginning (`.begin`) or end (`.end`) of a zone, or the addition of
amount to a counter (`.count`), named `static_key(id)`, at time at (spec
instr.prim.record). Does nothing when instrumentation is off.

Pure. The call in the body is the intrinsic (implemented by the
compiler).

