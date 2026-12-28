# The W Programming Language — Specification

Version 0.1 (draft). Companion to `design.md`, which records rationale and the decision log. Where this document and `design.md` disagree, this document wins.

## 0. Conventions

- **[v0]** marks a feature the C89 prototype compiler must implement (§21). **[later]** marks a feature that is specified but not required for v0. A section heading tag applies to everything in the section unless an item is tagged otherwise.
- "**error**" (or "it is an error") means a compile-time error: the compiler must reject the program with a diagnostic.
- "**traps**" means a runtime trap (§17): the program reports and terminates. At compile time (§13) a trap is a compile error.
- "**comptime**" = compile time. "**comptime-known**" is defined in §13.2.
- Grammar uses EBNF: `=` defines, `|` alternates, `[ x ]` optional, `{ x }` zero or more, `( )` groups, `"x"` is a literal token, UPPERCASE names are token classes.
- All sizes are in bytes. All targets are 64-bit little-endian (§14.11).

Contents: 1 Overview · 2 Lexical structure · 3 Grammar · 4 Operators · 5 Types · 6 Declarations and scope · 7 Expressions · 8 Statements · 9 Functions and contracts · 10 Errors · 11 Modules · 12 Generics · 13 Compile-time execution · 14 Memory and safety · 15 Concurrency · 16 Asserts · 17 Traps · 18 Program entry and core library · 19 Tests · 20 Build modes · 21 The v0 subset · 22 Examples · Appendix A: builtins · Appendix B: LL(1) notes

## 1. Overview

A W program is a set of **modules** (§11). A module is a directory of `.w` source files. Each file is a sequence of top-level **constant declarations** and **test blocks**. There are no module-level variables, no methods, no overloading, no implicit conversions (except those listed in §7.1.4), no exceptions, no null pointers, no garbage collector and no ambient authority: everything that allocates, performs I/O or observes the outside world receives a capability as an explicit parameter.

## 2. Lexical structure [v0]

### 2.1 Source text

- A source file is a sequence of bytes that must be valid UTF-8. A byte-order mark is an error. A NUL byte is an error.
- Lines end with LF (U+000A). CR (U+000D) is permitted only immediately before LF and is then ignored; any other CR is an error.
- Outside comments, string literals and character literals, only these characters may appear: printable ASCII (U+0020–U+007E), HT (tab) and LF. Non-ASCII text may appear only inside comments and literals.
- Positions (for diagnostics and traps) are reported as `file:line:column`, lines and columns counted from 1, columns counted in bytes.

### 2.2 Whitespace and comments

- Space, tab and LF separate tokens. LF is significant for semicolon insertion (§2.11).
- A comment starts with `//` and extends to the end of the line. There are no block comments. A comment does not hide the line's LF from semicolon insertion.

### 2.3 Tokens

The lexer produces, by longest match: identifiers, keywords, directives, operators and punctuation, literals, and `;` (explicit or automatic). The token after a `$` must be an identifier with no intervening whitespace.

### 2.4 Identifiers

```
IDENT = LETTER { LETTER | DIGIT } .
LETTER = "A"…"Z" | "a"…"z" | "_" .
DIGIT  = "0"…"9" .
```

- Identifiers are case-sensitive. An identifier that spells a keyword is that keyword.
- `_` alone is the **blank identifier**: it may be declared (the value is discarded) but never read, except as the placeholder expression in a `return` (§9.4) and as an array length `[_]` in a composite literal type (§7.7).

### 2.5 Keywords

```
assert    audit     break     case      continue  defer     distinct
else      ensures   enum      error     false     fn        for
if        import    in        none      parallel  pub       reduce
requires  return    struct    switch    test      true      union
unsafe    while     worker
```

Names such as `int`, `string`, `type`, `any`, `len`, `ok` are not keywords; they are predeclared identifiers in the universe scope (§6.1, Appendix A).

### 2.6 Directives

A directive is `#` immediately followed by an identifier. The known directives are `#run` [v0], `#foreign` [v0], `#unchecked` [later], `#insert` [later], `#system` [later], `#export` [later]. Any other directive is an error.

### 2.7 Operators and punctuation

```
(    )    [    ]    {    }    ,    ;    :    ::   :=   =    $
.    ..   .*   .{   ->   ?
+    -    *    /    %    +%   -%   *%
&    |    ^    ~    !    <<   >>   &&   ||
==   !=   <    <=   >    >=
+=   -=   *=   /=   %=   +%=  -%=  *%=  &=   |=   ^=   <<=  >>=
```

`.*` (dereference) and `.{` (composite literal open) are single tokens: the lexer emits `.*` when `.` is immediately followed by `*`, and `.{` when `.` is immediately followed by `{`. `..` is emitted when `.` is immediately followed by `.`.

### 2.8 Integer literals

```
INT     = DECIMAL | "0x" HEXDIGITS | "0o" OCTDIGITS | "0b" BINDIGITS .
DECIMAL = "0" | ( "1"…"9" ) { [ "_" ] DIGIT } .
HEXDIGITS = HEX { [ "_" ] HEX } .   (HEX = DIGIT | "a"…"f" | "A"…"F"; similarly OCT, BIN)
```

- Underscores may only separate digits (not lead, trail, double or follow the prefix).
- A decimal literal with a leading `0` followed by more digits is an error.
- A literal immediately followed by a letter, digit or `_` is an error (`123abc`, `0x1g`).
- The value is an arbitrary non-negative integer; it must fit the type the literal takes (§7.1), checked at compile time.

### 2.9 Float literals

```
FLOAT    = DECIMALS "." DECIMALS [ EXPONENT ] | DECIMALS EXPONENT .
DECIMALS = DIGIT { [ "_" ] DIGIT } .
EXPONENT = ( "e" | "E" ) [ "+" | "-" ] DECIMALS .
```

A `.` is part of a number only if immediately followed by a digit, so `0..n` lexes as `0` `..` `n`, and `1.` is `1` followed by `.`. Hex floats do not exist. The value is rounded to nearest-even in the target type.

### 2.10 Character and string literals

```
CHAR      = "'" ( CHARBYTE | ESCAPE ) "'" .
STRING    = '"' { STRBYTE | ESCAPE } '"' .
RAWSTRING = "`" { any byte except "`" } "`" .
ESCAPE    = "\n" | "\r" | "\t" | "\0" | "\\" | "\'" | '\"'
          | "\x" HEX HEX            (value must be ≤ 0x7F)
          | "\u{" HEX { HEX } "}"   (1–6 digits; a Unicode scalar value)
```

- A character literal denotes exactly one Unicode scalar value (one UTF-8 sequence or one escape). Its value is that code point.
- A string literal may not contain a raw LF. Its value is the UTF-8 encoding of its characters and escapes; it is always valid UTF-8 (`\x` is restricted to ASCII for this reason).
- A raw string (backticks) may span lines, has no escapes, and contains its bytes verbatim, except that CR-LF pairs become LF. RAWSTRING is a STRING token for the grammar.
- Any other escape is an error.

### 2.11 Automatic semicolons

The lexer inserts a `;` token, marked *automatic*, at a line feed or at end of file, if the last token on that line is one of:

- an identifier;
- an INT, FLOAT, CHAR or STRING literal (for a raw string spanning lines, "the line" is the line containing its closing backtick);
- one of the keywords `break` `continue` `return` `true` `false` `none`;
- the directive `#system` (an operand, §13.4);
- one of `)` `]` `}` `.*`.

Nothing else inserts semicolons. Consequences (as in Go):

- A line that ends in an operator, `,`, `(`, `[`, `{`, `.{` or `:` continues on the next line. Multi-line lists therefore need a trailing comma, which every list in the grammar permits.
- `else` must be on the same line as the `}` that precedes it.
- The only place where the parser treats an automatic `;` specially is after a function signature (§3.4).

## 3. Grammar [v0]

### 3.1 Files and top level

```
File        = { [ TopDecl ] ";" } .
TopDecl     = [ "pub" ] IDENT ConstRest
            | TestDecl
            | InsertDecl .
ConstRest   = "::" Expr
            | ":" TypeExpr ":" Expr .
TestDecl    = "test" STRING [ "(" [ Param ] ")" ] Block .
InsertDecl  = "#insert" Expr .                       [later] (§13.8)
```

There are no module-level variables: `x : T = e` at top level is a syntax error.

### 3.2 Statements

```
Block        = "{" StmtList "}" .
StmtList     = [ Stmt ] { ";" [ Stmt ] } .

Stmt         = Block
             | IfStmt | WhileStmt | ForStmt | ParallelStmt | SwitchStmt
             | ReturnStmt | BreakStmt | ContinueStmt | DeferStmt
             | UnsafeStmt | UncheckedStmt | InsertStmt | AssertStmt
             | SimpleStmt .

SimpleStmt   = ExprList [ SimpleTail ] .
SimpleTail   = ":=" ExprList
             | "=" ExprList
             | AssignOp Expr
             | "::" Expr
             | ":" ( LoopStmt | TypeExpr [ ( "=" | ":" ) Expr ] ) .
LoopStmt     = WhileStmt | ForStmt | ParallelStmt .
AssignOp     = "+=" | "-=" | "*=" | "/=" | "%=" | "+%=" | "-%=" | "*%="
             | "&=" | "|=" | "^=" | "<<=" | ">>=" .

IfStmt       = "if" Cond Block [ "else" ( IfStmt | Block ) ] .
WhileStmt    = "while" Cond Block .
Cond         = Expr [ ":=" Expr ] .
ForStmt      = "for" ForHead Block .
ForHead      = [ "&" ] IDENT [ "," IDENT ] "in" Expr [ ".." Expr ] .
ParallelStmt = "parallel" "(" Expr ")"
               ( "for" ForHead { Reduction } [ WorkerClause ] Block
               | [ WorkerClause ] Block ) .
WorkerClause = "worker" "(" IDENT "," Expr ")" .
Reduction    = "reduce" "(" ReduceOp ")" IDENT .
ReduceOp     = "+" | "*" | "&" | "|" | "^" | IDENT .
SwitchStmt   = "switch" Expr "{" { CaseClause } "}" .
CaseClause   = ( "case" ExprList | "else" ) ":" StmtList .
ReturnStmt   = "return" [ ExprList ] .
BreakStmt    = "break" [ IDENT ] .
ContinueStmt = "continue" [ IDENT ] .
DeferStmt    = "defer" ( Block | SimpleStmt ) .
UnsafeStmt   = "unsafe" Block .
UncheckedStmt = "#unchecked" Block .
InsertStmt   = "#insert" Expr .                      [later] (§13.8)
AssertStmt   = ( "assert" | "audit" ) "(" Expr [ "," STRING { "," Expr } ] [ "," ] ")" .
```

A `StmtList` inside a `CaseClause` ends at the next `case`, `else` or `}`.

**Shapes of `SimpleStmt`.** The parser accepts the cover grammar above; the following restrictions are checked immediately after parsing (still without a symbol table):

| Form | Restriction |
|---|---|
| `ExprList` alone | exactly one expression, which must be a call (§8.3) |
| `a, b := e1, e2` / `a, b := f()` | every left expression is an IDENT (or `_`) |
| `a = e`, `a, b = e1, e2` | left expressions are places (checked later, §7.11) |
| `a op= e` | exactly one left expression |
| `x :: e` | exactly one left IDENT; local constant |
| `x : T`, `x : T = e`, `x : T : e` | exactly one left IDENT; variable / typed constant |
| `name : while…` / `for…` / `parallel…` | exactly one left IDENT: a loop label |

**`Cond`.** `if e {` tests a `bool`. `if x := e {` (left side must be an IDENT) unwraps an optional (§8.4). Same for `while`.

**`ReduceOp`.** The IDENT alternative must be `min` or `max`.

**`ParallelStmt`.** After the pool expression's `)`, the token `for` selects a parallel loop; `worker` or `{` selects a task block (§15.4). A label (`name: parallel …`) is valid only on a parallel loop.

### 3.3 Expressions

```
ExprList    = Expr { "," Expr } [ "," ] .
Expr        = AndExpr { "||" AndExpr } .
AndExpr     = CmpExpr { "&&" CmpExpr } .
CmpExpr     = AddExpr [ CmpOp AddExpr ] .
CmpOp       = "==" | "!=" | "<" | "<=" | ">" | ">=" .
AddExpr     = MulExpr { AddOp MulExpr } .
AddOp       = "+" | "-" | "+%" | "-%" | "|" | "^" .
MulExpr     = Unary { MulOp Unary } .
MulOp       = "*" | "/" | "%" | "*%" | "<<" | ">>" | "&" .

Unary       = PrefixOp Unary
            | TypePrefix { Suffix }
            | Operand { Suffix } .
PrefixOp    = "-" | "!" | "~" | "&" .
TypePrefix  = TypeOp ( TypePrefix | Operand { PlainSuffix } ) .
TypeOp      = "*" | "?" | "[" [ Expr ] "]" .

Suffix      = PlainSuffix | Literal .
PlainSuffix = "(" [ ArgList ] ")"
            | "[" IndexBody "]"
            | "." IDENT
            | ".*" .
IndexBody   = ".." [ Expr ] | Expr [ ".." [ Expr ] ] .
ArgList     = Arg { "," Arg } [ "," ] .
Arg         = [ ".." ] Expr .
Literal     = ".{" [ ElemList ] "}" .
ElemList    = Elem { "," Elem } [ "," ] .
Elem        = Expr [ "=" Expr ] .

Operand     = IDENT | INT | FLOAT | CHAR | STRING
            | "true" | "false" | "none"
            | "(" Expr ")"
            | "." IDENT
            | Literal
            | "$" IDENT
            | FnExpr
            | "unsafe" FnExpr
            | StructType | EnumType | UnionType
            | "distinct" Unary
            | "import" STRING
            | "error" STRING
            | "#run" Unary
            | "#system"                              [later] (§13.4)
            | "#foreign" STRING Unary                (Unary in type context; §14.12)
            | "#export" STRING FnExpr .              [later] (§14.12)
```

Notes:

- **Type prefixes vs. literals.** In `[3]int.{1, 2, 3}` the type prefix `[3]` applies to `int` only, and the literal `.{…}` then applies to the whole type `[3]int`: the operand of a `TypePrefix` takes only `PlainSuffix`es, never a `Literal`. A `Literal` after a type prefix applies to the complete prefixed type. In `&Node.{…}` (a value prefix) the operand is the whole postfix expression `Node.{…}`.
- `Elem` is `field = value` when its first `Expr` is a single IDENT followed by `=`; otherwise it is a positional element.
- `"$" IDENT` is valid only inside a parameter type (§12).
- `Arg` with `..` (a *spread*) is valid only as the last argument of a call to a variadic function (§9.7). `..` cannot start an `Expr`, so the choice is LL(1).
- In `#foreign STRING Unary` the `Unary` is parsed with the type-context flag set, so `#foreign "puts" unsafe fn(s: rawptr) -> i32` is a function type, never a literal.
- `TypeExpr` (used in §3.1, §3.2, §3.4) is `Expr` parsed in **type context** (§3.4).

### 3.4 Functions and type literals

```
FnExpr      = "fn" "(" [ ParamList ] ")" [ "->" Results ] FnTail .
FnTail      = { Contract } [ Block ]          (expression context only; empty in type context)
ParamList   = Param { "," Param } [ "," ] .
Param       = [ "$" ] IDENT ":" [ ".." ] TypeExpr .
Results     = "(" ResultList ")" | TypeExpr .
ResultList  = Result { "," Result } [ "," ] .
Result      = TypeExpr [ ":" TypeExpr ] .
Contract    = ( "requires" | "ensures" ) [ "audit" ] Expr .

StructType  = "struct" "{" FieldList "}" .
FieldList   = [ Field ] { ";" [ Field ] } .
Field       = [ "pub" ] IDENT ":" TypeExpr .
EnumType    = "enum" [ TypeExpr ] "{" MemberList "}" .
MemberList  = [ Member ] { ";" [ Member ] } .
Member      = IDENT [ "=" Expr ] .
UnionType   = "union" "{" VariantList "}" .
VariantList = [ Variant ] { ";" [ Variant ] } .
Variant     = IDENT [ ":" TypeExpr ] .
```

**Type context.** `TypeExpr` is an `Expr` parsed with a *type-context flag*. The flag has exactly one effect: an `FnExpr` parsed while it is set is a function **type** — it never takes contracts or a body. The flag is set for parameter types, result types, field and variant types, enum backing types, and the declared type in `x : T …` / `X : T : …`. It is inherited by nested sub-expressions except inside parentheses `( … )`, call arguments, index expressions, array lengths `[ … ]T` and literal elements, which reset it. Thus in `make :: fn() -> fn(x: int) -> int { … }` the `{` belongs to `make`.

**Function literal vs. function type (expression context).** After the signature, the parser applies this rule before each `Contract` and before the `Block`: *if the current token is an automatic `;` and the token after it is `requires`, `ensures` or `{`, skip the `;`*. Then: if the current token is `requires`/`ensures`, parse a contract and repeat; if it is `{`, parse the body. A signature followed by a body is a function literal; one followed by neither contracts nor body is a function type; contracts without a body are an error. Consequently a function type in expression context that is followed by a `{` (on the same or the next line) is taken to be a literal; parenthesize it, `(fn() -> int)`, if a block statement really follows.

