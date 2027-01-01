# 4. Structs, enums and unions

W has three ways to define data: a **struct** has all of its fields, an
**enum** is one of a fixed set of names, and a **union** is one of a
fixed set of variants, each with its own payload. There are no classes
and no methods: behaviour is always a plain function that takes the
data as a parameter.

## Structs and pointers

<!-- example: 04-data/vec.w -->
```w
fmt :: import "std/fmt"

Vec2 :: struct {
    x: f64
    y: f64
}

add :: fn(a: Vec2, b: Vec2) -> Vec2 {
    return Vec2.{ x = a.x + b.x, y = a.y + b.y }
}

// Takes a pointer, so it can change the caller's value.
scale :: fn(v: *Vec2, k: f64) {
    v.x *= k            // v.x is short for v.*.x
    v.y *= k
}

main :: fn(sys: *System) -> int {
    a := Vec2.{ x = 1.0, y = 2.0 }
    b := a              // a copy
    b.x = 10.0
    c := add(a, .{ x = 0.5, y = 0.5 })   // .{…}: the type is known from the parameter
    scale(&c, 2.0)
    origin : Vec2                        // every field zero
    p := &a
    p.y = 7.0                            // writes a.y
    _ = fmt.print(sys.stdout, "a=(%, %) b=(%, %) c=(%, %) origin=(%, %)\n",
                  a.x, a.y, b.x, b.y, c.x, c.y, origin.x, origin.y)
    return 0
}
```

<!-- output: 04-data/vec.out -->
```console
$ w1 run vec.w
a=(1.0, 7.0) b=(10.0, 2.0) c=(3.0, 5.0) origin=(0.0, 0.0)
```

- A **composite literal** is a type followed by `.{ … }`. Fields you
  leave out are zero. Where the type is already known, as for an
  argument, write just `.{ … }`.
- Structs are values: `b := a` copies, and so does passing `a` to `add`.
- `&a` takes a pointer to `a`, of type `*Vec2`. `p.*` is the value it
  points to, and field access through a pointer needs no `.*`: `p.y`
  means `p.*.y`.
- `origin : Vec2` is all zeros, because every field of `Vec2` has a
  zero value.

Why `p.*` instead of C's `*p`? A postfix dereference reads left to right
together with field access and indexing, with no precedence to
remember: `a.b.*.c` where C writes `(*a.b).c`. Zig made the same
choice.

Every pointer in W is **checked**: it can't be null, can't point into
freed memory without that being caught, and can't be made from an
integer. Chapter 6 shows how.

Pointers combine with the contracts of chapter 3. In an `ensures`
clause, `old(e)` is the value of `e` when the function was entered:

<!-- example: 04-data/account.w -->
```w
fmt :: import "std/fmt"

Account :: struct {
    owner:   string
    balance: int
}

withdraw :: fn(a: *Account, amount: int)
    requires amount > 0
    requires amount <= a.balance
    ensures  a.balance == old(a.balance) - amount
{
    a.balance -= amount
}

main :: fn(sys: *System) -> int {
    acct := Account.{ owner = "Ada", balance = 100 }
    withdraw(&acct, 30)
    _ = fmt.print(sys.stdout, "%: %\n", acct.owner, acct.balance)
    withdraw(&acct, 500)
    _ = fmt.print(sys.stdout, "%: %\n", acct.owner, acct.balance)
    return 0
}
```

<!-- output: 04-data/account.out -->
```console
$ w1 run account.w
Ada: 70
trap: requires: precondition failed
  at account.w:10:14 in main.withdraw
  condition: amount <= a.balance
  called from account.w:20:5
[exit status 134]
```

## Enums, unions and `switch`

<!-- example: 04-data/tokens.w -->
```w
fmt :: import "std/fmt"

Op :: enum { add; sub; mul }

// A tagged union: a Token is exactly one of these variants.
Token :: union {
    number: int
    op:     Op
    lparen
    rparen
}

symbol :: fn(op: Op) -> string {
    switch op {
    case .add: return "+"
    case .sub: return "-"
    case .mul: return "*"
    }
}

describe :: fn(w: *fmt.Writer, t: Token) {
    switch t {
    case .number(n): _ = fmt.print(w, "number %\n", n)
    case .op(o):     _ = fmt.print(w, "operator %\n", symbol(o))
    case .lparen, .rparen: _ = fmt.print(w, "parenthesis\n")
    }
}

main :: fn(sys: *System) -> int {
    // ( 2 + 3 ) * 4
    tokens := [_]Token.{ .lparen, .number(2), .op(.add), .number(3), .rparen, .op(.mul), .number(4) }
    sum := 0
    for t in tokens {
        describe(sys.stdout, t)
        if n := t.number {           // a ?int: none unless t is a number
            sum += n
        }
    }
    _ = fmt.print(sys.stdout, "the numbers add up to %\n", sum)
    return 0
}
```

<!-- output: 04-data/tokens.out -->
```console
$ w1 run tokens.w
parenthesis
number 2
operator +
number 3
parenthesis
operator *
number 4
the numbers add up to 9
```

- An **enum** lists names. `.add` is a member of `Op`; where the type
  is known, you write the member with a leading dot. Members, like
  fields and variants, are separated by `;` or by line ends: `Op` puts
  them on one line, `Token` on several.
- A **union** is a tagged union: a value is exactly one variant at a
  time, and the variant knows its payload type. `lparen` and `rparen`
  have no payload.
