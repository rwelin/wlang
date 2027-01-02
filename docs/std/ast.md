# std/ast

Code as data, the syntax trees that macros read and build
(spec §18.10, §24.3).

A `code` value is an immutable syntax tree, a list of trees, or absent.
`node` decodes one level into the plain union `Node`, whose children
are again `code`, and `make` builds one; quotes (`#quote`) are the usual
way to write code. Every function is pure and compile-time-only (spec
ct.only.fn): call it from macros, `#run` and other compile-time code.
The compiler implements the functions listed in spec std.src.supplied
(and the internal `cat` and `parse`) on its code store; their bodies here
are placeholders. The others are W on top of them.

Errors: `SyntaxError` from `parse_expr` and `parse_list`.

```w
// A macro: it gets the syntax of its argument and returns new code.
square :: fn(e: code) -> code { return #quote($(e) * $(e)) }

x := 3
assert(@square(x + 1) == 16)
```

Declarations: [`Writer`](#writer) · [`VERSION`](#version) · [`UnOp`](#unop) · [`BinOp`](#binop) · [`AssignOp`](#assignop) · [`Category`](#category) · [`Node`](#node) · [`Value`](#value) · [`Composite`](#composite) · [`FieldInit`](#fieldinit) · [`Unary`](#unary) · [`Binary`](#binary) · [`Call`](#call) · [`Index`](#index) · [`Slice`](#slice) · [`Select`](#select) · [`Fn`](#fn) · [`ArrayType`](#arraytype) · [`EnumType`](#enumtype) · [`Foreign`](#foreign) · [`MacroCall`](#macrocall) · [`If`](#if) · [`While`](#while) · [`For`](#for) · [`Switch`](#switch) · [`Case`](#case) · [`Labeled`](#labeled) · [`Parallel`](#parallel) · [`Assert`](#assert) · [`Assign`](#assign) · [`OrElse`](#orelse) · [`OpAssign`](#opassign) · [`VarDecl`](#vardecl) · [`ConstDecl`](#constdecl) · [`TestDecl`](#testdecl) · [`Param`](#param) · [`Result`](#result) · [`Contract`](#contract) · [`Field`](#field) · [`Member`](#member) · [`Variant`](#variant) · [`node`](#node-1) · [`make`](#make) · [`valid`](#valid) · [`category`](#category-1) · [`present`](#present) · [`absent`](#absent) · [`equal`](#equal) · [`children`](#children) · [`count`](#count) · [`at`](#at) · [`list`](#list) · [`push`](#push) · [`concat`](#concat) · [`is_name`](#is_name) · [`ident`](#ident) · [`fresh`](#fresh) · [`name`](#name) · [`value`](#value-1) · [`int_lit`](#int_lit) · [`float_lit`](#float_lit) · [`char_lit`](#char_lit) · [`string_lit`](#string_lit) · [`source`](#source) · [`format`](#format) · [`text`](#text) · [`join`](#join) · [`SyntaxError`](#syntaxerror) · [`ParseDetail`](#parsedetail) · [`show`](#show) · [`parse_expr`](#parse_expr) · [`parse_list`](#parse_list) · [`with_pos`](#with_pos) · [`Failure`](#failure) · [`decl_of`](#decl_of) · [`doc`](#doc) · [`type_tag`](#type_tag) · [`field_tag`](#field_tag) · [`member_tag`](#member_tag) · [`variant_tag`](#variant_tag)

## `Writer`

```w
pub Writer :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `VERSION`

```w
pub VERSION :: 5
```

The version of the node set (spec code.ast.normative).

## `UnOp`

```w
pub UnOp     :: enum { neg; not; bit_not; addr }
```

The prefix operators `-` `!` `~` `&`.

## `BinOp`

```w
pub BinOp    :: enum { or; and; eq; ne; lt; le; gt; ge; add; sub; add_wrap; sub_wrap; bit_or; bit_xor;
                       mul; div; rem; mul_wrap; shl; shr; bit_and }
```

The binary operators.

## `AssignOp`

```w
pub AssignOp :: enum { add; sub; mul; div; rem; add_wrap; sub_wrap; mul_wrap; bit_and; bit_or; bit_xor; shl; shr }
```

The compound assignment operators (`+=` …).

## `Category`

```w
pub Category :: enum { absent; list; expr; stmt; decl; part }
```

The category of a code value (spec std.ast.categories); a `const_decl`
is `decl`, and also valid as a statement.

## `Node`

```w
pub Node :: union {
    absent                              // no code
    list:          int                  // a list: its number of items (count, at)
    ident:         string               // IDENT (its context is not observable)
    int_lit:       u64                  // INT
    float_lit:     string               // FLOAT, digits without '_'
    char_lit:      rune                 // CHAR
    string_lit:    string               // STRING or raw string, decoded
    true_lit; false_lit; none_lit       // true, false, none
    value:         Value                // a typed compile-time value (ast.value, $( ))
    type_ref:      type                 // a type, denoted directly
    paren:         code                 // ( e )
    implicit_sel:  code                 // . Name
    composite:     Composite            // [T] .{ elems }
    field_init:    FieldInit            // Name = e (composite elements)
    dollar:        code                 // $ IDENT in a parameter type
    unary:         Unary                // PrefixOp operand
    binary:        Binary               // left op right
    call:          Call                 // callee ( args )
    spread:        code                 // .. e (the last argument)
    index:         Index                // base [ i ]
    slice:         Slice                // base [ lo .. hi ]
    select:        Select               // base . Name
    deref:         code                 // base .*
    fn_expr:       Fn                   // fn … (body absent: a function type)
    ptr_type:      code                 // * T
    opt_type:      code                 // ? T
    slice_type:    code                 // [] T
    array_type:    ArrayType            // [N] T, [_] T
    struct_type:   code                 // struct { fields }
    enum_type:     EnumType             // enum [T] { members }
    union_type:    code                 // union { variants }
    distinct_type: code                 // distinct T
    import_expr:   string               // import "path"
    error_expr:    string               // error "message"
    run:           code                 // #run e
    system                              // #system
    foreign:       Foreign              // #foreign "sym" T
    export_expr:   Foreign              // #export "sym" fn
    insert:        code                 // #insert e
    macro_call:    MacroCall            // @a.b(args) [block]
    block:         code                 // { stmts }
    if_stmt:       If                   // if
    while_stmt:    While                // while
    for_stmt:      For                  // for
    switch_stmt:   Switch               // switch
    return_stmt:   code                 // return values (a list)
    break_stmt:    code                 // break [label]
    continue_stmt: code                 // continue [label]
    labeled:       Labeled              // Name : loop
    defer_stmt:    code                 // defer s
    unsafe_block:  code                 // unsafe block
    unchecked:     code                 // #unchecked block
    parallel_stmt: Parallel             // parallel (decodes as absent until parallel statements exist)
    assert_stmt:   Assert               // assert / audit
    expr_stmt:     code                 // a call statement
    define:        Assign               // left := right (lists)
    assign:        Assign               // left = right
    op_assign:     OpAssign             // place op= value
    var_decl:      VarDecl              // Name : T [= e]
    or_else:       OrElse               // s else [err [, detail]] body, or s else return [.variant]
    const_decl:    ConstDecl            // [pub] Name [: T] :: e
    test_decl:     TestDecl             // test "name" [(param)] body
    case_clause:   Case                 // case values: body / else:
    param:         Param                // a parameter
    result:        Result               // a result
    contract:      Contract             // requires / ensures [audit] e
    field:         Field                // a struct field
    member:        Member               // an enum member
    variant:       Variant              // a union variant
}
```

One level of a code value: the variant is the construct, the payload
its parts. The comments give the production (spec code.ast.map).

## `Value`

```w
pub Value     :: struct { pub type: type; pub text: string; … }
```

A typed compile-time value: its type and canonical text (spec
type.name.ct_value). The internal field is the compiler's value, so a
`value` node is made only by `ast.value` and unquotes.

## `Composite`

```w
pub Composite :: struct { pub type: code; pub elems: code }
```

The parts of a composite literal (type optional).

## `FieldInit`

```w
pub FieldInit :: struct { pub name: code; pub value: code }
```

A named element of a composite literal.

## `Unary`

```w
pub Unary     :: struct { pub op: UnOp; pub operand: code }
```

The parts of a prefix operation.

## `Binary`

```w
pub Binary    :: struct { pub op: BinOp; pub left: code; pub right: code }
```

The parts of a binary operation.

## `Call`

```w
pub Call      :: struct { pub callee: code; pub args: code }
```

The parts of a call.

## `Index`

```w
pub Index     :: struct { pub base: code; pub index: code }
```

The parts of an index expression.

## `Slice`

```w
pub Slice     :: struct { pub base: code; pub low: code; pub high: code }
```

The parts of a slice expression (low and high optional).

## `Select`

```w
pub Select    :: struct { pub base: code; pub name: code }
```

The parts of a selection.

## `Fn`

```w
pub Fn        :: struct { pub is_unsafe: bool; pub params: code; pub results: code
                          pub contracts: code; pub body: code }
```

The parts of a function literal or type; results is a list of `result`.

## `ArrayType`

```w
pub ArrayType :: struct { pub len: code; pub elem: code }
```

The parts of an array type (len absent for `[_]`).

## `EnumType`

```w
pub EnumType  :: struct { pub backing: code; pub members: code }
```

The parts of an enum type (backing optional).

## `Foreign`

```w
pub Foreign   :: struct { pub symbol: string; pub type: code }
```

The parts of `#foreign` and `#export`.

## `MacroCall`

```w
pub MacroCall :: struct { pub path: code; pub args: code; pub block: code }
```

The parts of a macro invocation: the path is a list of identifiers; the block is optional.

## `If`

```w
pub If        :: struct { pub bind: code; pub cond: code; pub then: code; pub els: code }
```

The parts of an `if` (bind: the name of `if x := e`).

## `While`

```w
pub While     :: struct { pub bind: code; pub cond: code; pub body: code }
```

The parts of a `while`.

## `For`

```w
pub For       :: struct { pub by_ref: bool; pub first: code; pub second: code
                          pub seq: code; pub end: code; pub body: code }
```

The parts of a `for` (second and end optional).

## `Switch`

```w
pub Switch    :: struct { pub operand: code; pub cases: code }
```

The parts of a `switch`.

## `Case`

```w
pub Case      :: struct { pub is_else: bool; pub values: code; pub body: code; pub tags: code }
```

A case clause; its body is a list of statements, tags its `#tag`s.

## `Labeled`

```w
pub Labeled   :: struct { pub label: code; pub loop: code }
```

A labeled loop.

## `Parallel`

```w
pub Parallel  :: struct { pub pool: code; pub head: code; pub reductions: code
                          pub worker_clause: code; pub body: code }
```

The parts of a parallel statement (head absent for a task block).

## `Assert`

```w
pub Assert    :: struct { pub is_audit: bool; pub cond: code; pub message: code; pub args: code }
```

The parts of an `assert` or `audit`.

## `Assign`

```w
pub Assign    :: struct { pub left: code; pub right: code }
```

The sides of `:=` and `=` (lists).

## `OrElse`

```w
pub OrElse    :: struct { pub stmt: code; pub err: code; pub detail: code; pub body: code
                          pub ret: bool; pub variant: code }
```

A statement with an else clause: stmt is a `define` or `assign` with
one value, or an `expr_stmt` of a call; err and detail are idents or
absent. With ret (`else return [.variant]`), variant is an ident or
absent, and err, detail and body are absent.

## `OpAssign`

```w
pub OpAssign  :: struct { pub op: AssignOp; pub place: code; pub value: code }
```

The parts of a compound assignment.

## `VarDecl`

```w
pub VarDecl   :: struct { pub name: code; pub type: code; pub init: code }
```

The parts of a variable declaration.

## `ConstDecl`

```w
pub ConstDecl :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code; pub value: code }
```

The parts of a constant declaration.

## `TestDecl`

```w
pub TestDecl  :: struct { pub name: string; pub param: code; pub body: code }
```

The parts of a test.

## `Param`

```w
pub Param     :: struct { pub is_ct: bool; pub variadic: bool; pub name: code; pub type: code }
```

A parameter.

## `Result`

```w
pub Result    :: struct { pub name: code; pub type: code }
```

A result (name optional).

## `Contract`

```w
pub Contract  :: struct { pub is_ensures: bool; pub is_audit: bool; pub expr: code }
```

A contract clause.

## `Field`

```w
pub Field     :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code }
```

A struct field.

## `Member`

```w
pub Member    :: struct { pub tags: code; pub name: code; pub value: code }
```

An enum member (value optional).

## `Variant`

```w
pub Variant   :: struct { pub tags: code; pub name: code; pub payload: code }
```

A union variant (payload optional).

## `node`

```w
pub node :: fn(c: code) -> Node
```

Returns one level of c.

Pure.

Example:

```w
// The number of arguments of the call c (at compile time).
nargs :: fn(c: code) -> int {
    if call := ast.node(c).call { return ast.count(call.args) }
    return -1
}

assert(#run nargs(#quote(g(1, 2, 3))) == 3)
```

## `make`

```w
pub make :: fn(n: Node) -> code
    requires valid(n)
```

Returns the code of n.

Pure.

## `valid`

```w
pub valid :: fn(n: Node) -> bool
```

Reports whether n is a valid node (spec code.ast.valid): every child
has the category its position needs, names are names, and the shape
rules of spec §3 hold.

Pure.

## `category`

```w
pub category :: fn(c: code) -> Category
```

Returns the category of c.

Pure.

## `present`

```w
pub present :: fn(c: code) -> bool
```

Reports whether c is not absent.

Pure.

## `absent`

```w
pub absent :: fn() -> code
```

Returns the absent code (the zero value of `code`).

Pure.

## `equal`

```w
pub equal :: fn(a: code, b: code) -> bool
```

Reports whether a and b are the same tree: structure and names, not
contexts or positions.

Pure.

## `children`

```w
pub children :: fn(c: code) -> code
```

Returns the list of the child nodes of c, in source order; the items
of a list child stand in its place.

Pure.

## `count`

```w
pub count :: fn(l: code) -> int
    requires category(l) == .list
```

Returns the number of items of list l.

Pure.

## `at`

```w
pub at :: fn(l: code, i: int) -> code
    requires category(l) == .list && 0 <= i && i < count(l)
```

Returns item i of list l.

Pure.

## `list`

```w
pub list :: fn(items: ..code) -> code
```

Returns the list of items. A list given as an item stands for its
items, and absent items are left out.

Pure.

## `push`

```w
pub push :: fn(l: code, x: code) -> code
    requires category(l) == .list
```

Returns l with x appended (the items of x, if it is a list).

Pure.

## `concat`

```w
pub concat :: fn(a: code, b: code) -> code
```

Returns the items of a followed by those of b (each a list or a single
node).

Pure.

## `is_name`

```w
pub is_name :: fn(s: string) -> bool
```

Reports whether s is an identifier that is not a keyword.

Pure.

## `ident`

```w
pub ident :: fn(name: string) -> code
    requires is_name(name)
```

Returns an identifier with use-site context: it means what it would
mean written at the invocation (spec macro.hyg.context).

Pure.

Example:

```w
// A statement that declares a name the caller can use (use-site context).
define :: fn(name: string, v: code) -> code { return #quote { $(ast.ident(name)) := $(v) } }

@define("answer", 42)
assert(answer == 42)
```

## `fresh`

```w
pub fresh :: fn(base: string) -> code
    requires is_name(base)
```

Returns an identifier with a new context, spelled base: it refers
only to bindings made by itself.

Pure.

## `name`

```w
pub name :: fn(c: code) -> string
    requires node(c).ident != none
```

Returns the name of identifier c.

Pure.

## `value`

```w
pub value :: fn(v: $T) -> code
```

Returns the code of compile-time value v: a `type_ref` for a type,
a `string_lit` for a string, otherwise a `value` node; T must be
materialisable.

Pure.

## `int_lit`

```w
pub int_lit :: fn(v: u64) -> code
```

Returns an integer literal.

Pure.

## `float_lit`

```w
pub float_lit :: fn(digits: string) -> code
    requires valid(Node.float_lit(digits))
```

Returns a float literal of digits (a FLOAT spelling without `_`).

Pure.

## `char_lit`

```w
pub char_lit :: fn(r: rune) -> code
    requires cast(u32, r) <= 0x10FFFF
```

Returns a character literal.

Pure.

## `string_lit`

```w
pub string_lit :: fn(s: string) -> code
```

Returns a string literal.

Pure.

## `source`

```w
pub source :: fn(c: code) -> ?string
```

Returns the program text of c if c is a view of program text (a
macro argument), from its first to its last byte; none otherwise.

Pure.

## `format`

```w
pub format :: fn(c: code) -> string
```

Returns the canonical text of c, on one line (spec code.ast.format).

Pure.

Example:

```w
TEXT :: #run ast.format(#quote(f(a,b)  +  -c))

assert(TEXT == "f(a, b) + -c")
```

## `text`

```w
pub text :: fn(c: code) -> string
```

Returns `source(c)` if present, else `format(c)`.

Pure.

## `join`

```w
pub join :: fn(parts: ..any) -> string
```

Returns the parts written as `fmt.write_any` writes them, concatenated.

Pure.

## `SyntaxError`

```w
pub SyntaxError :: error "syntax error"
```

The text given to `parse_expr` or `parse_list` is not valid syntax.

## `ParseDetail`

```w
pub ParseDetail :: struct { pub offset: int; pub message: string }
```

The detail of `SyntaxError`: the byte offset in the text and a message.

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: ParseDetail) -> Error
```

Writes a `SyntaxError`'s detail to w as "byte OFFSET: MESSAGE" (no
newline).

Errors: the writer's.

## `parse_expr`

```w
pub parse_expr :: fn(s: string) -> (code, Error(ParseDetail))
```

Returns the code of s parsed as an expression; its identifiers have
use-site context.

Errors: `SyntaxError` with the byte offset of the error in s.

Pure.

## `parse_list`

```w
pub parse_list :: fn(s: string) -> (code, Error(ParseDetail))
```

Returns the code of s parsed as a list of statements and
declarations (the contents of `#quote { … }`).