**Results.** If `->` is followed by `(`, what follows is always a `ResultList` (so `-> (int)` is a one-element list, which means the same as `-> int`). A `Result` is named if its first `TypeExpr` is a single IDENT followed by `:`. Either all results are named or none are.

**Enum backing type.** If `enum` is followed by `{` there is no backing type.

## 4. Operators and precedence [v0]

| Level | Operators | Associativity |
|---|---|---|
| 7 (highest) | postfix: call `f(x)`, index `a[i]`, slice `a[i..j]`, select `a.b`, deref `a.*`, literal `T.{…}` | left |
| 6 | prefix: `-` `!` `~` `&`; type prefixes `*T` `?T` `[]T` `[N]T`; `distinct`; `#run` | right |
| 5 | `*` `/` `%` `*%` `<<` `>>` `&` | left |
| 4 | `+` `-` `+%` `-%` `\|` `^` | left |
| 3 | `==` `!=` `<` `<=` `>` `>=` | none: `a < b < c` is a syntax error |
| 2 | `&&` | left |
| 1 (lowest) | `\|\|` | left |

`..` is not an operator; it appears only in `ForHead` and `IndexBody`. Assignment is a statement, not an operator. There is no `++`/`--`, no ternary, no comma operator.

## 5. Types

### 5.1 Summary [v0]

| Type | Size | Align | Zeroable | Zero value | Optional niche |
|---|---|---|---|---|---|
| `bool` | 1 | 1 | yes | `false` | — |
| `i8` `u8` | 1 | 1 | yes | `0` | — |
| `i16` `u16` | 2 | 2 | yes | `0` | — |
| `i32` `u32` | 4 | 4 | yes | `0` | — |
| `i64` `u64` (`int` `uint`) | 8 | 8 | yes | `0` | — |
| `f32` / `f64` | 4 / 8 | 4 / 8 | yes | `0.0` | — |
| `rune` | 4 | 4 | yes | U+0000 | — |
| `Error` | 4 | 4 | yes | `ok` | — |
| `string` | 24 | 8 | yes | `""` | `len` = all ones |
| `[]T` | 24 | 8 | yes | empty | `len` = all ones |
| `*T` | 16 | 8 | **no** | — | `addr` = 0 |
| `any` | 24 | 8 | **no** | — | `addr` = 0 |
| `fn(…) -> …` | 8 | 8 | **no** | — | address 0 |
| `rawptr` | 8 | 8 | yes | address 0 | — |
| `?T` | see §5.10 | | yes | `none` | — |
| `[N]T` | `N*size(T)` | `align(T)` | iff `T` zeroable or `N = 0` | all elements zero | — |
| `struct` | §5.11 | | iff every field zeroable | every field zero | — |
| `enum` | backing type | | iff some member has value 0 | that member | — |
| `union` | §5.13 | | iff first variant has no payload or a zeroable payload | first variant, zero payload | — |
| `distinct T` | as `T` | as `T` | as `T` | as `T` | as `T` |
| `type` | comptime only | | | | |

`int` is an alias of `i64` and `uint` an alias of `u64` (the same types, not distinct ones). Every size is a multiple of its alignment.

### 5.2 Integers [v0]

- Signed integers are two's complement. Arithmetic `+ - *`, unary `-`, `/`, `%` and `cast` **trap** when the mathematical result is not representable (§17). There is no undefined or wrapping behaviour on the ordinary operators.
- `+%` `-%` `*%` (and their `op=` forms) wrap modulo 2ⁿ.
- `/` truncates toward zero; `%` has the sign of the dividend; `a == (a/b)*b + a%b`. Division or remainder by zero traps; `MIN / -1` and `MIN % -1` trap.
- `&` `|` `^` are bitwise; unary `~` is bitwise complement (integers only).
- `a << n`, `a >> n`: `n` may have any integer type; traps if `n < 0` or `n ≥` bit width of `a`. `<<` discards bits shifted out (it never traps on value). `>>` is arithmetic for signed and logical for unsigned types. The result has the type of `a`.
- Both operands of every other binary operator must have the same type (after literal typing, §7.1).
- Builtins `add_checked(a, b)`, `sub_checked(a, b)`, `mul_checked(a, b)` return `(T, bool)`: the wrapped result and `true` if no overflow occurred.

### 5.3 Floats [v0]

`f32` and `f64` are IEEE 754 binary32/binary64 with round-to-nearest-even. Float operations never trap: division by zero yields ±inf or NaN. `%` is not defined on floats (use `math.fmod`). Comparisons follow IEEE (NaN compares unequal to everything, including itself). Unary `-` negates the sign bit.

### 5.4 `bool` [v0]

Values `true` and `false`, stored as 1 and 0. `!`, `&&`, `||` (short-circuit) operate only on `bool`. There is no conversion from integers to `bool`.

### 5.5 `rune` [v0]

A distinct 32-bit type whose values are always Unicode scalar values (0–0x10FFFF excluding 0xD800–0xDFFF). `cast(rune, x)` traps if `x` is not a scalar value. Runes support `==`, `!=`, `<`, `<=`, `>`, `>=` only (no arithmetic; cast to `u32` for that).

### 5.6 `string` [v0]

- An immutable view of a sequence of bytes that is **always valid UTF-8**. Representation: a slice header `{addr, gen, hoff, len}` (§14.2), identical to `[]u8`, but a distinct type with no conversion to or from `[]u8` in safe code.
- Validity is established at construction: literals are validated by the compiler; `str.from_bytes` validates and copies; `str.view_bytes` (no copy) is an `unsafe` function. The bytes behind a string are never written through any safe-code reference.
- `len(s)` is the byte length (`int`). `s[i]` is the byte at `i` (`u8`, bounds-checked, not assignable). `s[a..b]` is a substring; it traps unless `0 ≤ a ≤ b ≤ len(s)` and both `a` and `b` are code point boundaries (index `len(s)`, or a byte that is not `0b10xxxxxx`).
- `for c in s` iterates runes; `for c, i in s` also binds the byte offset `i` of each rune (§8.6).
- `==` and `!=` compare contents byte-wise. There are no other operators on strings (no `+`, no `<`); see `std/str`.
- The zero value is the empty string (all fields zero).

### 5.7 Arrays `[N]T` [v0]

- A fixed-length value type: assignment and parameter passing copy all elements. `N` is a comptime-known non-negative `int`.
- `len(a)` is `N` (comptime-known). Indexing with a comptime-known index is checked at compile time; otherwise it is bounds-checked at runtime.
- `[_]T` is permitted only as the type of a composite literal: `[_]int.{1, 2, 3}` has type `[3]int`.

### 5.8 Slices `[]T` [v0]

- A view `{ptr: *T-like checked address, len: int}` of `len` consecutive `T`s in one allocation (§14.2). Indexing `s[i]` is bounds-checked and generation-checked. Slices have no capacity.
- The zero value is the empty slice (all fields zero). Indexing it traps (bounds).
- Slices are not compared with `==` (compare `len` and elements explicitly).
- There are no slice literals; slice an array (`a[..]`) or allocate (`mem.make`).

### 5.9 Pointers `*T` [v0]

- A checked reference to one `T` (§14). Never null; "maybe absent" is `?*T`.
- No pointer arithmetic, no conversion to or from integers or `rawptr` in safe code.
- Selection `p.f` and indexing `p[i]` (for `p: *[N]T`) dereference automatically, one level only. `p.*` dereferences explicitly and is a place.
- `p == q` compares addresses only.

### 5.10 Optionals `?T` [v0]

- `?T` holds either a `T` or nothing (`none`). `??T` is an error. `?type` is an error.
- **Niche layout:** if `T` is `*U`, `any`, a function type, `[]U` or `string` (or a `distinct` of one), `?T` has the same size and layout as `T`, and `none` is represented by the niche value in the table in §5.1 (address 0 for pointers and functions; `len = 0xFFFF_FFFF_FFFF_FFFF` for slices and strings, with the other fields zero).
- **Flag layout:** otherwise `?T` is the payload at offset 0 followed by a `bool` *present* flag at offset `size(T)`, total size rounded up to `align(T)`. `none` has the flag 0 and the payload bytes zero.
- `?T` is always zeroable; its zero value is `none`.
- A `T` converts implicitly to `?T` (§7.1.4). `none` converts implicitly to any `?T`.
- Operations: `x == none`, `x != none`; unwrap with `if v := x { … }` / `while v := x { … }` (§8.4) or `unwrap(x)` (traps on `none`). There is no implicit unwrap and no other operator.
- There is no way to form a pointer into the payload of an optional (§14.7).

### 5.11 Structs [v0]

- `struct { a: A; pub b: B }` — fields in declaration order. Field names are unique. Fields are internal to the declaring module unless marked `pub` (§11.4).
- **Layout:** each field is placed at the next offset aligned to its alignment; the size is rounded up to the largest field alignment. The empty struct has size 0, alignment 1. The compiler never reorders fields.
- Structs are not compared with `==`.
- A struct type may not contain itself by value (directly or through arrays, optionals or unions); it may through `*T`, `?*T` or `[]T`.

### 5.12 Enums [v0]

- `enum { red; green; blue }` or `enum u8 { a = 1; b; c = 10 }`. The backing type must be an integer type; default `u32`.
- Member values: explicit values are comptime-known integers of the backing type; a member without a value gets the previous member's value + 1 (the first gets 0). Duplicate values and values not fitting the backing type are errors. At least one member is required.
- Members are written `E.member`, or `.member` where the expected type is `E` or `?E` (§7.3).
- An enum value is always one of its members: `cast(E, x)` traps if `x` is not a member's value. `cast(I, e)` converts to an integer type (traps if it does not fit).
- Enums support `==`, `!=` and `switch`. No arithmetic, no ordering.

### 5.13 Tagged unions [v0]

- `union { num: i64; neg: *Expr; eof }` — variants with an optional payload type. Variant names are unique; at least one variant.
- **Layout:** a tag of type `u8` (≤ 256 variants) or `u16` (≤ 65536; more is an error) at offset 0 holding the variant's index in declaration order; the payload area at offset `align_up(size(tag), A)` where `A` is the maximum payload alignment (1 if none); the size is `align_up(payload_offset + max payload size, max(A, align(tag)))`.
- **Construction:** `U.v(payload)` or, for a payloadless variant, `U.v`; with an expected type, `.v(payload)` / `.v`.
- **Inspection:** `switch` (§8.7), or `u.v` for a variant `v` with payload type `P`, which yields `?P` (a copy of the payload, or `none` if `u` holds another variant). `u.v` on a payloadless variant, or on a variant whose payload type is optional, is an error.
- Unions are not compared with `==`. There is no way to form a pointer into a union's payload (§14.7). Untagged unions exist only in `unsafe` code [later].

### 5.14 Function types [v0]

- `fn(a: A, b: B) -> (R1, R2)`, optionally `unsafe fn(…)`. Parameter names are required but are not part of the type. Two function types are identical iff their parameter types, result types and `unsafe`-ness are identical.
- A function value is a code address. Function values are not zeroable (no null functions); use `?fn(…)`. `==` compares addresses.
- Function types may not contain `$` parameters; generic functions are not values [v0].
- There are no closures: a function literal may not refer to the runtime locals or parameters of an enclosing function (§9.6).

### 5.15 `Error` [v0]

A 32-bit value: 0 is `ok` (no error); every other value identifies one error declaration (§10). Supports `==`, `!=`, `switch`.

### 5.16 `any` [v0]

A type-erased reference to a value of some type: a checked reference (16 bytes) followed by a `u32` type id and 4 bytes of padding. `any` is an ordinary value type (`[]any`, `?any` and `*any` are all valid). It is not zeroable. It is produced by `to_any(p)` (a reference to an existing `T`), or implicitly for arguments of a `..any` variadic parameter (§9.7). It is consumed by `from_any(T, a)` (a `*T`, trapping on type mismatch), `any_is(a, T)`, `any_id(a)`, `any_type_name(a)`, and the type switch (§8.7). Two `any` values compare with `==` by reference address and type id. Capabilities use it as their type-erased data field (§12.5).

### 5.17 `type` [v0]

The type of types. Values of type `type` exist only at compile time (§13). `type` values support `==`, `!=` and the type builtins (Appendix A). A runtime variable of type `type` is an error.

### 5.18 `distinct T` [v0]

`Id :: distinct u32` creates a new nominal type with the representation, operators, zero value and literal compatibility of `u32`, but not assignable to or from `u32` (or any other `distinct u32`) without `cast`, which never traps between a distinct type and its base.

### 5.19 `rawptr` [v0]

An untyped machine address (8 bytes, zero value address 0). In safe code a `rawptr` may be stored, copied and compared with `==`; every other operation (arithmetic, load, store, conversion) requires `unsafe` (§14.9).

### 5.20 Type identity [v0]

- Predeclared types are distinct from each other, except the aliases `int`=`i64`, `uint`=`u64`.
- Composite types `*T`, `[]T`, `[N]T`, `?T`, function types are **structural**: identical iff their components are identical.
- `struct`, `enum`, `union` and `distinct` types are **nominal**: each evaluation of such a type expression creates a new type. A type expression at module scope is evaluated once. Inside a function evaluated at compile time to produce a type (a *type function*, §12.3), results are memoized per argument tuple, so `List(int)` is one type everywhere.
- `X :: T` makes `X` an alias: the same type, not a new one.
- Each nominal type has a **canonical name** used in diagnostics and for deterministic numbering: the module path plus the declaration name (`std/str.Builder`), or for a type-function result the function's canonical name and arguments (`std/list.List(int)`), or for an anonymous type the module path and source position.

### 5.21 Zero values, zeroability and poison values [v0]

- **Zeroable** types are given in §5.1. A type containing a non-optional `*T`, `any` or function type (other than behind a slice or optional) is not zeroable.
- The **zero value** of a zeroable type is all-bits-zero, except optional slices/strings, whose `none` has an all-ones `len`.
- Every type also has a **poison value** used only by the return placeholder `_` (§9.4): for zeroable types it is the zero value; for `*T` it is a pointer to the runtime's *poison header* (§14.4) with generation `0xFFFF_FFFF`, so any dereference traps with "use of placeholder returned with an error"; for `any` it is the poison pointer with type id 0; for a function type it is the address of a runtime function that traps when called; for an enum with no zero member it is the first member; for structs, arrays and unions it is built field-wise (unions: first variant with a poison payload).
- Definite initialisation rules are in §6.5.

## 6. Declarations and scope [v0]

### 6.1 Scopes

From outermost: the **universe** (predeclared identifiers, Appendix A) → the **module** scope (all top-level declarations of all files of the module, including imports) → the **function** scope (parameters, and `$` parameters) → nested **block** scopes. `if`/`while` bindings, `for` bindings and `switch` case bindings are scoped to their block or case body.

### 6.2 Declaration forms

| Form | Meaning | Where |
|---|---|---|
| `X :: e` | constant; type inferred | module, block |
| `X : T : e` | constant of type `T` | module, block |
| `x := e` | variable; type inferred | block |
| `x : T = e` | variable of type `T` | block |
| `x : T` | variable initialised to the zero value of `T` (must be zeroable) | block |
| `a, b := f()` | multiple variables (§8.1) | block |

- Constant initialisers are evaluated at compile time (§13). Variables are mutable. Parameters, `for`/`if`/`while`/`case` bindings are immutable.
- A constant whose type contains a pointer, slice or `any` (other than `string`, which is permitted) is an error: constants are values in read-only static data and nothing may write through them.
- `pub` is permitted only on module-scope declarations (§11.4).

### 6.3 Order and cycles

- Module-scope declarations are order-independent: any may refer to any other in the module.
- A block-scope variable is visible from the end of its declaration to the end of the block. A block-scope constant is visible from the start of its declaration (so a local function constant can recurse); a constant whose value depends on itself is an error.
- A cycle in the evaluation of constants or types (other than through pointer, slice or optional-pointer indirection in type definitions) is an error.

### 6.4 Shadowing and uniqueness

- Within one module scope, a name may be declared once. A module-scope declaration may not use the name of a universe identifier (exceptions: `std/core` declares `System` and `Allocator`, which the universe aliases, §18.2, and `std/c` declares its C type aliases `int`, `uint`, `float`, …, §14.12).
- A block-scope declaration, parameter, or binding **may not** use a name already declared in an enclosing block scope or the function scope of the same function. It **may** shadow module-scope and universe names.
- `_` declares nothing and never conflicts.

### 6.5 Definite initialisation [v0]

v0 uses declaration-site rules only; no flow analysis.

1. A variable declared `x : T` (no initialiser) must have a zeroable `T`.
2. A composite literal of a struct type must give a value for every field whose type is not zeroable; omitted zeroable fields are zero. A struct literal `T.{}` with no elements denotes the zero value and requires `T` zeroable.
3. An array literal must give all `N` elements, or none (`[N]T.{}`, zero value, requires `T` zeroable).
4. Allocation always takes an initial value or requires a zeroable element type (`mem.new(a, v)`, `mem.make(T, a, n)` requires `is_zeroable(T)`, `mem.make_fill(a, n, v)`).
5. A function's results are produced only by `return` expressions; `_` provides a poison value on the error path (§9.4).

These rules guarantee that no value of a non-zeroable type is ever observed uninitialised. [later] Flow-sensitive definite assignment may relax rule 1.

## 7. Expressions [v0]

### 7.1 Literals and the expected type

#### 7.1.1 Untyped literals