- `switch t` over a union selects the variant and binds a **copy** of
  its payload: `case .number(n)`. Since it is a copy, a pointer can never
  point into a payload whose variant later changes, so the type of
  memory never changes under a live pointer.
- A case may list several variants or members (`.lparen, .rparen`).
- To ask about one variant without a switch, select it: `t.number` is
  a `?int`, the payload if `t` is a `.number` and `none` otherwise, so
  `if n := t.number { … }` runs only for numbers. `main` uses it to add
  up the numbers.

A `switch` over an enum or a union must handle every case, or have an
`else`. This is the most useful check in the language when data
changes: add a variant, and the compiler lists every switch that has to
learn about it.

<!-- example: 04-data/missing.w -->
```w
Op :: enum { add; sub; mul }

symbol :: fn(op: Op) -> string {
    switch op {
    case .add: return "+"
    case .sub: return "-"
    }
}

main :: fn(sys: *System) -> int { return 0 }
```

<!-- output: 04-data/missing.out -->
```console
$ w1 run missing.w
missing.w:4:5: error[E0516]: the switch is not exhaustive and has no else clause: missing .mul
        switch op {
        ^
[exit status 1]
```

Notice that the function needs no `return` after the switch in
`tokens.w`: an exhaustive switch whose every case returns is known to
return.

## Optionals instead of null

A value that may be absent has an **optional** type `?T`: it holds a `T`
or `none`. You get at the value with `if v := o { … }`, `while v := o`,
or `unwrap(o)`, which traps on `none`:

<!-- example: 04-data/optional.w -->
```w
fmt :: import "std/fmt"

// The index of the first x in xs, or none.
index_of :: fn(xs: []int, x: int) -> ?int {
    for v, i in xs {
        if v == x {
            return i
        }
    }
    return none
}

Node :: struct {
    value: int
    next:  ?*Node        // a pointer that may be absent
}

main :: fn(sys: *System) -> int {
    out := sys.stdout
    primes := [_]int.{ 2, 3, 5, 7, 11 }
    if i := index_of(primes[..], 7) {
        _ = fmt.print(out, "7 is at %\n", i)         // i is an int here
    }
    if index_of(primes[..], 4) == none {
        _ = fmt.print(out, "4 is not prime\n")
    }

    third := Node.{ value = 3 }                      // next is none
    second := Node.{ value = 2, next = &third }
    first := Node.{ value = 1, next = &second }
    cur : ?*Node = &first
    while n := cur {
        _ = fmt.print(out, "%\n", n.value)
        cur = n.next
    }
    _ = fmt.print(out, "after 1 comes %\n", unwrap(first.next).value)
    _ = fmt.print(out, "after 3 comes %\n", unwrap(third.next).value)
    return 0
}
```

<!-- output: 04-data/optional.out -->
```console
$ w1 run optional.w
7 is at 3
4 is not prime
1
2
3
after 1 comes 2
trap: unwrap: unwrap of none
  at optional.w:37:45 in main.main
[exit status 134]
```

`for v, i in xs` gives each element and its index, **in that order**:
the value first, the reverse of Go's `for i, v := range xs`. Take care
when both are `int`, as here: the Go order compiles and silently swaps
the two.

Inside `if i := index_of(…) { … }`, `i` is a plain `int`. You can
compare an optional with `none`, and a `T` converts to `?T` by itself,
which is why `return i` works in `index_of`.

`?*Node` is the type to use for a link that may be missing. It costs no
extra space: `none` is stored as an address that no reference can have.
A plain `*Node` is never absent, so a type with a `*Node` field has no
zero value, and you can't create one without saying what it points to:

<!-- example: 04-data/nonil.w -->
```w
Node :: struct {
    value: int
    next:  *Node
}

main :: fn(sys: *System) -> int {
    n : Node
    return n.value
}
```

<!-- output: 04-data/nonil.out -->
```console
$ w1 run nonil.w
nonil.w:7:9: error[E0330]: a variable without initialiser needs a zeroable type; main.Node is not
        n : Node
            ^
[exit status 1]
```

The compiler checks this at the declaration, without flow analysis:
that is the simple rule that makes "no null" hold everywhere. Struct
literals must give every field that has no zero value.

Two more things structs don't have: `==` (compare the fields you mean,
or derive an equality function with `std/derive`, chapter 13), and
methods. You write `area(s)`, never `s.area()`, so a call is always a
single name lookup.

`==` works on numbers, runes, `bool`, strings (it compares their
contents), `Error`, enums, pointers and function values (it compares
addresses); an
optional compares only with `none`. Structs, unions, arrays and slices
have no `==`.

## In short

- Structs, enums and unions are values; behaviour is plain functions.
- `p.*` dereferences; `p.f` needs no `.*`. Pointers are never null.
- A `switch` over an enum or union must be exhaustive; `u.v` asks
  about one variant and gives an optional.
- `?T` is a value or `none`; unwrap it with `if v := o`.
- `for v, i in xs` is value first, index second.

## Exercises

1. Declare a union `Shape` of a circle (a radius), a rectangle and a
   point, write `area(s: Shape) -> f64`, and count the circles in an
   array of shapes without a `switch`.
2. Add `div` to `Op` in `tokens.w`. Where does the compiler complain,
   and what does it say? Fix the program.

Solutions: [chapter 4](solutions.md#chapter-4).

Next: [5. Arrays, slices and strings](05-slices.md).