Errors: `SyntaxError` with the byte offset of the error in s.

Pure.

## `with_pos`

```w
pub with_pos :: fn(c: code, like: code) -> code
```

Returns c with the position of like: errors and traps in c are
located where like is (spec macro.loc.rule).

Pure.

## `Failure`

```w
pub Failure :: struct { pub at: code; pub note: string }
```

The detail of a macro's failure: E0921 is reported at `at` (if
present) with the note (spec macro.fail.report).

## `decl_of`

```w
pub decl_of :: fn(t: type) -> code
```

Returns the code of the constant declaration whose value created the
nominal type t (for a type made by a type function, the type
function's declaration), or absent for other types (spec
code.ast.decl_of).

Pure.

## `doc`

```w
pub doc :: fn(c: code) -> ?string
```

Returns the doc comment (spec lex.comment.doc) of c, a declaration,
field, member or variant of program text, or none.

Pure.

## `type_tag`

```w
pub type_tag :: fn(t: type, $Tag: type) -> ?Tag
```

Returns the value of the first tag of type t's declaration whose value
has type Tag (spec code.ast.tags), or none.

Pure.

## `field_tag`

```w
pub field_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag
```

Returns the value of the first tag of field i of struct type t whose
value has type Tag, or none; i must be a field index, as for
`field_info`.

Pure.

## `member_tag`

```w
pub member_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag
```

The same for member i of enum type t.

Pure.

## `variant_tag`

```w
pub variant_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag
```

The same for variant i of union type t.

Pure.