An **untyped literal expression** is an INT, FLOAT or CHAR literal, `-` applied to one, a parenthesized one, or a binary arithmetic/bitwise operator both of whose operands are untyped literal expressions (folded at compile time). Every expression that is not an untyped literal expression has a type.

#### 7.1.2 Expected type

Some positions supply an **expected type**: the declared type in `x : T = e` and `X : T : e`; a parameter's type for a call argument (after `$` inference, §12.2); a result type for a `return` expression; a field type in a struct literal; the element type in an array literal; the left side's type in assignment `p = e` and `p op= e`; the operand type in a `case` of a switch; the other operand in a binary operator or comparison when that operand is typed; the type argument in `cast(T, e)` is *not* an expected type (the operand is typed on its own).

#### 7.1.3 Typing rule

An untyped literal expression takes the expected type if there is one, otherwise the default: `int` for INT, `f64` for FLOAT, `rune` for CHAR. Then:

- an INT may take any integer type, float type, `rune`, or `distinct` of these, and must be exactly representable;
- a FLOAT may take a float type only;
- a CHAR may take `rune` or any integer type in which its code point fits (so `s[i] == 'a'` compares `u8` with `u8`);
- if both operands of a binary operator are untyped, the whole expression is typed as one literal.

A literal that does not fit its type is an error. Named constants are typed (`N :: 10` has type `int`); write `N : u8 : 10` for another type.

#### 7.1.4 The implicit conversions

These are the only implicit conversions: (1) untyped literal typing above; (2) a value of type `T` where `?T` is expected is wrapped; (3) `none` where `?T` is expected; (4) the return placeholder `_` (§9.4); (5) an argument of type `T` (not itself `any`) for a `..any` variadic parameter becomes an `any` referencing a caller-owned temporary copy (§9.7).

### 7.2 Identifiers and selection

`x.f` is resolved by the kind of `x`:

| `x` is | `x.f` means |
|---|---|
| a module | the module's declaration `f`; must be `pub` unless in the same module |
| a struct value or place, or `*S` | field `f` (auto-deref one level); must be `pub` or in the declaring module |
| a union value, or `*U` | `?P` copy of variant `f`'s payload (§5.13) |
| an enum type `E` | the member `E.f` |
| a union type `U` | the variant constructor `U.f` (call it with the payload, or use bare for payloadless) |

A module name may appear only as the left operand of `.`. Type names may appear wherever an expression of type `type` is valid.

### 7.3 Implicit selectors

`.m` (and `.m(payload)`) require an expected type that is an enum, union, or optional of one, and denote that type's member or variant `m`. Without an expected type `.m` is an error.

### 7.4 Indexing

`a[i]` where `a` is `[N]T`, `*[N]T`, `[]T` or `string`; `i` may have any integer type. Traps unless `0 ≤ i < len(a)`. For arrays and slices the result is a place of type `T`; for strings, a non-place `u8`.

### 7.5 Slicing

`a[lo..hi]`, `a[..hi]`, `a[lo..]`, `a[..]` (missing `lo` = 0, missing `hi` = `len(a)`), where `a` is `[]T`, `string`, `*[N]T`, or an array **place** (which makes a local array boxed, §14.6). Traps unless `0 ≤ lo ≤ hi ≤ len(a)` (plus the boundary rule for strings, §5.6). The result is `[]T` (`string` for strings) and shares memory with `a`. Slicing does not access memory and so performs no generation check.

### 7.6 Calls

- `f(a1, …, an)`: `f` is a function value, a builtin, or a type-function. The arguments match the parameters positionally, excluding parameters inferred from types (`x: $T` binds `T` — §12.2), and must be assignable to the parameter types.
- A call to a function with 0 results is a statement only. A call with 1 result is an expression of that type. A call with ≥ 2 results may appear only as the entire right side of `:=` or `=` with that many left elements, as the entire operand list of `return` in a function with identical result types, or as a statement (§8.3).
- A call to an `unsafe fn` is permitted only in an unsafe context (§14.9).
- Calls to variadic functions are described in §9.7.
- A call whose callee is a type and whose single argument is an expression is an error (conversions are written `cast(T, x)`).

### 7.7 Composite literals

`T.{ … }` or, with an expected type, `.{ … }`.

- **Struct:** elements must all be `field = value` (each field at most once). Omitted fields are zero (they must be zeroable). Outside the declaring module, a literal of a struct with any non-`pub` field is an error, except the empty literal `T.{}`.
- **Array:** elements are positional; exactly `N` of them, or none. `[_]T.{…}` takes `N` from the element count.
- **Empty literal** `T.{}` is the zero value of any zeroable `T` (including slices, strings, optionals, enums with a zero member).
- **Expected optional:** with an expected type `?T`, `.{}` is the zero value of `?T` (`none`), and a non-empty `.{ … }` is a literal of `T`, which is then wrapped (§7.1.4).
- **Unions** are built with variant constructors (§5.13), not literals.
- Literals are values (not places); `&T.{…}` is an error.

### 7.8 Operators

| Operator | Operand types | Result |
|---|---|---|
| `+ - * /` | same integer or float type | same |
| `%` | same integer type | same |
| `+% -% *%` | same integer type | same |
| `& \| ^` | same integer type | same |
| `<< >>` | integer, integer | left type |
| unary `-` | signed integer or float | same |
| unary `~` | integer | same |
| `!` `&&` `\|\|` | `bool` | `bool` |
| `== !=` | same type: number, `bool`, `rune`, enum, `Error`, `string`, pointer, `any`, function, `rawptr`, `type`; or `?T` against `none` | `bool` |
| `< <= > >=` | same integer, float or `rune` type | `bool` |
| unary `&` | a place (§7.11) | `*T` |

`&p` where `p` is a place of type `T` yields a `*T` sharing `p`'s allocation header (§14.5). Not permitted on: parameters, constants, `for`/`if`/`case` bindings, string bytes, union or optional payloads (none of which are places that can be addressed).

### 7.9 Conversions

All conversions are explicit builtin calls; none happen implicitly (except §7.1.4).

| Call | Permitted | Behaviour |
|---|---|---|
| `cast(T, x)` | integer ↔ integer | traps if the value does not fit |
| | integer → float | rounds to nearest-even, never traps |
| | float → integer | truncates toward zero; traps if NaN or out of range |
| | float ↔ float | rounds to nearest-even (overflow gives ±inf) |
| | integer ↔ enum | to enum: traps if not a member's value; from enum: traps if it does not fit |
| | integer ↔ `rune` | to rune: traps if not a scalar value; from rune: traps if it does not fit |
| | `bool` → integer | `0` / `1` |
| | `distinct T` ↔ `T` | no check |
| | `rawptr` ↔ `uint` | **unsafe only** |
| `truncate(T, x)` | integer → narrower or equal integer | keeps the low bits |
| `bitcast(T, x)` | between `f32`/`i32`/`u32`, or between `f64`/`i64`/`u64` | reinterprets bits |
| `to_any(p)` | `*T` → `any` | references `p.*`; records `type_id(T)` |
| `from_any(T, a)` | `any` → `*T` | traps if the recorded type id is not `type_id(T)` |

### 7.10 Evaluation order

Strictly left to right: the callee before the arguments; arguments in order; left operand before right operand; `&&`/`||` short-circuit. All implicit checks (bounds, generation, overflow) are performed at the moment of the access or operation they guard — so `a[i] = f()` evaluates `a`, then `i`, then `f()`, and only then checks `i` against `len(a)` and the generation of `a`, and stores.

### 7.11 Places

A **place** is a memory location that can be assigned and addressed:

- a local variable (not a parameter, constant or binding);
- `p.*` for a pointer `p`;
- `x.f` where `x` is a struct place or a pointer to a struct;
- `a[i]` where `a` is a slice (always a place, whatever expression produced the slice), an array place, or `*[N]T`.

Assignment requires a place. `string` bytes, function results, literals and constants are not places.

### 7.12 Observable behaviour [v0]

- An **observable effect** is: a call through a function value (this includes every capability operation: output, input, file access, allocation, the clock), a call to a `#foreign` function, and the entry and exit of a parallel statement (§15).
- The **observable behaviour** of an execution is (1) the sequence of observable effects it performs, each with its callee and the values of its arguments, including the contents of all memory reachable from the arguments at the moment of the call; and (2) how it ends: the exit status returned by `main`, or a trap together with its **trap report** — the kind, message, source location, condition text and call site of §17.2 (backtraces are not part of the report for this purpose).
- Every conforming implementation — the interpreter, the `c` target and the native targets, at every optimisation tier — must produce the same observable behaviour for the same program and inputs (the values returned by effects). Timing, memory addresses, the amount of memory used, and backtraces are not observable. This is what makes cross-backend differential testing meaningful.

### 7.13 Permitted optimisations [v0]

The following transformations are always permitted because they cannot change observable behaviour. Anything else must be proven not to change it.

1. **Hidden pass-by-reference.** An argument may be passed by a hidden reference to the caller's storage instead of by copy if the argument is a temporary, a parameter, or a local variable that is not boxed (§14.6) — such storage cannot be reached by any reference, so the callee cannot observe the difference — **or** the callee is pure (§9.8), since a pure function writes nothing through references. Otherwise (a boxed local, or a value read from memory through a reference, passed to an impure callee) the value is copied. (Parameters are immutable and not addressable, so the callee can never write to the storage either.)
2. **Result location.** A call's results may be written directly into the caller's destination instead of through a temporary if the destination is a temporary or a non-boxed local and it is not also passed by hidden reference to the same call; otherwise the results go through a temporary and are then stored.
3. **Inlining** is always permitted. There are no inlining attributes ([later] possibly `#inline` / `#noinline` hints). An inlined call must preserve the trap report — kind and source location; a `requires` violation still reports the clause and blames the call site, an `ensures` violation blames the callee — and the order of observable effects. The debug tier does not inline.
4. **Trap motion.** Checks may be moved, merged, hoisted out of loops or removed when proven to pass, and a trap may be raised earlier or later than its source position, but never across an observable effect, and the report is always that of the trap source-order execution would raise first. Precisely: if executing the program in source order performs effects `e1 … en` and then traps with report `R`, the optimised program performs exactly `e1 … en` (with the same arguments) and then traps with report `R`; if source order does not trap, neither does the optimised program. So a value that would have trapped (an overflowed integer, an out-of-bounds index) can never reach an effect, and a hoisted check that fails must fall back to finding the exact first trap (e.g. by running an unoptimised version of the loop).
5. **Asserts as facts.** After `assert(c)` (and an enabled `audit`, `requires` or `ensures`) the optimiser may assume `c` (§16). Disabled audits are never assumed.

Free reordering of traps across effects is not permitted; see `design.md` §17 for why.

## 8. Statements [v0]

### 8.1 Declarations and assignment

- `a, b := e1, e2` and `a, b := f()`: the right side supplies exactly as many values as there are left identifiers. Identifiers already declared **in the same block** are assigned (their types must match); the others are declared. At least one identifier must be new (`_` does not count). An identifier declared in an *enclosing* block may not appear (that would be shadowing, §6.4).
- `p = e`; `p1, p2 = e1, e2`; `p1, p2 = f()`: evaluate the left places' operands left to right, then the right side left to right, then store left to right (each store performing its checks, §7.10). So `a, b = b, a` swaps.
- `p op= e` evaluates `p` once and is otherwise `p = p op e`.
- `_ = e` and `_, x = f()` discard values.

### 8.2 Error results may not be ignored

A value of type `Error` produced by a call may not be silently dropped:

- a call used as a statement (§8.3) whose results include an `Error` is an error;
- a block-scope variable of type `Error` that is never read is an error ("error value is never checked").

Discard explicitly with `_` (`_ = io.write_str(w, s)`, `n, _ := f()`).

### 8.3 Expression statements

The only expression permitted as a statement is a call. Its results, if any, are discarded, subject to §8.2.

### 8.4 `if` and `while`

- `if c { … } else if d { … } else { … }` — `c`, `d` are `bool`.
- `if v := e { … } else { … }` — `e` has type `?T`; if it holds a value, `v: T` (a copy, immutable) is bound in the then-block. Not visible in `else`.
- `while c { … }` repeats while `c` is true. `while v := e { … }` evaluates `e` (type `?T`) before each iteration and runs the body with `v` bound while it holds a value. An infinite loop is `while true { … }`.

### 8.5 Labels, `break`, `continue`

`name: for …`, `name: while …`. `break` / `continue` without a label refer to the innermost enclosing `for` or `while` (a `switch` is not a target); with a label, to the labelled loop, which must enclose the statement in the same function. `break`/`continue` may not leave a `defer` body or a `parallel for` body (`continue` in a `parallel for` body is allowed and ends the iteration).

### 8.6 `for`

| Form | Iterates | Bindings |
|---|---|---|
| `for i in a..b` | integers `a ≤ i < b` | `i` has the common type of `a`,`b` (integer); no iterations if `a ≥ b` |
| `for x in s` / `for x, i in s` | elements of an array, `*[N]T` or slice | `x: T` copy; `i: int` index |
| `for &x in s` / `for &x, i in s` | elements of a slice, `*[N]T` or array place | `x: *T` to the element |
| `for c in str` / `for c, i in str` | runes of a string | `c: rune`; `i: int` byte offset |

- The range bounds, the slice or string header, or the address of the array place, are evaluated **once** before the first iteration; assignments to the source variable inside the loop do not change the iteration. An array that is not a place (a constant, a call result) is evaluated once into a hidden temporary; `for &x` requires a place.
- Bindings are immutable and are fresh in each iteration. `_` may be used for either binding.
- Element access performs the usual checks at each iteration (generation; bounds are implied by the loop).

### 8.7 `switch`

```
switch e {
case v1, v2:  stmts
case .variant(p): stmts
else: stmts
}
```

- The operand type must be an integer type, `rune`, `bool`, an enum, `Error`, a union, a pointer to a union (auto-deref), or `any` (a *type switch*). [later] `string`.
- For non-union operands, each case value is a comptime-known value of the operand type (enum members may be written `.m`); duplicates are an error.
- For union operands, each case is `.v` (payloadless or payload ignored), `.v(name)` binding an immutable **copy** of the payload (`_` to ignore), or a list `.a, .b` of variants without bindings. Each variant at most once.
- For `any` operands, each case is `T(name)` or `T`, where `T` is a type expression (written as a call; parenthesize compound types: `case ([]u8)(b):`). The case matches if the dynamic type id is `type_id(T)`; `name` is bound to an immutable **copy** of the referenced value (generation-checked load). A list of types without bindings is allowed. Each type at most once (`int` and `i64` are the same type). Use `from_any` when a reference rather than a copy is wanted.
- **Exhaustiveness:** a switch on an enum, union or `bool` must cover every member/variant/value or have an `else` clause; a switch on any other type must have an `else` clause.
- Exactly one clause runs; there is no fallthrough. An empty clause body does nothing.

### 8.8 `defer`

- `defer S` (a block or a simple statement) schedules `S` to run when control leaves the **enclosing block**, by any path: falling off the end, `break`, `continue` or `return`. Multiple defers in a block run in reverse order of their execution.
- A `defer` runs only if control reached it. The compiler lowers defers statically onto every exit path; there is no runtime allocation.
- `S` may not contain `return`, nor `break`/`continue` that would leave `S`.
- On `return`: the return expressions are evaluated first, then the defers of all blocks being left run (innermost first), then `ensures` clauses are checked (§9.5).
- Traps do not run defers (§17).

### 8.9 `return`

`return` with no expressions in a function without results; otherwise exactly one expression per result (or a single call returning exactly the result types). See §9.4 for `_`.

### 8.10 Terminating statements and missing returns

A function with results must not be able to reach the end of its body. A statement **terminates** if it is: `return`; a call to `panic`; a block (including an `unsafe` block) whose last non-empty statement terminates; an `if` with an `else` where both branches terminate; a `while true` loop containing no `break` that targets it; a `switch` that is exhaustive (or has `else`) and every clause body terminates. Otherwise reaching the end is an error.

### 8.11 `unsafe` and `#unchecked` blocks

`unsafe { … }` makes its body an unsafe context (§14.9). `#unchecked { … }` [later] removes implicit checks in its body (§14.10). Neither introduces anything else; both are ordinary blocks for scoping and `defer`.

## 9. Functions and contracts [v0]

### 9.1 Declaration

```
name :: fn(p1: T1, p2: T2) -> (r1: R1, r2: R2)
    requires P
    ensures  Q
{
    body
}
```

A function is a constant whose value is a function literal. Functions may be declared at module or block scope.

### 9.2 Parameters

- Each parameter has a name and a type. Names are unique. `$` marks compile-time parameters (§12).
- Parameters are **immutable** and **cannot be addressed**. To mutate or take the address of a parameter's value, copy it into a local.
- Arguments are passed **by value** (copied). Mutation through a callee is done by passing a pointer. When the implementation may pass by hidden reference instead is defined in §7.13.

### 9.3 Results

- A function has zero or more results. Results are either all named or all unnamed. Result names are **not** variables: they exist only so that `ensures` clauses can refer to the returned values.
- The internal calling convention is implementation-defined (the native backend uses registers for up to 8 result words); C ABI only at FFI boundaries [later].

### 9.4 The return placeholder `_`

In `return e1, …, en`, an operand may be `_`, meaning the poison value of that result's type (§5.21). It is permitted only in a function whose **last result has type `Error`**, only for results other than the last, and the last operand must not be the literal `ok`. At runtime, if a `return` containing `_` executes with an `ok` error value, it traps ("placeholder returned without an error"). This is the only way to "return nothing" for a non-zeroable result on the error path.

### 9.5 Contracts

- `requires E` — precondition. Evaluated in order on entry, after parameters are bound. A violation traps and blames the **caller**: the report shows the clause and, where available, the call site (§17.2).
- `ensures E` — postcondition. Evaluated in order on every `return`, after defers ran, with result names bound to the returned values. A violation blames the **callee**.
- `old(e)` may appear only inside `ensures`. `e` is evaluated on entry, after the `requires` clauses, and its value saved (a shallow copy: `old(s.items)` saves the slice header, not the elements). `e` may not refer to result names or contain `old`.
- **Error functions:** if the function's last result is `Error`, `ensures` clauses are evaluated only on returns whose error is `ok`.
- `requires audit E` / `ensures audit E` are evaluated only when audits are enabled (§20). Disabled clauses are not evaluated and never assumed.
- **Compile-time clauses:** a `requires` clause that mentions only `$` parameters and comptime-known values is evaluated at instantiation; a violation is a compile error reported at the call site (§12.4).
- **Constant-argument clauses:** at a direct call, a `requires` clause all of whose referenced parameters receive comptime-known arguments is evaluated at compile time; a violation is a compile error at the call site (even if the call is never executed). For this rule `len(xs)` of a variadic parameter receiving a listed (not spread) argument list is comptime-known, the arguments themselves are not. Evaluations are cached by (function, clause, argument values) and limited to 10⁵ interpreter steps each; a clause exceeding the limit is left to the runtime check (deterministically, since step counts are deterministic). This is how `fmt.print` checks its format string (§18.4).
- **Purity:** a contract expression (and the condition and message arguments of `assert`/`audit`) is *pure*: it may call only **pure functions** (§9.8) and builtins (`panic` excluded), and may not call through a function value. (Assignment is a statement, so an expression cannot assign.) Since every capability operation is a call through a function value, and allocation and I/O are capability operations, contracts can perform neither; and since pure functions write only their own locals, a contract cannot change state the program observes.
- Lowering: `requires` is a prologue in the callee (one copy); `ensures` is a check before each return. Calls through function values check the callee's contracts too.

### 9.6 Function literals

A function literal may refer to its own parameters and locals, to module-scope and universe names, and to comptime-known names of enclosing scopes (block-scope constants, `$` parameters of an enclosing generic function). Referring to a runtime local or parameter of an enclosing function is an error. Function literals therefore never allocate.

### 9.7 Variadic functions [v0]

```
pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
sum       :: fn(xs: ..int) -> int
```

- Only the **last** parameter may be variadic, written `name: ..T`. It may not be a `$` parameter itself, but `T` may mention inferred variables (`xs: ..$T`). Inside the callee `name` has type `[]T`. A variadic function's type is written the same way (`fn(xs: ..int) -> int`) and is distinct from `fn(xs: []int) -> int`.
- **Listing:** `sum(1, 2, 3)` — the arguments after the fixed parameters (zero or more) are each typed with expected type `T` and stored, in order, into a hidden array temporary in the **caller**; the callee receives a slice of it (the empty slice for zero arguments). The temporary is a boxed local of the caller (§14.6), one per call site, so the slice is valid for the rest of the caller's invocation and may escape safely; it is overwritten each time that call site executes.
- **Spreading:** `sum(..xs)` with `xs: []T` passes `xs` itself (no copy). A spread must be the only argument for the variadic parameter: `f(a, ..s)` is valid, `f(a, x, ..s)` is not.
- **`..any`:** for a variadic parameter of type `..any`, each listed argument of type `T ≠ any` is first copied into its own caller temporary (a boxed local of the caller, one per argument position per call site) and passed as an `any` referencing that copy with type id `type_id(T)` (§7.1.4). Untyped literals take their default type (`int`, `f64`, `rune`). An argument already of type `any` is passed unchanged. The callee inspects the arguments with a type switch (§8.7) or `from_any`.
- Inference: for `xs: ..$T`, `T` is bound by the first listed argument (or the element type of a spread); the remaining listed arguments must then have type `T`.

### 9.8 Pure functions [v0]

Purity is **inferred**, never declared. It is computed once over the whole program after all bodies (and generic instantiations) are typechecked, and is needed only to check contracts and asserts.

A function (or generic instantiation) is **locally impure** if any of these holds; otherwise it is *locally pure*:

1. it is an `unsafe fn`, or its body contains an `unsafe` block (which also covers every `#foreign` call) or a `parallel` statement;
2. its body writes to a place (assignment, compound assignment) that is not **local-rooted**: a place is local-rooted if it is a local variable of the function, or a field selection or array-index of a local-rooted array or struct place — reaching it involves no dereference (no `.*`, no auto-deref of a pointer, no slice or string indexing);
3. its body calls a function value (a call whose callee is not a constant naming a function or builtin), or calls the builtin `panic`.

A function is **impure** if it is locally impure or calls, directly or transitively, a function that is locally impure; otherwise it is **pure**. (Equivalently: purity is the greatest fixed point, so mutually recursive functions are pure unless one of them is locally impure.) Computation: record for each function its local verdict and its list of direct callees while typechecking its body; then propagate impurity backwards along call edges with a worklist — linear in the size of the call graph. Builtins other than `panic` are pure. A pure function cannot perform I/O or allocate (both need a capability), and cannot modify memory its caller can observe — it may only read through references and write its own locals.

A contract or assert that calls an impure function is an error naming the first reason found on the chain (e.g. "`valid` is impure: `check` writes through parameter `s` at stack.w:12:5").

## 10. Errors [v0]

### 10.1 Model

Errors are explicit values of type `Error` (32 bits; `ok` = 0). By convention a fallible function returns `Error` as its **last** result. There is no implicit propagation, no `try`, no exceptions, no unwinding. Success costs one compare of a register against zero.

### 10.2 Declaring errors

```
pub NotFound :: error "file not found"
```

- `error STRING` is permitted only as the entire initialiser of a module-scope constant declaration without a type annotation. Each such declaration defines one distinct error. Its value is a nonzero id.
- An alias `pub NotFound :: core.NotFound` is the same error (same id).
- **Id assignment:** after the whole program is checked, error declarations are sorted by canonical name (`modulepath.Name`) and numbered from 1. Ids are therefore deterministic for a given program but not stable across programs; never persist them.
- `error_name(e) -> string` returns the canonical name (`"std/core.NotFound"`; `"ok"` for `ok`). `error_message(e) -> string` returns the declared message (`"no error"` for `ok`). Both are table lookups in static data.

### 10.3 Using errors

```
data, err := fs.read_all(sys.fs, sys.alloc, path)
if err != ok { return _, err }
switch err { case ok: … case core.NotFound: … else: … }
```

- §8.2 forbids silently dropping an `Error`.
- When the error result is not `ok`, the other results are unspecified-but-valid values (usually zero or poison) and should not be used.
- Errors carry no payload. **Context travels through explicitly passed parameters**: a function that wants to report details (path, line, column, expected token) takes a `d: *diag.Sink` (§18.4) and calls `diag.report(d, err, …)` before returning `err`. Nothing is allocated implicitly.
- Asserts are for programmer bugs; errors are for expected failures (I/O, malformed input, resource exhaustion). Never assert on external input.

### 10.4 Error-return traces [later]

In debug and test builds, each thread has a fixed-size ring buffer (32 entries) of return-site locations. Executing `return …, e` where `e` is a declared error constant clears the buffer and records the site; executing `return …, e` where `e` is any other expression records the site if `e != ok` at runtime. The cost on the success path is one compare at returns whose error operand is not the literal `ok`. `std/diag.trace() -> []diag.Loc` returns a copy of the current buffer contents into a caller-supplied buffer. Traces are a debugging aid; their contents are not part of program semantics.

## 11. Modules [v0]

### 11.1 Modules and files

- A **module** is a directory. All files whose names end in `.w` directly in that directory (not subdirectories) belong to it, processed in byte-wise sorted file-name order (order matters only for diagnostics). A module has one namespace shared by all its files.
- A **package** is a directory tree with a name: `std` (the standard library, shipped with the compiler) and the **project** (the directory given to the compiler). [later] Additional packages are given as `name=dir` roots by the build.
- The **root module** is the project directory itself; it must declare `main` (§18.1) unless building tests only.

### 11.2 Imports

```
fs  :: import "std/fs"
lex :: import "front/lexer"
```

- An import is an ordinary module-scope constant declaration whose value is a module. It is visible in every file of the importing module (module scope, §6.1). Block-scope imports are an error.
- **Path syntax:** one or more segments separated by `/`, each segment matching `[a-z0-9_]+`.
- **Resolution:** if the first segment names a package (`std`, or a configured root), the rest of the path is relative to that package's directory; otherwise the whole path is relative to the project directory. A path that does not name a directory containing at least one `.w` file is an error. A module may not import itself.
- **Canonical module path:** `std/…` for the standard library; the project-relative path for project modules; the empty string for the root module (displayed as `main`).
- Import cycles are permitted (declarations are order-independent across the whole program).

### 11.3 Module values

A module value can only be used as the left operand of `.`; it cannot be stored, passed or compared. `pub m :: import "…"` re-exports the module as `thismodule.m`.

### 11.4 Visibility

- Every module-scope declaration is **internal** (visible only inside its module) unless prefixed with `pub`.
- **Struct fields** are internal unless marked `pub`, independently of the struct's own visibility. Outside the declaring module (the module containing the `struct` expression; for type-function results, the type-function's module):
  - reading, writing or addressing a non-`pub` field is an error;
  - a composite literal of a struct with any non-`pub` field is an error, except the empty literal `T.{}`;
  - the zero value (`x : T`, `T.{}`) and copying are always permitted.
- Enum members and union variants are as visible as the type.
- A type with internal fields is how a module enforces invariants (e.g. `str.Builder`): only the module's functions can construct non-zero values or modify them. Module authors must make the zero value valid or make the type non-zeroable.
- Signatures of `pub` declarations may mention internal types; outside code then cannot name the type but can hold values of it.

## 12. Generics and compile-time parameters [v0]

### 12.1 Compile-time parameters

- `$T: type` — an explicit compile-time parameter, passed positionally like any argument: `mem.make(int, a, 10)`.
- `$N: int` (any type) — an explicit compile-time value parameter.
- `x: P` where the type `P` contains `$T` (e.g. `x: $T`, `xs: []$T`, `l: *List($T)`) — `T` is an **inferred** compile-time parameter: it is not passed; it is bound by matching the argument's type against `P`. Each `$T` occurrence in a parameter type declares `T` once; later parameters and the result types refer to it as `T`.
- Arguments for `$` parameters must be comptime-known (§13.2).
- A function with any `$` parameter is **generic**. Each distinct tuple of compile-time arguments yields one **instantiation**, cached by (function, arguments). Type arguments are compared by identity; value arguments by value (strings by content). Since every instantiation's body is checked in full, a generic that calls itself with ever new compile-time arguments does not terminate; implementations bound the nesting of instantiations (stage 0: 100) and report exceeding it as a compile error.

### 12.2 Inference by pattern matching

Parameters are processed left to right. For a parameter whose type pattern contains unbound `$` variables, the argument is typed without an expected type and its type is matched against the pattern:

- `$T` matches any type and binds `T` (an untyped literal argument is first given its default type);
- `*P`, `?P`, `[]P`, `[N]P` (where `N` may be `$N`) match the corresponding type constructor and recurse;
- `F(P1, …, Pk)` where `F` is a type-function matches a type that is the memoized result of `F(A1, …, Ak)`, recursing on each `Pi` against `Ai`;
- anything else must be identical to the argument type.

A variable bound twice must bind identical types. After a parameter's variables are bound, later parameters' types are known and supply expected types to their arguments. An unbound variable after all arguments is an error.

### 12.3 Type functions

A function whose result type is `type` (and therefore runs only at compile time) is a **type function**:

```
pub List :: fn($T: type) -> type {
    return struct {
        items: []T
        count: int
    }
}
```

Type-function calls are memoized (§5.20), so `List(int)` denotes one type. The created struct's fields are visible according to the type function's module.

### 12.4 Constraints are `requires` clauses

There are no traits, interfaces or concept declarations. Requirements on compile-time parameters are `requires` clauses that mention only compile-time parameters; they are evaluated once per instantiation, and a violation is a compile error at the call site:

```
sum :: fn(xs: []$T) -> T
    requires type_kind(T) == .integer || type_kind(T) == .float
{ … }
```

The body of a generic function is typechecked **per instantiation**, after its `requires` clauses passed. Errors in the body are reported with the instantiation chain. Type predicates available in v0: `type_kind`, `is_zeroable`, `size_of`, `align_of`, `type_name` (Appendix A); `type_info` [later].

### 12.5 Runtime polymorphism: capability structs and `any`

Runtime polymorphism uses plain structs of function values plus a type-erased data pointer:

```
pub Writer :: struct {
    pub data:      any
    pub write:     fn(data: any, bytes: []u8) -> Error
    pub write_str: fn(data: any, s: string) -> Error
}
```

- `to_any(p: *T) -> any` stores the checked reference and `type_id(T)`.
- `from_any(T, a)` returns the reference as `*T` if `a`'s type id is `type_id(T)`, and traps otherwise. `any_is(a, T) -> bool` tests without trapping; `any_id(a) -> u32` and `any_type_name(a) -> string` expose the dynamic type.
- Type ids are `u32`, nonzero, assigned after checking by sorting all types that reach `type_id`/`to_any` by canonical name (§5.20) and numbering from 1; deterministic for a given program.
- Capability values contain pointers, so they cannot be compile-time values (§6.2). Devirtualisation is left to the optimising tier (inlining of a known function value). Code that must be specialised can be written generic over the concrete implementation type (`b: *$B`) and call that implementation's functions directly.

## 13. Compile-time execution

### 13.1 What runs at compile time [v0]

The following are evaluated by the compiler's IR interpreter:

- initialisers of all constants (`X :: e`, `X : T : e`), at module or block scope;
- every expression in a type position (declared types, parameter/result/field types, array lengths, `cast`/`size_of`/… type arguments) and every argument for a `$` parameter;
- `#run e`, anywhere an expression is allowed: `e` is evaluated at compile time and the result replaces the expression;
- `requires` clauses on compile-time parameters (§12.4);
- type-function calls.

Any function may be called at compile time, including recursive and generic ones, with the full language (loops, slices, allocation through an allocator passed to it, `unsafe` code). Compile-time code is **always fully checked**: every trap condition of §17 is detected, `#unchecked` is ignored, `audit`s are enabled, and `unsafe` raw accesses are checked against the interpreter's allocations. A trap during compile-time evaluation is a compile error that reports the trap and the compile-time call stack.

### 13.2 Comptime-known

An expression is **comptime-known** if it is a literal; a constant; a `$` parameter; a builtin type query (`size_of`, `type_kind`, …; not `type_id`, whose values are assigned after checking, §12.5) on comptime-known operands; `#run e`; a type expression; or an operator applied to comptime-known operands (folded with runtime semantics — a trap is a compile error).

### 13.3 Results that cross into the program [v0]

A compile-time value used at runtime is **materialised** into the program's read-only static data. Permitted: numbers, `bool`, `rune`, enums, `Error`, `string` (the bytes are placed in static data, §14.4), function values, and arrays/structs/optionals/unions of these. Values containing `*T`, `[]T`, `any` or `rawptr` cannot be materialised (error), and `type` values exist only at compile time. Memory allocated during a compile-time evaluation does not survive it.

### 13.4 The compile-time `System` [later]

`#system` is an expression of type `*System`, permitted only lexically inside the operand of `#run`. It is the compiler's sandboxed System:

- `fs` reads files inside the package roots only (writes fail with `PermissionDenied`); every file read is recorded (path and content hash) as an input of that evaluation;
- `alloc` allocates in the evaluation's private interpreter heap;
- `args` is empty; `env`, `clock`, `random`, `net`, `threads`, `ui`, `process` are present but every operation fails with `PermissionDenied` (unless the build program grants them).

There is no other way for compile-time code to reach the outside world.

### 13.5 Determinism and caching

- Each `#run` occurrence (per instantiation of its enclosing generic function) is evaluated **exactly once** per build. Constant initialisers likewise. Type-function calls and generic instantiations are memoized by (function, compile-time arguments).
- Each evaluation runs in its own fresh interpreter heap; no state is shared between evaluations except through values passed as arguments. Together with §13.4 this makes every evaluation a deterministic function of its arguments, the IR of the code it runs, and its recorded inputs, independent of the order in which the (parallel) typechecker schedules evaluations.
- The interpreter enforces a step limit (default 10⁹ IR instructions per evaluation) and a heap limit (default 1 GiB); exceeding either is a compile error. Both are configurable by the build.
- [later] Results of `#run` are cached across builds keyed by a hash of (IR of all reachable code, arguments, recorded inputs).

### 13.6 Host and target

Compile-time code runs on the host but observes the **target**: `size_of`, `align_of`, layouts and integer behaviour are those of the target (§14.11). [later] `build.target()` describes the target architecture and OS. [later] Compile-time FFI (calling native host code) is available only in the native compiler and never in the compiler's own sources (`design.md` §13).

### 13.7 Type introspection

[v0] `size_of(T)`, `align_of(T)`, `type_name(T) -> string`, `type_id(T) -> u32`, `type_kind(T) -> TypeKind`, `is_zeroable(T) -> bool`, `type_of(e) -> type` (`e` is not evaluated). `type_id` is a runtime value only (§12.5): evaluating it during compile-time execution traps.

`TypeKind :: enum { boolean; integer; float; rune; string; array; slice; pointer; optional; record; enumeration; tagged; function; error_value; any_value; raw_pointer; type_value }` (`record` = struct, `tagged` = union). For a `distinct` type, `type_kind` reports the kind of its base.

[later] `type_info(T) -> TypeInfo`, a union describing the type in full: integer signedness and bits; element types; array length; struct fields (`name`, `type`, `offset`, `is_pub`); enum backing type and members (`name`, `value`); union variants; function parameter and result types; `distinct` base.

### 13.8 `#insert` [later]

`#insert e`, where `e` is a comptime-known `string`, may appear as a top-level declaration or as a statement. The string is parsed as a sequence of top-level declarations (resp. statements) and spliced in place, in the scope of the insertion point, without hygiene. Diagnostics inside inserted code refer to the `#insert` site plus an offset into the generated text. At module scope, name lookups that fail while a module still has unexpanded `#insert`s are suspended until those are expanded.

## 14. Memory and safety

### 14.1 Principles [v0]

Safe code has **no undefined behaviour**. Every operation either has a defined result or traps. Memory safety rests on four rules, adapted from Fil-C to manual allocation:

1. Every reference (`*T`, `[]T`, `string`, `any`) carries a capability — the location of its allocation header and the generation it expects — and every access checks it.
2. Safe code cannot forge references: no integer↔pointer conversion, no pointer arithmetic, no reinterpretation of bytes as references, no untagged unions.
3. Memory with a header is never reused under the same generation (§14.8).
4. Safe code cannot observe uninitialised memory (§6.5) and cannot form interior pointers into memory whose type can change under it (union and optional payloads, §14.7).

### 14.2 Representation of references [v0]

All fields little-endian.

```
*T        (16 bytes)  { addr: u64 @0, gen: u32 @8, hoff: u32 @12 }
[]T       (24 bytes)  { addr: u64 @0, gen: u32 @8, hoff: u32 @12, len: u64 @16 }
string    (24 bytes)  same as []u8
any      (24 bytes)  { addr: u64 @0, gen: u32 @8, hoff: u32 @12, tid: u32 @16, pad: u32 @20 }
fn(…)     (8 bytes)   { code address }
rawptr    (8 bytes)   { address }
```

- `addr` is the address of the referenced object (for slices and strings, of element 0).
- `hoff` is the distance in bytes from the allocation header to `addr`: **header address = addr − hoff**.
- `gen` is the generation the reference expects to find in the header.
- The zero/empty slice and string are all-zero; they are never dereferenced because every element access is bounds-checked first.
- `none` for `?*T`, `?any`, `?fn` is `addr = 0`; for `?[]T`, `?string` it is `len = 0xFFFF_FFFF_FFFF_FFFF`. No live reference has `addr = 0`.

### 14.3 Allocation headers [v0]

```
Header (16 bytes, 8-aligned)  { gen: u32 @0, flags: u32 @4, size: u64 @8 }
```

- `gen` — the current generation: `0` = static (never changes), `1 … 0xFFFF_FFFE` = live/free cycles, `0xFFFF_FFFF` = **retired** (never valid again).
- `flags` — bit 0 `STATIC`, bit 1 `FRAME`, bit 2 `POISON`; bits 16–31 belong to the allocator; others reserved (zero).
- `size` — the number of bytes the header covers after itself.
- A header covers the region `[header + 16, header + 16 + size)`. All references under it point into that region. Because `hoff` is 32-bit, the region must lie within `2³² − 1` bytes of the header: **the maximum allocation size is 2³² − 17 bytes**; a larger request fails with `OutOfMemory`.

### 14.4 Static data [v0]

- All static data that safe code can reference (string literal bytes and materialised strings) lies in one read-only region covered by a single **static header** with `gen = 0`, `flags = STATIC`. References to it carry `gen = 0`.
- The runtime also provides the **poison header** (`gen = 0`, `flags = STATIC|POISON`, `size` = 64 zero bytes) used by poison pointers (§5.21), whose `gen` is `0xFFFF_FFFF` and so never matches.
- Freeing a reference whose header has `STATIC` traps.
- Materialised non-reference constants (numbers, arrays of numbers…) are not addressable and need no header.

### 14.5 Access checks [v0]

**Dereference of `p: *T`** (`p.*`, `p.f`, `p[i]` on `*[N]T` after its bounds check):

```
h = p.addr - p.hoff
if load_u32(h) != p.gen: trap(stale)          // use after free / reset / frame exit / poison
access [p.addr, p.addr + size_of(T))
```

On aarch64 (pointer in `x0` = addr, `x1` = gen | hoff<<32):

```
    lsr  x2, x1, #32        // hoff
    sub  x2, x0, x2         // header
    ldr  w3, [x2]           // header.gen
    cmp  w3, w1             // pointer gen (low 32 bits of x1)
    b.ne .Ltrap_stale
    ldr  …, [x0, #off]
```

No bounds check is needed for `*T`: a `*T` is only ever created covering `size_of(T)` bytes inside its header's region, and a region's size never changes while its generation is unchanged.

**Element access `s[i]` of a slice or string:**

```
if (u64)i >= s.len: trap(bounds)       // signed i < 0 also fails this unsigned compare
h = s.addr - s.hoff
if load_u32(h) != s.gen: trap(stale)
access s.addr + i * size_of(T)
```

The bounds check precedes the generation check (so empty slices never touch memory).

**Deriving references** never accesses memory and performs no generation check:

| Expression | Result |
|---|---|
| `&p.f` (`p: *S`) | `{p.addr + off(f), p.gen, p.hoff + off(f)}` |
| `&s[i]` (bounds-checked) | `{s.addr + i*size(T), s.gen, s.hoff + i*size(T)}` |
| `s[lo..hi]` (bounds-checked) | `{s.addr + lo*size(T), s.gen, s.hoff + lo*size(T), hi − lo}` |
| `&local`, `&local.f`, `local[..]` | a frame reference, §14.6 |

Derived references share the generation and header of their base, so freeing (or resetting) an allocation invalidates every pointer into its interior at once. `hoff` cannot overflow because every derived address stays within the header's region.

**Optimisation:** a generation check may be removed when an earlier check of the same header and generation dominates it with no intervening operation that can change a generation (a call to a function not known to be free of `free`/reset, or a frame exit). `assert` conditions may be assumed after the assert (§16).

### 14.6 References to locals (boxed locals) [v0]

- A local variable is **boxed** if the function takes a reference into it anywhere: `&x`, `&x.f`, `&x[i]`, slicing an array local `x[..]`, or `for &e in x`. Other locals are ordinary (registers/stack) and cannot be referenced.
- Boxed locals live in the thread's **frame region**, not in the machine stack frame. Every function invocation that has boxed locals obtains a **frame header** on entry and bumps its generation on exit (every exit path: return, and the frame's end), so every reference to its boxed locals becomes stale when the invocation ends. Dereferencing such a reference later traps (stale).
- Within one invocation, each boxed local has its own storage for the whole invocation (never shared with another variable, even one in a disjoint scope). A reference taken to a block-scoped boxed local in one loop iteration therefore refers to the same, still-initialised, same-typed storage in the next iteration: this is well-defined (not a safety violation).
- **Frame region implementation** (required properties; this layout is recommended): one contiguous reservation per thread: a header pool followed by a box stack, within 4 GiB in total so that every box is reachable by a 32-bit `hoff` from any header in the pool. A table `slot[d]` maps the boxed-frame depth `d` to a header in the pool. On entry: `d += 1`, the frame's header is `slot[d]`, its current `gen` is the frame's generation, and the frame's boxes are pushed on the box stack. On exit: pop the boxes, `slot[d].gen += 1`; if it reaches `0xFFFF_FFFF` the header is retired and `slot[d]` is replaced by a fresh header from the pool; `d -= 1`. Exhausting the box stack or the header pool traps ("frame region exhausted"). Defaults: 64 MiB box stack, 1 MiB header pool (65 536 headers). Frame headers have `flags = FRAME`; freeing a frame reference traps.

### 14.7 No interior references into variant storage [v0]

It is impossible in safe code to form a reference to the payload of a union or of an optional: `switch` and `if v := …` bind copies, and `&` of a payload is not a place. (Otherwise a `*i64` into a union payload could overwrite a pointer after the union changes variant.) To modify a payload, copy it out, modify the copy, and assign the whole union.

### 14.8 The allocator contract [v0]

Allocators are capabilities (§18.3) implemented with `unsafe` code. Every allocator **must** maintain these invariants; safe code's memory safety depends on them:

- **I1 Header stability.** Once a 16-byte range has been used as a header, it remains a header (obeying I2) for the rest of the process and is never part of any payload.
- **I2 Generation monotonicity.** A header's `gen` changes only by `+1` and never goes back. A header whose `gen` reaches `0xFFFF_FFFF` is retired: it is never handed out again. `raw.bump_gen` implements this.
- **I3 No reuse under the same generation.** A payload byte handed out under header `h` at generation `g` is handed out again (under any header) only after `h.gen ≠ g`.
- **I4 Headers stay mapped.** Header memory remains mapped and readable for the life of the process. Payload pages of freed memory may be released to the OS (e.g. `madvise(DONTNEED)`) provided headers are unaffected.
- **I5 Shape.** A block returned by `alloc(size, align)` satisfies: `header` is 8-aligned and holds a live `gen` (≠ 0, ≠ retired); `addr` is aligned to `align`; `[addr, addr + size)` lies inside the header's region; `addr + size − header ≤ 2³² − 1`; the memory is not referenced by any other live block (except arena chunks, see below).

Consequences and patterns:

- **Heap / pool allocators** place a header immediately before each object (`hoff = 16` for the base pointer), use fixed-size-class slots so header positions never move, and bump `gen` on free.
- **Arenas** obtain chunks (each with one header) from a parent allocator and hand out interior blocks under the chunk's header: objects need no individual headers. `free` of an object is a no-op (the memory is not reused until reset, so stale use is benign); **reset** bumps each chunk header's `gen`, invalidating every pointer into the arena at once, and then reuses the chunks.
- **`mem.free`** (the safe entry point) traps if the reference is stale, or if its header has `STATIC` or `FRAME`; the allocator's `free` traps if the block is not the start of an allocation it made.
- An allocator's `alloc` need not zero memory: the safe `mem` functions always initialise what they hand out.

### 14.9 Unsafe code [v0]

An **unsafe context** is the body of an `unsafe { }` block or of an `unsafe fn` literal. Only in an unsafe context may code:

- call an `unsafe fn` (including everything in `std/raw` and `str.view_bytes`);
- convert between `rawptr` and `uint` with `cast`;
- [later] declare and access untagged unions (`union #untagged { … }`), call foreign functions, and perform pointer arithmetic on raw pointers beyond `std/raw`.

`std/raw` (signatures in §18.5) provides raw loads/stores/copies, header manipulation, and the constructors that turn a `raw.Block` into checked references. Misuse in unsafe code — violating the allocator contract, storing a non-UTF-8 string, constructing a reference outside its header's region, data races — is **undefined behaviour**. Unsafe code must uphold every invariant safe code relies on (§5, §14.1–§14.8) at the boundary of the unsafe context.

### 14.10 `#unchecked` blocks [later]

Inside `#unchecked { … }` the **implicit** checks are omitted: index and slice bounds, generation checks, integer overflow and division checks, shift range, and string boundary checks. Violating one of them there is undefined behaviour. **Explicit** checks remain: `assert`, `audit`, contracts, `unwrap`, `cast`, `from_any`, `panic`. `#unchecked` has no effect at compile time (§13.1). It is intended for profiled hot paths only.

### 14.11 Targets and layout [v0]

- The planned targets are `linux-aarch64` (first native target), `linux-x86_64`, and **`c`** (portable C89 source, §14.13). Every target is 64-bit and little-endian, with **LP64** sizes and natural alignment, which is what the C ABI of all these platforms specifies for the types W has: `i64`/`u64`/`f64`/`rawptr`/function values are 8 bytes, 8-aligned. The layouts of §5 and §14.2–§14.3 are therefore the C layouts of the corresponding C structs, and compile-time `size_of`/`align_of` match what the target C compiler computes.
- The `c` target requires a C implementation with 8-bit bytes, two's complement integers, 8-byte data pointers and 8-byte-aligned 64-bit integers, little-endian byte order, and IEEE 754 `float`/`double`. The generated prelude checks what it can at C compile time (sizes, `limits.h`, `float.h`) and the rest (byte order) at program start; a violated assumption is a C compile error or a startup trap, never silent misbehaviour. [later] A 32-bit `c` ABI variant.
- The compile-time interpreter may use any internal memory model. Only target-visible properties are observable at compile time: sizes, alignments, offsets, integer behaviour. Addresses (`cast(uint, r)` on a `rawptr`) are unspecified at compile time, and `#foreign` functions cannot be called at compile time.

### 14.12 C interop

**Foreign functions [v0].**

```
c   :: import "std/c"
fputs :: #foreign "fputs" unsafe fn(s: rawptr, f: rawptr) -> c.int
```

- `#foreign NAME T` is a constant expression whose value is the external C function `NAME` with W type `T`, which must be an `unsafe fn` type whose parameter and result types are **C-compatible** and which has at most one result. `NAME` is `"symbol"` or `"library:symbol"`; the library part is ignored by the `c` target (the C toolchain resolves the symbol) and selects the shared object for a dynamic import on native targets [later].
- Calls use the platform C ABI. Because the type is `unsafe fn`, calls happen only in unsafe contexts. C variadic functions (`printf`) cannot be declared [later].
- **C-compatible types:** integer and float types, `bool` (one byte holding 0 or 1, as C99 `_Bool` on the targets), `rawptr` (C `void *`), function values of `unsafe fn` types with C-compatible signatures (C function pointers; they must have been obtained from `#foreign` or `#export`), enums (their backing type), arrays of C-compatible types, and structs all of whose fields are C-compatible. Checked references, slices, strings, optionals, unions and `any` are not C-compatible. A C-compatible struct's layout is exactly the C layout of the same fields in the same order, so **no annotation is needed** to request C layout; the builtin `is_c_compatible(T)` tests it.
- `std/c` provides target-dependent aliases: `c.char` (`i8` or `u8`), `c.int` (`i32`), `c.uint` (`u32`), `c.long`/`c.ulong` (`i64`/`u64` on LP64), `c.longlong` (`i64`), `c.size_t` (`u64`), `c.double` (`f64`), `c.float` (`f32`), and helpers `c.cstring(a: *Allocator, s: string) -> ([]u8, Error)` (NUL-terminated copy) and `c.addr(b: []u8) -> rawptr` (unsafe; address of element 0).
- Memory obtained from C has no allocation header, so no checked reference to it can be made; access it with `raw.load`/`raw.store`/`raw.copy` on `rawptr`, or copy it into W-allocated memory.

**Exported functions [later].** `name :: #export "symbol" fn(…) -> …` gives the function an externally visible C-ABI entry point `symbol`; its signature must be C-compatible. Exported functions may be called only on threads initialised by the W runtime (they need a frame region); [later] a `w_thread_attach()` entry point for foreign threads. W functions passed to C as callbacks must be `#export`ed.

### 14.13 The `c` target [v0]

The `c` backend is a general-purpose backend: its output is portable **strict C89** source, used for bootstrapping, portable distribution and C interop. W memory is ordinary C memory.

- **Types.** W integer types map to prelude typedefs `w_i8 … w_u64`, `bool` to `unsigned char`, floats to `float`/`double`, `rawptr` to `void *`, function values to C function pointers. Structs become C structs with the same field order; arrays become C arrays (wrapped in a struct so they can be assigned and returned); tagged unions become `struct { tag; union { … } payload; }`; flag-layout optionals become `struct { T value; unsigned char present; }`. Checked references become `struct { unsigned char *addr; w_u32 gen; w_u32 hoff; }` holding a real C pointer (plus `w_u64 len` for slices and strings, `w_u32 tid` for `any`). For every W struct the emitter writes a C89 compile-time check (`typedef char w_chk_N[sizeof(T) == SIZE ? 1 : -1];`) so that any layout disagreement fails the C build.
- **64-bit integers.** The prelude selects one of two implementations of `w_i64`/`w_u64` and the operations on them, all used through macros (`W_ADD_I64(r, a, b, site)`, `W_CMP_U64`, …):
  - **native**: `long long` when `__STDC_VERSION__ >= 199901L`, `__GNUC__` (declared with `__extension__` so `-std=c89 -pedantic-errors` accepts it), or `_MSC_VER` (`__int64`); or when `-DW_NATIVE_I64` is given. Overflow-checked operations use `__builtin_*_overflow` under `__GNUC__`, otherwise portable pre-checks.
  - **emulated**: a struct of two `w_u32` halves inside a union with `void *` (giving it 8-byte size and alignment on the required 64-bit implementations), with out-of-line helper functions; selected by default on other compilers or by `-DW_EMULATE_I64`.
  Smaller exact-width types are chosen with `limits.h` tests (`w_i32` is `int` or `long`, whichever is 32 bits; `#error` if none).
- **No C undefined behaviour from safe code.** Every implicit W check is emitted as C code *before* the operation it guards: signed `+ - *` are checked before being performed (so C signed overflow never happens), division by zero and `MIN / -1`, shift counts, float→integer range and NaN, bounds and generation checks. Unsigned wrapping uses unsigned C arithmetic. Header addresses (`addr − hoff`) always stay inside one C object because the header and the memory it covers come from the same allocation: heap chunks are obtained from `malloc` and never released (I4), the frame region is one `malloc` per thread, and all static data (string bytes plus the static and poison headers) is a single C array. Untyped memory accesses in the runtime and `std/raw` go through `memcpy`, so the output is correct under strict aliasing.
- **Functions.** Each W function becomes a C function with a mangled name (`w_<module>_<name>`, instantiations suffixed with a hash of the arguments); multiple results are returned as a C struct. Traps call `w_trap(&site_descriptor)`, which does not return.
- **Runtime and System.** The prelude includes a small runtime written in strict C89 (panic path, frame regions, heap on `malloc`, System on `stdio.h`: `fopen`/`fread`/`fwrite`/`fclose`/`remove`, `getenv`, `clock`/`time`; directory listing through a platform hook, POSIX `opendir` by default, selectable with `-DW_NO_POSIX`). The W standard library's lowest layer reaches it through `#foreign` declarations of runtime entry points.
- **Threads:** the `c` target runs parallel-loop chunks and tasks in order on the calling thread (§15). [later] An optional pthreads/Win32 backend.
- **Known limitation:** C stack exhaustion is not detected (C offers no portable way); native targets detect it with a guard page.

## 15. Concurrency [later]

There are two structured concurrency constructs, both fork-join and both executed by a thread pool capability: the **parallel loop** (§15.1) and the **task block** (§15.4). Each body or task is a **parallel region**. Long-lived concurrency (threads that outlive a statement, channels, messages) does not exist yet (`design.md` §15).

### 15.1 Parallel loops

```
parallel(pool) for i in 0..n { … }
parallel(pool) for x, i in xs reduce(+) total reduce(max) biggest { … }
parallel(pool) for i in 0..n worker(w, scratch) { … }
```

- `pool` is a `*thread.Pool` capability (§18.2). The statement completes when every iteration has completed. Iterations may run in any order and concurrently. `ForHead` forms are those of §8.6.
- **Chunking (deterministic):** the iteration space of `n` iterations is split into chunks of `G = max(1, ceil(n / 256))` consecutive iterations (so at most 256 chunks). Chunks are scheduled on the pool with work stealing; iterations within a chunk run in order on one worker. Implementations without threads (the `c` target, compile time) run chunks in order on the current thread.
- `break` and `return` in the body are errors; `continue` ends the iteration. A trap in any iteration terminates the program as usual (§17).

### 15.2 Frozen shared data

Within a parallel region, a **captured** variable is a variable or parameter declared outside the region and referenced inside it (the pool and `scratch` expressions of the statement header are evaluated before the region and are not captures). **All memory reachable from captured variables is frozen for the duration of the statement**: nothing writes it and nothing frees it, except the own-slot writes and reductions below. The checker enforces this with these rules.

*Mutable-reference types* are types from which a `*T`, `[]T` or `any` is reachable through fields, elements, payloads and optionals (`string` and function values are not mutable references). An expression is **shared** if it is: a captured variable; a selection, index, slice or dereference of a shared expression; a `for` binding over a shared sequence; a call to a pure function (§9.8) with at least one shared argument, if the result type is a mutable-reference type; or a region-local variable of mutable-reference type to which a shared value is ever assigned (decided flow-insensitively per region: one pass to a fixed point over the region's locals).

1. **Captured variables are read-only:** they cannot be assigned or addressed (except reduction variables, rule 5).
2. **No writes through shared references:** an assignment or compound assignment whose target place is reached by dereferencing (explicitly, by auto-deref, or by slice indexing) a shared expression is an error, except own-slot writes (rule 3).
3. **Own-slot writes.** A captured slice `out` may be written as `out[k] = e`, `out[k] op= e`, or `out[k].f… = e` (field and array selections only, no further dereference), where `k` is the loop's index binding (`i` in `for i in a..b`, or `i` in `for x, i in out`) used unmodified. Inside the loop `out` may be used only as `out[k]`. The element type `E` of `out` may be **any** type, provided no *other* captured variable's type can reach a `[]E` or `*E` through references (treating `any` as reaching every type) — this type-based check proves that `out`'s elements are reachable in the region only through `out[k]`, so iteration `k` has exclusive access to element `k`. If the check fails, `E` must be **tear-free** (built only from integers, floats, `bool`, `rune`, enums, `Error`, function values, and arrays/structs/optionals of these). Values stored into `out[k]` are no longer constrained after the statement.
4. **Shared values flow only into pure code.** A shared value of mutable-reference type may be read in place, bound to a region local (which becomes shared), compared, passed to `len`, stored into an own slot, and passed as an argument to a **pure** function. It may not be passed to an impure function, stored anywhere else, or used as a `for &x` sequence. Shared values of other types (numbers, enums, strings, function values and aggregates of these) are immutable and may be used freely.
5. **Reductions.** A variable named in a `reduce` clause must be a local declared outside the loop. In the body it may appear only as `total op= e` (for `+ * & | ^`) or `total = min(total, e)` / `total = max(total, e)`. Each chunk accumulates into a private copy initialised to the identity (`0` for `+ | ^`, `1` for `*`, all ones for `&`, the type's maximum for `min`, minimum for `max`); after the loop, `total = total op p0 op p1 … op p_last` in chunk order, deterministic regardless of thread count and scheduling. Integer overflow in a partial or the combination traps. Permitted types: integers and floats (`& | ^` integers only).
6. **Atomics.** A shared reference to an `Atomic(T)` may be passed to the atomic operations of §15.6, which are the only shared writes permitted besides own slots.
7. **The worker context** (§15.3) and values allocated through it are not shared.

**Why this is sound.** Every write in a region goes to region-local storage (its own frame region and locals), to worker-allocated memory (§15.3), to its own slot, or to a reduction partial; pure functions write only their own locals. So no 16- or 24-byte reference, string, `any` or union in shared memory is ever written while another thread reads it: **torn references cannot occur**. Freeing requires calling an allocator, which is a call through a function value and therefore impure; shared allocators can reach only pure code; and the worker allocator is an arena that frees nothing until the caller resets it after the statement. So no generation of a frozen header changes during the region: **generation checks never race with frees**. The main thread is blocked in the statement, and there are no global variables. Safe code therefore cannot cause a data race at all; only `unsafe` code may share mutable memory, at its own risk.

### 15.3 Worker contexts

```
parallel(pool) for i in 0..len(items) worker(w, scratch) {
    out[i] = summarise(w, items[i])       // summarise may allocate with w.alloc
}
```

- `worker(w, scratch)` binds `w: *thread.Worker` in the region; `scratch` must be an expression of type `*thread.Scratch` (it is evaluated once, before the region, and is not captured). `thread.Worker` is `struct { pub index: int; pub alloc: *Allocator }`: `index` is the worker's number (`0 ≤ index < thread.count(pool)`), and `alloc` is that worker's arena in `scratch`.
- `w` is per worker and is not shared: it may be passed to impure functions. Each worker arena is used by one worker at a time, so it needs no locking; when an arena needs a new chunk, the runtime serialises the call to `scratch`'s parent allocator.
- **Lifetime:** memory allocated through `w.alloc` belongs to `scratch` and outlives the statement, so results built there may be stored in own slots (`out[i] = node`) and used afterwards. It is freed only when the caller calls `thread.scratch_reset(scratch)` (bumping the arena generations: every reference into it becomes stale) or `thread.scratch_release(scratch)`. Freeing an individual block of a worker arena is a no-op, as for every arena (§14.8).
- `scratch` is created by the caller: `thread.scratch(parent: *Allocator, pool: *thread.Pool, chunk_size: int) -> (thread.Scratch, Error)`. A `Scratch` must not be used by two parallel statements at the same time (the second traps `scratch busy`).

### 15.4 Task blocks

```
lo, hi := xs[..mid], xs[mid..]
parallel(pool) {
    sort(lo)
    sort(hi)
}
e1, e2 := ok, ok
parallel(pool) worker(w, scratch) {
    e1 = build_index(w, a)
    e2 = build_index(w, b)
}
```

- Each statement of the block is a **task**; tasks run concurrently, and the block completes when all have completed. A task must be a call statement, or an assignment `x = f(…)` / `x, y = f(…)` / `_ = f(…)` whose targets are locals declared before the block; each such local is assigned by exactly one task and not otherwise mentioned in the block. Declarations, control flow and `defer` are not tasks (put them in a function).
- Each task is a parallel region: its arguments are evaluated in the task, and §15.2 applies with "captured" meaning every variable declared outside the block. With a `worker` clause, `w` is that task's worker context.
- **Exclusive arguments.** A task may additionally pass a captured slice or pointer to an impure function if (a) its element/pointee type is not a mutable-reference type, and (b) at run time, before any task starts, the memory ranges of all exclusive arguments of all tasks are pairwise disjoint (otherwise the block traps `overlap`), and (c) no non-exclusive argument of *another* task has a type that can reach a `[]E` or `*E` through references (the same type-based check as rule 3 of §15.2, `any` reaching every type). The callee then has exclusive access to that range: by (a) it cannot reach other memory through it, and by (b) and (c) no other task can reach the range. This is what makes `sort(lo); sort(hi)` safe.
- Execution order of tasks is unspecified; results are deterministic because tasks cannot observe each other. Without threads, tasks run in order.

### 15.5 Threads on Linux

The native runtime creates worker threads with `clone`, manages thread-local storage itself (each worker has its own frame region, §14.6), and uses futexes for joining. No libc.

### 15.6 Atomics

`std/atomic` provides `Atomic($T: type) -> type` for integer types and `bool`, with `load`, `store`, `add`, `sub`, `and`, `or`, `xor`, `swap`, `compare_swap(p, expected, new) -> (T, bool)`, all sequentially consistent. They take `p: *Atomic(T)`.

## 16. Asserts [v0]

```
assert(i < len(xs))
assert(n > 0, "need at least one item, got %", n)
audit(is_sorted(xs))
```

- `assert(cond)` / `assert(cond, "fmt", args…)`: always evaluated, in every build mode. If `cond` is false, traps with the source location, the source text of `cond`, and the formatted message.
- `audit(…)` — same, but evaluated only when audits are enabled (debug and test builds by default, §20). Disabled audits are not evaluated and **never** assumed.
- The condition must be `bool`. Condition and arguments must be pure (§9.5).
- **Format:** the message is a string literal in which each `%` is replaced by the next argument; `%%` is a literal `%`. The number of `%` must equal the number of arguments (compile-time check). Argument types: integers, floats, `bool`, `rune`, `string`, enums (member name), `Error` (canonical name). The message is formatted only on failure.
- After `assert(c)`, the optimiser may assume `c` (a failed assert traps, so code after it only runs when `c` holds). This lets asserts remove later bounds checks.

## 17. Traps

### 17.1 Trap conditions [v0]

| Kind | Condition |
|---|---|
| `assert` | an `assert` or enabled `audit` condition is false |
| `requires` | a precondition is false (blames the caller) |
| `ensures` | a postcondition is false (blames the callee) |
| `panic` | `panic(…)` was called |
| `bounds` | index not in `[0, len)`; slice bounds not `0 ≤ lo ≤ hi ≤ len` |
| `string boundary` | string slice bound not on a code point boundary |
| `stale` | generation mismatch on access: use after free, after arena reset, after frame exit |
| `poison` | access through a poison pointer, or call of a poison function (§5.21) |
| `placeholder` | `return` with `_` executed with an `ok` error (§9.4) |
| `overflow` | `+ - *`, unary `-`, `abs`, compound assignment, or reduction result not representable |
| `division` | integer `/` or `%` by zero; `MIN / -1`; `MIN % -1` |
| `shift` | shift count negative or ≥ bit width |
| `cast` | `cast` value out of range, NaN to integer, not an enum member, not a scalar value |
| `unwrap` | `unwrap(none)` |
| `any type` | `from_any` type id mismatch |
| `bad free` | free of a stale, static, frame, or non-start-of-allocation reference |
| `frame region` | frame region exhausted (§14.6) |
| `stack overflow` | machine stack exhausted (native targets) |
| `exit code` | `main` returned a value outside `0…255` |

### 17.2 Trap behaviour [v0]

- All traps go through one runtime panic path that belongs to the runtime, not to `System`. It first flushes output that the program has written to the runtime's own `stdout`/`stderr` writers but that is still buffered (buffers held in W data structures, such as a user-level buffered writer, are program data and are not flushed). It then writes the report to file descriptor 2 with a raw `write` syscall (`c` target: `fputs` to `stderr`), then terminates the process abnormally (native: `SIGABRT` via `tgkill`, falling back to `exit_group(134)`; `c`: `abort()`). Defers do not run. Nothing is unwound.
- **Report format:**

  ```
  trap: <kind>: <message>
    at <file>:<line>:<col> in <function>
    condition: <source text>            (assert, audit, requires, ensures)
    called from <file>:<line>:<col>     (requires; when available)
  ```

  followed, on native targets, by a frame-pointer backtrace of source locations. For `stale`, the message includes the expected and found generation and whether the header is static, frame, poison or heap. Each trap site is compiled with a static descriptor (kind, location, condition text) so the success path carries no extra cost.
- **Call site for `requires`:** native targets recover it from the return address via the line table; the `c` target may omit it.
- At compile time, a trap is a compile error with the same report plus the compile-time call stack.

## 18. Program entry and the core library

Only signatures are normative here; the full standard library is specified separately.

### 18.1 Entry point [v0]

```
main :: fn(sys: *System) -> int
```

- The root module must declare `main` with exactly this signature (`pub` is not required).
- The runtime constructs the `System` (§18.2), calls `main`, and exits with the returned status, which must be in `0…255` (otherwise trap `exit code`). Nothing runs before `main` (there are no module initialisers, since there are no module variables).
- `sys` is valid for the whole run. All capabilities given to `main` are safe to use from the main thread; [later] inside parallel regions, capabilities are frozen shared data (§15.2) and so can reach only pure code; a region allocates through its worker context (§15.3).

### 18.2 `System` [v0]

Defined in `std/core`; `System` and `Allocator` are also universe aliases.

```
pub System :: struct {
    pub args:    []string       // program arguments; args[0] is the program path
    pub alloc:   *Allocator     // general-purpose heap
    pub stdin:   *Reader
    pub stdout:  *Writer
    pub stderr:  *Writer
    pub fs:      *Fs
    pub clock:   *Clock
    pub process: *Process
    pub random:  *Random        // [later]
    pub threads: *ThreadPool    // [later]
    pub net:     *Net           // [later]
    pub ui:      *UiPlatform    // [later]
}
```

A program passes on only what each function needs. Tests and tools may build their own `System` (all fields are `pub`), e.g. with an in-memory `Fs`.

### 18.3 Capability types (`std/core`) [v0]

Every capability is a struct of a `data: any` plus function values. The library wraps each in plain functions (`io.write_str(w, s)` calls `w.write_str(w.data, s)`).

```
pub Allocator :: struct {
    pub data:  any
    // size >= 0; align is a power of two <= 4096. Fails with OutOfMemory.
    pub alloc: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    // block was returned by this allocator's alloc and is still live.
    pub free:  unsafe fn(data: any, block: raw.Block)
}

pub Reader :: struct {
    pub data: any
    // Returns 0 at end of stream.
    pub read: fn(data: any, buf: []u8) -> (n: int, err: Error)
}

pub Writer :: struct {
    pub data:      any
    // Writes all bytes or fails.
    pub write:     fn(data: any, bytes: []u8) -> Error
    pub write_str: fn(data: any, s: string) -> Error
}

pub File     :: struct { pub handle: u64 }
pub OpenMode :: enum { read; write_create; append }

pub Fs :: struct {
    pub data:     any
    pub open:     fn(data: any, path: string, mode: OpenMode) -> (File, Error)
    pub close:    fn(data: any, f: File) -> Error
    pub read:     fn(data: any, f: File, buf: []u8) -> (n: int, err: Error)
    pub write:    fn(data: any, f: File, bytes: []u8) -> Error
    pub size:     fn(data: any, f: File) -> (n: int, err: Error)
    pub remove:   fn(data: any, path: string) -> Error
    pub list_dir: fn(data: any, a: *Allocator, path: string) -> ([]string, Error)
}

pub Clock :: struct {
    pub data:      any
    pub monotonic: fn(data: any) -> i64    // nanoseconds, arbitrary origin
    pub wall:      fn(data: any) -> i64    // nanoseconds since 1970-01-01T00:00:00Z
}

pub Process :: struct {
    pub data: any
    pub env:  fn(data: any, name: string) -> ?string   // result valid for the whole run
}

pub OutOfMemory      :: error "out of memory"
pub NotFound         :: error "not found"
pub AlreadyExists    :: error "already exists"
pub PermissionDenied :: error "permission denied"
pub IsDirectory      :: error "is a directory"
pub NotDirectory     :: error "not a directory"
pub InvalidArgument  :: error "invalid argument"
pub InvalidUtf8      :: error "invalid UTF-8"
pub IoFailure        :: error "input/output failure"
pub Unsupported      :: error "operation not supported"
```

Writers have separate byte and string entry points so that writing a `string` never requires viewing its bytes as a mutable `[]u8`.

### 18.4 Core library signatures [v0]

```
// std/mem
pub OutOfMemory :: core.OutOfMemory
pub new        :: fn(a: *Allocator, v: $T) -> (*T, Error)
pub make       :: fn($T: type, a: *Allocator, n: int) -> ([]T, Error)
                      requires n >= 0
                      requires is_zeroable(T)
pub make_fill  :: fn(a: *Allocator, n: int, v: $T) -> ([]T, Error)  requires n >= 0
pub grow       :: fn(a: *Allocator, s: []$T, n: int, fill: T) -> ([]T, Error)  requires n >= len(s)
                      // new allocation of length n: copies s, fills the rest, frees s on success
pub free       :: fn(a: *Allocator, p: *$T)
pub free_slice :: fn(a: *Allocator, s: []$T)          // s must start its allocation; empty s is a no-op
pub copy       :: fn(dst: []$T, src: []T)             requires len(dst) >= len(src)
pub Arena           :: struct { … }                   // internal fields
pub arena           :: fn(parent: *Allocator, chunk_size: int) -> Arena  requires chunk_size > 0
pub arena_allocator :: fn(ar: *Arena) -> Allocator
pub arena_reset     :: fn(ar: *Arena)                 // invalidates every pointer into the arena
pub arena_release   :: fn(ar: *Arena)                 // returns all chunks to the parent
pub Tracking           :: struct { … }                // leak-checking wrapper, internal fields
pub tracking           :: fn(parent: *Allocator) -> Tracking
pub tracking_allocator :: fn(t: *Tracking) -> Allocator
pub live_blocks        :: fn(t: *Tracking) -> int     // allocations not yet freed
pub live_bytes         :: fn(t: *Tracking) -> int

// std/pool — generational handles, the recommended way to build linked structures
pub Handle  :: fn($T: type) -> type                   // struct { index: u32; gen: u32 } (8 bytes, internal fields)
pub Pool    :: fn($T: type) -> type                   // internal fields: slots []T, gens []u32, free list
pub init    :: fn($T: type, a: *Allocator) -> Pool(T)
pub release :: fn(p: *Pool($T))
pub add     :: fn(p: *Pool($T), v: T) -> (Handle(T), Error)
pub valid   :: fn(p: *Pool($T), h: Handle(T)) -> bool                  // pure
pub get     :: fn(p: *Pool($T), h: Handle(T)) -> *T  requires valid(p, h)
pub try_get :: fn(p: *Pool($T), h: Handle(T)) -> ?*T
pub remove  :: fn(p: *Pool($T), h: Handle(T))        requires valid(p, h)
pub count   :: fn(p: *Pool($T)) -> int
pub bits    :: fn(h: Handle($T)) -> u64              // for hashing and serialisation

// std/str
pub from_bytes   :: fn(a: *Allocator, b: []u8) -> (string, Error)       // InvalidUtf8
pub view_bytes   :: unsafe fn(b: []u8) -> (string, Error)              // no copy; caller must not mutate b while viewed
pub to_bytes     :: fn(a: *Allocator, s: string) -> ([]u8, Error)
pub clone        :: fn(a: *Allocator, s: string) -> (string, Error)
pub free         :: fn(a: *Allocator, s: string)
pub compare      :: fn(x: string, y: string) -> int                     // <0, 0, >0 (byte-wise)
pub find         :: fn(s: string, sub: string) -> ?int
pub starts_with  :: fn(s: string, prefix: string) -> bool
pub decode       :: fn(s: string, i: int) -> (r: rune, size: int)       requires 0 <= i && i < len(s)
pub Builder      :: struct { … }                                        // internal fields
pub builder      :: fn(a: *Allocator) -> Builder
pub append       :: fn(b: *Builder, s: string) -> Error
pub append_rune  :: fn(b: *Builder, r: rune) -> Error
pub append_int   :: fn(b: *Builder, x: i64) -> Error
pub finish       :: fn(b: *Builder) -> string        // transfers the buffer; b becomes empty; free with str.free
pub builder_free :: fn(b: *Builder)

// std/io
pub Reader :: core.Reader
pub Writer :: core.Writer
pub read      :: fn(r: *Reader, buf: []u8) -> (n: int, err: Error)
pub write     :: fn(w: *Writer, bytes: []u8) -> Error
pub write_str :: fn(w: *Writer, s: string) -> Error

// std/fs
pub Fs :: core.Fs
pub File :: core.File
pub OpenMode :: core.OpenMode
pub NotFound :: core.NotFound
pub open      :: fn(f: *Fs, path: string, mode: OpenMode) -> (File, Error)
pub close     :: fn(f: *Fs, file: File) -> Error
pub read      :: fn(f: *Fs, file: File, buf: []u8) -> (n: int, err: Error)
pub write     :: fn(f: *Fs, file: File, bytes: []u8) -> Error
pub read_all  :: fn(f: *Fs, a: *Allocator, path: string) -> ([]u8, Error)
pub write_all :: fn(f: *Fs, path: string, bytes: []u8) -> Error
pub list_dir  :: fn(f: *Fs, a: *Allocator, path: string) -> ([]string, Error)
pub free_list :: fn(a: *Allocator, names: []string)

// std/fmt — "%" is replaced by the next argument, "%%" is a literal "%"
pub placeholders :: fn(format: string) -> int                       // pure
pub print     :: fn(w: *Writer, format: string, args: ..any) -> Error
                     requires placeholders(format) == len(args)       // checked at compile time for literal formats
pub append    :: fn(b: *str.Builder, format: string, args: ..any) -> Error
                     requires placeholders(format) == len(args)
pub write_any :: fn(w: *Writer, a: any) -> Error                       // one value, as print formats it
pub write_int   :: fn(w: *Writer, x: i64) -> Error
pub write_uint  :: fn(w: *Writer, x: u64) -> Error
pub write_float :: fn(w: *Writer, x: f64) -> Error
pub write_rune  :: fn(w: *Writer, r: rune) -> Error              // used by write_any (§22.9)

// std/time
pub monotonic_ns :: fn(c: *Clock) -> i64
pub wall_ns      :: fn(c: *Clock) -> i64

// std/proc
pub env :: fn(p: *Process, name: string) -> ?string

// std/diag — explicit error context
pub Loc  :: struct { pub file: string; pub line: int; pub col: int }
pub Sink :: struct {
    pub data:   any
    pub report: fn(data: any, err: Error, loc: Loc, msg: string)   // strings valid only during the call
}
pub report    :: fn(d: *Sink, err: Error, loc: Loc, msg: string)
pub Collector :: struct { … }                                        // keeps copies of reports
pub collector :: fn(a: *Allocator) -> Collector
pub collector_sink :: fn(c: *Collector) -> Sink
pub writer_sink    :: fn(w: *Writer) -> Sink                         // prints "file:line:col: msg" lines

// std/c — C interop helpers (§14.12)
pub int :: i32
pub long :: i64
pub size_t :: u64
pub cstring :: fn(a: *Allocator, s: string) -> ([]u8, Error)
pub addr :: unsafe fn(b: []u8) -> rawptr
```

A function that wants to report rich context takes a `d: *diag.Sink` parameter and calls `diag.report` before returning the error (§10.3, §22.3).

### 18.5 `std/raw` [v0]

All functions are `unsafe fn` intrinsics implemented by the compiler.

```
pub Block :: struct { pub addr: rawptr; pub header: rawptr; pub size: int }
pub HEADER_SIZE :: 16
pub GEN_STATIC   : u32 : 0
pub GEN_RETIRED  : u32 : 0xFFFF_FFFF
pub FLAG_STATIC  : u32 : 1
pub FLAG_FRAME   : u32 : 2
pub FLAG_POISON  : u32 : 4

pub offset       :: unsafe fn(p: rawptr, n: int) -> rawptr
pub diff         :: unsafe fn(a: rawptr, b: rawptr) -> int
pub load         :: unsafe fn($T: type, p: rawptr) -> T
pub store        :: unsafe fn(p: rawptr, v: $T)
pub copy         :: unsafe fn(dst: rawptr, src: rawptr, n: int)     // overlapping allowed
pub fill         :: unsafe fn(dst: rawptr, byte: u8, n: int)
pub init_header  :: unsafe fn(h: rawptr, gen: u32, flags: u32, size: int)
pub header_gen   :: unsafe fn(h: rawptr) -> u32
pub header_flags :: unsafe fn(h: rawptr) -> u32
pub header_size  :: unsafe fn(h: rawptr) -> int
pub bump_gen     :: unsafe fn(h: rawptr) -> bool     // gen += 1; false iff the header is now retired
pub make_ptr     :: unsafe fn($T: type, b: Block) -> *T              // size_of(T) <= b.size; gen read from header
pub make_slice   :: unsafe fn($T: type, b: Block, n: int) -> []T     // n*size_of(T) <= b.size
pub make_string  :: unsafe fn(b: Block, n: int) -> string            // bytes valid UTF-8, never written again
pub block_of     :: unsafe fn(p: *$T) -> Block                       // traps (stale) if p is stale
pub slice_block  :: unsafe fn(s: []$T) -> Block                      // traps (stale) if s is stale and non-empty
pub string_block :: unsafe fn(s: string) -> Block
```

[later] `raw.syscall(n: int, a0 … a5: uint) -> int` on native Linux targets; foreign function declarations.

### 18.6 Generational handles (`std/pool`) [v0]

`std/pool` is the idiomatic way to build linked structures (trees, graphs, free lists): nodes refer to each other by `Handle(T)` instead of `*T`.

- `Handle(T)` is 8 bytes `{index: u32, gen: u32}` with internal fields; its zero value is never valid. Handles are plain data: zeroable, tear-free, comparable via `pool.bits`, storable in files, and they stay valid when the pool grows.
- A `Pool(T)` keeps `slots: []T`, `gens: []u32` and a free list. `add` returns a handle to a free or new slot (growing with `mem.grow`, using the added value as fill). `h` is **valid** iff `h.index < len(slots)` and `gens[h.index] == h.gen` and the slot is live. `remove` bumps the slot's generation (retiring the slot when it reaches `0xFFFF_FFFF`), so every outstanding handle to it becomes invalid.
- `get(p, h)` requires `valid(p, h)` (a violation blames the caller) and returns a checked `*T` into `slots`; that pointer becomes stale (trapping) when the pool grows or is released, so hold handles, not pointers.
- Compared with `*T`: handles are half the size, need no allocation header per node, survive reallocation, and make "use after remove" a contract violation at the `get` call site rather than a generation trap at a later dereference.

### 18.7 [later] Other standard modules

`std/thread` (`Pool`), `std/atomic` (§15.6), `std/math`, `std/json`, `std/net`, `std/http`, `std/png`, `std/deflate`, `std/hash`, `std/font`, `std/ui` (`ui.begin(sys.ui, alloc)` … widgets … `ui.end()`, per-frame arena). See `design.md` §10 and §14. (`std/list` and `std/map`, listed in §21, exist in v0; their API is not fixed by this specification yet — stage 0's is in `std/README.md`.)

## 19. Tests [v0]

```
test "push then pop" (sys: *System) {
    …
}
test "divmod" {
    q, r := divmod(7, 2)
    assert(q == 3 && r == 1)
}
```

- `test STRING [ "(" [ name: *System ] ")" ] Block` at module scope. The parameter, if present, must have type `*System`. Test names are unique within a module. Tests are not callable and not exported.
- `w test <dir>` builds the module tree with tests enabled (test build mode, §20) and runs every test of the root module (or, with `--all`, of every project module). A test **passes** if it returns without trapping and, when it took `sys`, without leaking: the test `System`'s `alloc` is a leak-checking allocator, and any allocation made through it and not freed when the test returns fails the test, listing each block's size and the allocation site in user code (the innermost call site outside `std`). It also traps `bad free` on double, interior, static and frame frees. Output is `test "name" ... ok` or `... FAIL` per test, then `N passed, M failed`; the exit status is 1 if any test failed. (Programs can build the same kind of allocator themselves with `mem.tracking`, which counts live blocks and bytes but does not record sites.)
- Native targets run each test in a child process, so a trapping test fails without stopping the run; the prototype compiler runs tests in its IR interpreter, which turns traps into failures. On the `c` target tests run in-process and the run stops at the first trap.
- The test `System` has the real `fs`, `clock` and `process` (tests should use temporary paths), empty `args`, and `stdout`/`stderr` captured per test and printed on failure.
- [later] `requires` clauses drive property-based testing (generated inputs filtered by preconditions; `ensures` as the oracle).

## 20. Build modes [v0]

| Mode | Command | Codegen | `audit` | Other checks |
|---|---|---|---|---|
| debug (default) | `w build <dir>` | fast tier | on | on |
| release | `w build --release <dir>` | optimising tier | off | on |
| test | `w test <dir>` | fast tier | on | on |

- All checks of §17 are on in every mode; only `#unchecked` removes implicit checks, locally.
- `--audit=on|off` overrides the audit default.
- `--target=linux-aarch64|linux-x86_64|c`. The v0 prototype supports `c` (and running in its interpreter). The `c` target writes one `.c` file; the user compiles it with any conforming C compiler (`cc -std=c89 out.c`; add `-O2` for speed).
- [later] A build program `build.w` in the project root, run at compile time with a compiler API, configures packages, targets and generated code (`design.md` §15).

## 21. The v0 subset

v0 is what the C89 prototype compiler (lexer, parser, typechecker, IR, IR interpreter, `c` emitter) must implement so that the self-hosted compiler can be written in W. The parser should accept the **whole** grammar of §3 (it is small); the checker rejects [later] features with "not supported in v0".

**In v0:**

- Lexical structure (§2) complete, including raw strings and automatic semicolons; directives `#run` and `#foreign`.
- Types (§5): all primitive types, `int`/`uint`, arrays (incl. `[_]`), slices, pointers, optionals with niche layout, structs, enums, tagged unions (construction, `switch`, `u.v`), function types and values (no closures), `string`, `Error`, `any`, `distinct`, `rawptr`, `type` (compile time only). Zero values, poison values.
- Declarations, scopes, order independence, no-shadowing, typed constants (§6). Definite initialisation by declaration-site rules (§6.5).
- Expressions (§7): literal typing, selection with auto-deref, implicit selectors, indexing, slicing, calls, composite literals, all operators including wrapping ones, `cast`/`truncate`/`bitcast`, `to_any`/`from_any`/`any_is`/`any_id`/`any_type_name`, evaluation order.
- Statements (§8): declarations, multiple assignment, `if`/`while` (incl. optional binding), all `for` forms, `switch` with exhaustiveness (including type switches on `any`), labels, `break`/`continue`, `defer`, `return`, `unsafe` blocks, terminating-statement analysis, the must-use rule for `Error`.
- Functions and contracts (§9): immutable by-value parameters, multiple and named results, `_` placeholder, `requires`/`ensures`/`old`/`audit`, inferred purity (§9.8), compile-time `requires` on `$` parameters and constant arguments, variadic functions including `..any` (§9.7).
- Errors (§10): declarations, deterministic ids, `error_name`/`error_message`. (No traces.)
- Modules (§11): directory modules, imports, packages `std` and project, `pub`, field visibility.
- Generics (§12): explicit and inferred `$` parameters, pattern inference, type functions and memoization, constraints as `requires`.
- Compile-time execution (§13.1–13.3, 13.5): constants, type positions, `$` arguments, `#run`; fully checked interpreter with step/heap limits; materialisation rules; introspection builtins of §13.7 [v0].
- Memory and safety (§14 except §14.10): reference and header layouts, all access checks, static and poison headers, boxed locals and the frame region, no interior variant references, allocator contract, `unsafe` and `std/raw`, LP64 layout (§14.11), `#foreign` functions and C-compatible types (§14.12), the `c` target (§14.13).
- Asserts (§16) and traps (§17) except native-only items; test blocks (§19) run by the interpreter and on `c`; build modes debug/test (release may equal debug in v0).
- Library: `std/core`, `std/mem` (runtime heap + arena), `std/str`, `std/io`, `std/fs`, `std/fmt`, `std/time`, `std/proc`, `std/diag`, `std/raw`, `std/c`, plus `std/list`, `std/map` and `std/pool` written in plain v0 W.

**[later]:** parallel loops, task blocks, worker contexts, atomics and threads (§15); `#unchecked`; `#insert`; `#system` and the compile-time System; `type_info`, `offset_of`; error-return traces; `switch` on strings; flow-sensitive definite assignment; untagged unions, `#export`, C variadic functions, dynamic imports on native targets, threads in the `c` target; `raw.syscall`; the native aarch64/x86-64 backends with ELF writer, DWARF, guard pages and backtraces; the optimising tier; generic function values; property-based tests; cross-build caching; build programs; `random`/`threads`/`net`/`ui` capabilities and their libraries.

## 22. Examples

### 22.1 Hello, world [v0]

```
io :: import "std/io"

main :: fn(sys: *System) -> int {
    err := io.write_str(sys.stdout, "hello, world\n")
    if err != ok {
        return 1
    }
    return 0
}
```

### 22.2 Reading a file, explicit errors [v0]

```
io  :: import "std/io"
fs  :: import "std/fs"
mem :: import "std/mem"
fmt :: import "std/fmt"

pub Usage :: error "usage: lines <file>"

count_lines :: fn(data: []u8) -> (n: int)
    ensures n >= 0 && n <= len(data)
{
    count := 0
    for b in data {
        if b == '\n' {
            count += 1
        }
    }
    return count
}

run :: fn(sys: *System) -> Error {
    if len(sys.args) != 2 {
        return Usage
    }
    path := sys.args[1]
    data, err := fs.read_all(sys.fs, sys.alloc, path)
    if err != ok {
        return err
    }
    defer mem.free_slice(sys.alloc, data)
    return fmt.print(sys.stdout, "%: % lines\n", path, count_lines(data))
}

main :: fn(sys: *System) -> int {
    err := run(sys)
    if err == fs.NotFound {
        _ = io.write_str(sys.stderr, "no such file\n")
        return 2
    }
    if err != ok {
        _ = fmt.print(sys.stderr, "error: %\n", error_message(err))
        return 1
    }
    return 0
}
```

`fmt.print`'s `requires placeholders(format) == len(args)` is evaluated at compile time here, because the format is a literal and the argument list is listed (§9.5): `fmt.print(w, "% %", x)` is a compile error.

### 22.3 Rich error context through an explicit sink [v0]

```
diag :: import "std/diag"

pub BadLine :: error "malformed key=value line"

// Counts "key=value" lines. The first bad line is reported through d.
pub count_pairs :: fn(path: string, text: string, d: *diag.Sink) -> (pairs: int, err: Error)
    ensures pairs >= 0
{
    count := 0
    line := 1
    seen_eq := false
    empty := true
    for c in text {
        if c == '\n' {
            if !empty && !seen_eq {
                diag.report(d, BadLine, diag.Loc.{ file = path, line = line, col = 1 }, "expected '='")
                return _, BadLine
            }
            if seen_eq { count += 1 }
            line += 1
            seen_eq = false
            empty = true
        } else {
            empty = false
            if c == '=' { seen_eq = true }
        }
    }
    if !empty {
        if !seen_eq {
            diag.report(d, BadLine, diag.Loc.{ file = path, line = line, col = 1 }, "expected '='")
            return _, BadLine
        }
        count += 1
    }
    return count, ok
}
```

### 22.4 A generic container with contracts and a test [v0]

```
mem :: import "std/mem"

pub Stack :: fn($T: type) -> type {
    return struct {
        items: []T      // internal: only this module can break the invariant
        count: int
    }
}

pub valid :: fn(s: *Stack($T)) -> bool {
    return s.count >= 0 && s.count <= len(s.items)
}

pub init :: fn($T: type, a: *Allocator, capacity: int) -> (Stack(T), Error)
    requires capacity > 0
    requires is_zeroable(T)          // checked at compile time, per instantiation
{
    items, err := mem.make(T, a, capacity)
    if err != ok { return _, err }
    return Stack(T).{ items = items, count = 0 }, ok
}

pub release :: fn(s: *Stack($T), a: *Allocator) {
    mem.free_slice(a, s.items)
    s.items = .{}
    s.count = 0
}

pub push :: fn(s: *Stack($T), x: T)
    requires valid(s)
    requires s.count < len(s.items)
    ensures  valid(s)
    ensures  s.count == old(s.count) + 1
{
    s.items[s.count] = x
    s.count += 1
}

pub pop :: fn(s: *Stack($T)) -> (top: T)
    requires valid(s) && s.count > 0
    ensures  s.count == old(s.count) - 1
{
    s.count -= 1
    return s.items[s.count]
}

pub peek :: fn(s: *Stack($T)) -> ?T {
    if s.count == 0 {
        return none
    }
    return s.items[s.count - 1]
}

test "push then pop" (sys: *System) {
    s, err := init(int, sys.alloc, 4)
    assert(err == ok)
    defer release(&s, sys.alloc)

    push(&s, 10)
    push(&s, 20)
    top := pop(&s)
    assert(top == 20, "expected 20, got %", top)
    if v := peek(&s) {
        assert(v == 10)
    } else {
        assert(false, "stack should not be empty")
    }
}
```

`push(&s, 10)` infers `T = int` by matching `*Stack(int)` against `*Stack($T)`; the literal `10` then takes the expected type `int`. `s` is boxed because its address is taken.

### 22.5 Tagged unions and exhaustive switch [v0]

```
mem :: import "std/mem"

pub Pair :: struct { pub left: *Expr; pub right: *Expr }

pub Expr :: union {
    num: i64
    neg: *Expr
    add: Pair
}

pub eval :: fn(e: *Expr) -> i64 {
    switch e {
    case .num(v):
        return v
    case .neg(inner):
        return -eval(inner)                  // traps on overflow
    case .add(p):
        return eval(p.left) + eval(p.right)
    }
}

pub is_zero_literal :: fn(e: *Expr) -> bool {
    if v := e.num {
        return v == 0
    }
    return false
}

pub sum :: fn(a: *Allocator, x: i64, y: i64) -> (*Expr, Error) {
    left, err := mem.new(a, Expr.num(x))
    if err != ok { return _, err }
    right, err := mem.new(a, Expr.num(y))    // err is reused, right is new
    if err != ok {
        mem.free(a, left)
        return _, err                        // _ is a poison *Expr
    }
    return mem.new(a, Expr.add(Pair.{ left = left, right = right }))
}
```

### 22.6 Compile-time execution and generic types [v0]

```
fib :: fn(n: int) -> int
    requires n >= 0
{
    if n < 2 { return n }
    return fib(n - 1) + fib(n - 2)
}

FIB_20 :: fib(20)                  // constant initialisers run at compile time

answer :: fn() -> int {
    return #run fib(25)            // evaluated once by the compiler
}

pub Matrix :: fn($R: int, $C: int) -> type
    requires R > 0 && C > 0        // a compile error at the use site if violated
{
    return struct { pub cells: [R * C]f64 }
}

pub identity3 :: fn() -> Matrix(3, 3) {
    m : Matrix(3, 3)
    for i in 0..3 {
        m.cells[i * 3 + i] = 1.0
    }
    return m
}

KEYWORDS :: [_]string.{ "fn", "struct", "enum", "union" }

pub is_keyword :: fn(s: string) -> bool {
    for k in KEYWORDS {
        if k == s { return true }
    }
    return false
}
```

### 22.7 An allocator in unsafe code [v0]

```
raw :: import "std/raw"
mem :: import "std/mem"

// A bump allocator over one chunk obtained from a parent allocator.
pub Bump :: struct {
    parent: *Allocator
    chunk:  raw.Block
    used:   int
}

pub bump :: fn(parent: *Allocator, size: int) -> (Bump, Error)
    requires size > 0
{
    chunk := raw.Block.{}
    err := ok
    unsafe {
        chunk, err = parent.alloc(parent.data, size, 16)
    }
    if err != ok { return _, err }
    return Bump.{ parent = parent, chunk = chunk, used = 0 }, ok
}

bump_alloc :: unsafe fn(data: any, size: int, align: int) -> (raw.Block, Error)
    requires size >= 0 && align > 0 && align <= 16
{
    b := from_any(Bump, data)
    start := (b.used + align - 1) / align * align
    if start + size > b.chunk.size {
        return _, mem.OutOfMemory
    }
    b.used = start + size
    // Interior block under the chunk's header: objects need no headers of their own.
    return raw.Block.{ addr = raw.offset(b.chunk.addr, start), header = b.chunk.header, size = size }, ok
}

bump_free :: unsafe fn(data: any, block: raw.Block) {
    // Nothing: memory is reclaimed by reset, which invalidates every pointer at once.
}

pub allocator :: fn(b: *Bump) -> Allocator {
    return Allocator.{ data = to_any(b), alloc = bump_alloc, free = bump_free }
}

pub reset :: fn(b: *Bump) {
    live := false
    unsafe {
        live = raw.bump_gen(b.chunk.header)    // every pointer handed out is now stale
    }
    assert(live, "bump chunk ran out of generations")
    b.used = 0
}

pub release :: fn(b: *Bump) {
    unsafe {
        b.parent.free(b.parent.data, b.chunk)
    }
}

test "reset invalidates" (sys: *System) {
    b, err := bump(sys.alloc, 4096)
    assert(err == ok)
    defer release(&b)
    al := allocator(&b)

    p, err := mem.new(&al, 42)
    assert(err == ok)
    assert(p.* == 42)
    reset(&b)
    // p.* would now trap: "stale: use after free".
}
```

### 22.8 Parallel loops and reductions [later]

```
thread :: import "std/thread"

pub dot :: fn(pool: *thread.Pool, a: []f64, b: []f64) -> f64
    requires len(a) == len(b)
{
    total: f64 = 0
    parallel(pool) for i in 0..len(a) reduce(+) total {
        total += a[i] * b[i]         // a, b are read in place
    }
    return total                     // deterministic: chunked, combined in order
}

pub scale :: fn(pool: *thread.Pool, out: []f64, xs: []f64, k: f64)
    requires len(out) == len(xs)
{
    parallel(pool) for i in 0..len(xs) {
        out[i] = xs[i] * k           // own-slot write
    }
}

pub Parsed :: struct { pub tree: ?*Tree; pub err: Error }

// Each iteration allocates its tree in its worker's arena; the trees live in
// scratch until the caller resets it.
pub parse_all :: fn(pool: *thread.Pool, scratch: *thread.Scratch, texts: []string, out: []Parsed)
    requires len(out) == len(texts)
{
    parallel(pool) for i in 0..len(texts) worker(w, scratch) {
        tree, err := parse(w.alloc, texts[i])    // strings are immutable: usable freely
        if err == ok {
            out[i] = Parsed.{ tree = tree, err = ok }
        } else {
            out[i] = Parsed.{ err = err }
        }
    }
}

// Task block: the two halves are exclusive, disjoint []int ranges.
pub sort_parallel :: fn(pool: *thread.Pool, xs: []int) {
    mid := len(xs) / 2
    lo := xs[..mid]
    hi := xs[mid..]
    parallel(pool) {
        sort(lo)
        sort(hi)
    }
    merge_halves(xs, mid)
}
```

`out`'s element type `Parsed` contains a reference, which rule 3 of §15.2 allows because no other capture (`texts: []string`) can reach a `Parsed`.

### 22.9 Variadic functions and `fmt.print` in W [v0]

```
io :: import "std/io"

pub sum :: fn(xs: ..int) -> int {
    total := 0
    for x in xs {
        total += x
    }
    return total
}

// sum(1, 2, 3) == 6;  sum() == 0;  sum(..some_slice)

pub placeholders :: fn(format: string) -> int {
    n := 0
    i := 0
    while i < len(format) {
        if format[i] == '%' {
            if i + 1 < len(format) && format[i + 1] == '%' {
                i += 2
                continue
            }
            n += 1
        }
        i += 1
    }
    return n
}

pub print :: fn(w: *Writer, format: string, args: ..any) -> Error
    requires placeholders(format) == len(args)
{
    next := 0
    start := 0
    i := 0
    while i < len(format) {
        if format[i] != '%' {
            i += 1
            continue
        }
        err := io.write_str(w, format[start..i])     // '%' is ASCII: always a boundary
        if err != ok { return err }
        if i + 1 < len(format) && format[i + 1] == '%' {
            start = i + 1                            // the second '%' is printed literally
            i += 2
            continue
        }
        err = write_any(w, args[next])
        if err != ok { return err }
        next += 1
        i += 1
        start = i
    }
    return io.write_str(w, format[start..])
}

pub write_any :: fn(w: *Writer, a: any) -> Error {
    switch a {
    case i64(v):
        return write_int(w, v)
    case u64(v):
        return write_uint(w, v)
    case f64(v):
        return write_float(w, v)
    case string(v):
        return io.write_str(w, v)
    case rune(r):
        return write_rune(w, r)
    case bool(v):
        if v { return io.write_str(w, "true") }
        return io.write_str(w, "false")
    case Error(e):
        return io.write_str(w, error_name(e))
    else:
        return print(w, "<%>", any_type_name(a))
    }
}
```

`placeholders` is pure (it writes only its own locals), so it may be called from `requires`. `print` passes `args[next]` (already an `any`) to `write_any` unchanged. (`write_int`, `write_uint`, `write_float`, `write_rune` are the module's other functions.)

### 22.10 Calling C [v0]

```
c   :: import "std/c"
mem :: import "std/mem"

c_strlen :: #foreign "strlen" unsafe fn(s: rawptr) -> c.size_t

pub c_length :: fn(a: *Allocator, s: string) -> (int, Error) {
    buf, err := c.cstring(a, s)            // NUL-terminated copy
    if err != ok { return _, err }
    defer mem.free_slice(a, buf)
    n : u64 = 0
    unsafe {
        n = c_strlen(c.addr(buf))
    }
    return cast(int, n), ok
}
```

## Appendix A. Universe scope

**Types:** `bool` `i8` `i16` `i32` `i64` `int` `u8` `u16` `u32` `u64` `uint` `f32` `f64` `rune` `string` `Error` `rawptr` `any` `type` `TypeKind`; aliases `System`, `Allocator` (from `std/core`).

**Constants:** `ok` (keywords `true`, `false`, `none` are literals).

**Builtin functions** (not values; cannot be stored or passed):

| Builtin | Signature / meaning | v0 |
|---|---|---|
| `len(x)` | `int`: arrays, `*[N]T`, slices, strings | v0 |
| `cast(T, x)`, `truncate(T, x)`, `bitcast(T, x)` | §7.9 | v0 |
| `to_any(p)`, `from_any(T, a)`, `any_is(a, T)`, `any_id(a)`, `any_type_name(a)` | §5.16, §12.5 | v0 |
| `is_c_compatible(T)` | `bool`, §14.12 | v0 |
| `unwrap(o)` | `?T -> T`, traps on `none` | v0 |
| `min(a, b)`, `max(a, b)` | same integer, float or `rune` type | v0 |
| `abs(a)` | signed integer (traps on MIN) or float | v0 |
| `add_checked`, `sub_checked`, `mul_checked` | `(a: T, b: T) -> (T, bool)` | v0 |
| `size_of(T)`, `align_of(T)` | `int`, comptime-known | v0 |
| `type_of(e)`, `type_name(T)`, `type_id(T)`, `type_kind(T)`, `is_zeroable(T)` | §13.7 | v0 |
| `error_name(e)`, `error_message(e)` | `string` | v0 |
| `panic(fmt, args…)` | traps; a terminating statement; format as §16 | v0 |
| `old(e)` | only in `ensures` | v0 |
| `type_info(T)`, `offset_of(T, "field")` | §13.7 | later |

## Appendix B. LL(1) notes

The grammar is LL(1) with one token of lookahead and no symbol table, given these points of care, all decided locally:

1. **Cover grammar for simple statements.** `SimpleStmt` parses an `ExprList` first and decides from the next token (`:=`, `=`, `op=`, `::`, `:`, or none) what it was; restrictions on the left side are checked after parsing (§3.2). The same technique is used for `Cond` (`if x := e`), `Elem` (`field = e`) and `Result` (`name: T`).
2. **Labels.** After `IDENT :`, the token `while`/`for`/`parallel` (which cannot start a type) selects a label.
3. **Results.** After `->`, `(` always starts a result list.
4. **Function literal vs. type.** Decided by the type-context flag and, in expression context, by whether contracts or a block follow; the parser skips one automatic `;` before `requires`, `ensures` or `{` after a signature (§3.4). This is the only place where a token after an automatic `;` is examined.
5. **Composite literals** are introduced by the distinct token `.{`, so `if x == y {`, `for x in xs {` and `switch e {` are never ambiguous with literals. A literal after a type prefix applies to the whole prefixed type (§3.3).
6. **Prefix vs. infix.** `*`, `&`, `-` and `[` are prefix (type/address/negation/array-type) at the start of a `Unary` and infix/postfix after an operand; the position decides.
7. **Selection vs. deref vs. literal** after an operand is decided by the token: `.` IDENT, `.*`, `.{`.
8. **`enum` backing type** is present iff `enum` is not followed by `{`.
9. **Switch clauses** end at `case`, `else` or `}`, none of which can start a statement. An `else` directly after the block of an `if` always belongs to that `if` (so in a case clause, `if c { … } else: …` on one line is a syntax error; end the `if` with a newline or `;` first).
10. **Directives** are distinct tokens: `#run`, `#system`, `#foreign` and `#export` start an Operand, `#unchecked` and `#insert` start a statement (`#insert` also a top-level declaration). The operand of `#foreign STRING` is parsed in type context.
11. **Spread arguments** start with `..`, which cannot start an `Expr`; a variadic parameter's `..` follows the `:` and cannot start a `TypeExpr`.
12. **Parallel statements.** After `parallel ( Expr )`, `for` selects a loop and `worker` or `{` a task block; in a loop, the `ForHead` expression ends at `reduce`, `worker` or `{` (keywords, never part of an `Expr`).

FIRST sets of the `Unary` alternatives are disjoint: PrefixOp `{- ! ~ &}`, TypeOp `{* ? [}`, Operand `{IDENT INT FLOAT CHAR STRING true false none ( . .{ $ fn unsafe struct enum union distinct import error #run #system #foreign #export}`. No statement-level construct starts with a token in FIRST(Expr) except `SimpleStmt`, and `unsafe` at statement start is always followed by `{` (`UnsafeStmt`), while `unsafe fn` occurs only inside expressions.
