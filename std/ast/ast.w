// std/ast: code as data, the syntax trees that macros read and build
// (spec §18.10, §24.3).
//
// A `code` value is an immutable syntax tree, a list of trees, or absent.
// `node` decodes one level into the plain union `Node`, whose children
// are again `code`, and `make` builds one; quotes (`#quote`) are the usual
// way to write code. Every function is pure and compile-time-only (spec
// ct.only.fn): call it from macros, `#run` and other compile-time code.
// The compiler implements the functions listed in spec std.src.supplied
// (and the internal `cat` and `parse`) on its code store; their bodies here
// are placeholders. The others are W on top of them.
//
// Errors: `SyntaxError` from `parse_expr` and `parse_list`.
core :: import "std/core"
fmt  :: import "std/fmt"
str  :: import "std/str"
raw  :: import "std/raw"

// A sink of bytes (`core.Writer`), for `show`.
pub Writer :: core.Writer

// The version of the node set (spec code.ast.normative).
pub VERSION :: 5

// The prefix operators `-` `!` `~` `&`.
pub UnOp     :: enum { neg; not; bit_not; addr }
// The binary operators.
pub BinOp    :: enum { or; and; eq; ne; lt; le; gt; ge; add; sub; add_wrap; sub_wrap; bit_or; bit_xor;
                       mul; div; rem; mul_wrap; shl; shr; bit_and }
// The compound assignment operators (`+=` …).
pub AssignOp :: enum { add; sub; mul; div; rem; add_wrap; sub_wrap; mul_wrap; bit_and; bit_or; bit_xor; shl; shr }
// The category of a code value (spec std.ast.categories); a `const_decl`
// is `decl`, and also valid as a statement.
pub Category :: enum { absent; list; expr; stmt; decl; part }

// One level of a code value: the variant is the construct, the payload
// its parts. The comments give the production (spec code.ast.map).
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

// A typed compile-time value: its type and canonical text (spec
// type.name.ct_value). The internal field is the compiler's value, so a
// `value` node is made only by `ast.value` and unquotes.
pub Value     :: struct { pub type: type; pub text: string; id: u32 }
// The parts of a composite literal (type optional).
pub Composite :: struct { pub type: code; pub elems: code }
// A named element of a composite literal.
pub FieldInit :: struct { pub name: code; pub value: code }
// The parts of a prefix operation.
pub Unary     :: struct { pub op: UnOp; pub operand: code }
// The parts of a binary operation.
pub Binary    :: struct { pub op: BinOp; pub left: code; pub right: code }
// The parts of a call.
pub Call      :: struct { pub callee: code; pub args: code }
// The parts of an index expression.
pub Index     :: struct { pub base: code; pub index: code }
// The parts of a slice expression (low and high optional).
pub Slice     :: struct { pub base: code; pub low: code; pub high: code }
// The parts of a selection.
pub Select    :: struct { pub base: code; pub name: code }
// The parts of a function literal or type; results is a list of `result`.
pub Fn        :: struct { pub is_unsafe: bool; pub params: code; pub results: code
                          pub contracts: code; pub body: code }
// The parts of an array type (len absent for `[_]`).
pub ArrayType :: struct { pub len: code; pub elem: code }
// The parts of an enum type (backing optional).
pub EnumType  :: struct { pub backing: code; pub members: code }
// The parts of `#foreign` and `#export`.
pub Foreign   :: struct { pub symbol: string; pub type: code }
// The parts of a macro invocation: the path is a list of identifiers; the block is optional.
pub MacroCall :: struct { pub path: code; pub args: code; pub block: code }
// The parts of an `if` (bind: the name of `if x := e`).
pub If        :: struct { pub bind: code; pub cond: code; pub then: code; pub els: code }
// The parts of a `while`.
pub While     :: struct { pub bind: code; pub cond: code; pub body: code }
// The parts of a `for` (second and end optional).
pub For       :: struct { pub by_ref: bool; pub first: code; pub second: code
                          pub seq: code; pub end: code; pub body: code }
// The parts of a `switch`.
pub Switch    :: struct { pub operand: code; pub cases: code }
// A case clause; its body is a list of statements, tags its `#tag`s.
pub Case      :: struct { pub is_else: bool; pub values: code; pub body: code; pub tags: code }
// A labeled loop.
pub Labeled   :: struct { pub label: code; pub loop: code }
// The parts of a parallel statement (head absent for a task block).
pub Parallel  :: struct { pub pool: code; pub head: code; pub reductions: code
                          pub worker_clause: code; pub body: code }
// The parts of an `assert` or `audit`.
pub Assert    :: struct { pub is_audit: bool; pub cond: code; pub message: code; pub args: code }
// The sides of `:=` and `=` (lists).
pub Assign    :: struct { pub left: code; pub right: code }
// A statement with an else clause: stmt is a `define` or `assign` with
// one value, or an `expr_stmt` of a call; err and detail are idents or
// absent. With ret (`else return [.variant]`), variant is an ident or
// absent, and err, detail and body are absent.
pub OrElse    :: struct { pub stmt: code; pub err: code; pub detail: code; pub body: code
                          pub ret: bool; pub variant: code }
// The parts of a compound assignment.
pub OpAssign  :: struct { pub op: AssignOp; pub place: code; pub value: code }
// The parts of a variable declaration.
pub VarDecl   :: struct { pub name: code; pub type: code; pub init: code }
// The parts of a constant declaration.
pub ConstDecl :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code; pub value: code }
// The parts of a test.
pub TestDecl  :: struct { pub name: string; pub param: code; pub body: code }
// A parameter.
pub Param     :: struct { pub is_ct: bool; pub variadic: bool; pub name: code; pub type: code }
// A result (name optional).
pub Result    :: struct { pub name: code; pub type: code }
// A contract clause.
pub Contract  :: struct { pub is_ensures: bool; pub is_audit: bool; pub expr: code }
// A struct field.
pub Field     :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code }
// An enum member (value optional).
pub Member    :: struct { pub tags: code; pub name: code; pub value: code }
// A union variant (payload optional).
pub Variant   :: struct { pub tags: code; pub name: code; pub payload: code }

// ---- inspection and construction ----------------------------------------------------------------

// Returns one level of c.
//
// Pure.
#tag raw.supplied
pub node :: fn(c: code) -> Node {
    return Node.absent
}

// Returns the code of n.
//
// Pure.
#tag raw.supplied
pub make :: fn(n: Node) -> code
    requires valid(n)
{
    return absent()
}

// Reports whether n is a valid node (spec code.ast.valid): every child
// has the category its position needs, names are names, and the shape
// rules of spec §3 hold.
//
// Pure.
#tag raw.supplied
pub valid :: fn(n: Node) -> bool {
    return false
}

// Returns the category of c.
//
// Pure.
#tag raw.supplied
pub category :: fn(c: code) -> Category {
    return .absent
}

// Reports whether c is not absent.
//
// Pure.
pub present :: fn(c: code) -> bool { return category(c) != .absent }

// Returns the absent code (the zero value of `code`).
//
// Pure.
pub absent :: fn() -> code {
    c: code
    return c
}

// Reports whether a and b are the same tree: structure and names, not
// contexts or positions.
//
// Pure.
#tag raw.supplied
pub equal :: fn(a: code, b: code) -> bool {
    return false
}

// Returns the list of the child nodes of c, in source order; the items
// of a list child stand in its place.
//
// Pure.
#tag raw.supplied
pub children :: fn(c: code) -> code {
    return c
}

// ---- lists ----------------------------------------------------------------------------------------

// Returns the number of items of list l.
//
// Pure.
#tag raw.supplied
pub count :: fn(l: code) -> int
    requires category(l) == .list
{
    return 0
}

// Returns item i of list l.
//
// Pure.
#tag raw.supplied
pub at :: fn(l: code, i: int) -> code
    requires category(l) == .list && 0 <= i && i < count(l)
{
    return l
}

// Returns the list of items. A list given as an item stands for its
// items, and absent items are left out.
//
// Pure.
#tag raw.supplied
pub list :: fn(items: ..code) -> code {
    return absent()
}

// Returns l with x appended (the items of x, if it is a list).
//
// Pure.
#tag raw.supplied
pub push :: fn(l: code, x: code) -> code
    requires category(l) == .list
{
    return l
}

// Returns the items of a followed by those of b (each a list or a single
// node).
//
// Pure.
#tag raw.supplied
pub concat :: fn(a: code, b: code) -> code {
    return a
}

// ---- names ----------------------------------------------------------------------------------------

// Reports whether s is an identifier that is not a keyword.
//
// Pure.
#tag raw.supplied
pub is_name :: fn(s: string) -> bool {
    return false
}

// Returns an identifier with use-site context: it means what it would
// mean written at the invocation (spec macro.hyg.context).
//
// Pure.
#tag raw.supplied
pub ident :: fn(name: string) -> code
    requires is_name(name)
{
    return absent()
}

// Returns an identifier with a new context, spelled base: it refers
// only to bindings made by itself.
//
// Pure.
#tag raw.supplied
pub fresh :: fn(base: string) -> code
    requires is_name(base)
{
    return absent()
}

// Returns the name of identifier c.
//
// Pure.
pub name :: fn(c: code) -> string
    requires node(c).ident != none
{
    if s := node(c).ident { return s }
    return ""
}

// ---- values and literals --------------------------------------------------------------------------

// Returns the code of compile-time value v: a `type_ref` for a type,
// a `string_lit` for a string, otherwise a `value` node; T must be
// materialisable.
//
// Pure.
#tag raw.supplied
pub value :: fn(v: $T) -> code {
    return absent()
}

// Returns an integer literal.
//
// Pure.
pub int_lit :: fn(v: u64) -> code { return make(Node.int_lit(v)) }

// Returns a float literal of digits (a FLOAT spelling without `_`).
//
// Pure.
pub float_lit :: fn(digits: string) -> code
    requires valid(Node.float_lit(digits))
{
    return make(Node.float_lit(digits))
}

// Returns a character literal.
//
// Pure.
pub char_lit :: fn(r: rune) -> code
    requires cast(u32, r) <= 0x10FFFF
{
    return make(Node.char_lit(r))
}

// Returns a string literal.
//
// Pure.
pub string_lit :: fn(s: string) -> code { return make(Node.string_lit(s)) }

// ---- text -----------------------------------------------------------------------------------------

// Returns the program text of c if c is a view of program text (a
// macro argument), from its first to its last byte; none otherwise.
//
// Pure.
#tag raw.supplied
pub source :: fn(c: code) -> ?string {
    return none
}

// Returns the canonical text of c, on one line (spec code.ast.format).
//
// Pure.
#tag raw.supplied
pub format :: fn(c: code) -> string {
    return ""
}

// Returns `source(c)` if present, else `format(c)`.
//
// Pure.
pub text :: fn(c: code) -> string {
    if s := source(c) { return s }
    return format(c)
}

// a ++ b (the join helper)
#tag raw.supplied
cat :: fn(a: string, b: string) -> string {
    return a
}

Joiner :: struct { s: string }

join_write_str :: fn(data: any, s: string) -> Error {
    j := from_any(Joiner, data)
    j.s = cat(j.s, s)
    return ok
}

join_write :: fn(data: any, b: []u8) -> Error {
    s := ""
    unsafe { s = str.view_bytes(b) else return }
    return join_write_str(data, s)
}

// Returns the parts written as `fmt.write_any` writes them, concatenated.
//
// Pure.
pub join :: fn(parts: ..any) -> string {
    j := Joiner.{}
    w := Writer.{ data = to_any(&j), write = join_write, write_str = join_write_str }
    for p in parts { _ = fmt.write_any(&w, p) }
    return j.s
}

// The text given to `parse_expr` or `parse_list` is not valid syntax.
pub SyntaxError :: error "syntax error"
// The detail of `SyntaxError`: the byte offset in the text and a message.
#tag core.shown_by(ParseDetail, show)
pub ParseDetail :: struct { pub offset: int; pub message: string }

// Writes a `SyntaxError`'s detail to w as "byte OFFSET: MESSAGE" (no
// newline).
//
// Errors: the writer's.
pub show :: fn(w: *Writer, err: Error, d: ParseDetail) -> Error {
    return fmt.print(w, "byte %: %", d.offset, d.message)
}

// The code of s parsed as an Expr (list false) or a QuoteList; absent and
// the error's offset and message on failure.
#tag raw.supplied
parse :: fn(s: string, list: bool) -> (code, int, string) {
    return absent(), 0, ""
}

// Returns the code of s parsed as an expression; its identifiers have
// use-site context.
//
// Errors: `SyntaxError` with the byte offset of the error in s.
//
// Pure.
pub parse_expr :: fn(s: string) -> (code, Error(ParseDetail)) {
    c, off, msg := parse(s, false)
    if msg != "" { return c, SyntaxError, ParseDetail.{ offset = off, message = msg } }
    return c, ok
}

// Returns the code of s parsed as a list of statements and
// declarations (the contents of `#quote { … }`).
//
// Errors: `SyntaxError` with the byte offset of the error in s.
//
// Pure.
pub parse_list :: fn(s: string) -> (code, Error(ParseDetail)) {
    c, off, msg := parse(s, true)
    if msg != "" { return c, SyntaxError, ParseDetail.{ offset = off, message = msg } }
    return c, ok
}

// ---- positions and failures -----------------------------------------------------------------------

// Returns c with the position of like: errors and traps in c are
// located where like is (spec macro.loc.rule).
//
// Pure.
#tag raw.supplied
pub with_pos :: fn(c: code, like: code) -> code {
    return c
}

// The detail of a macro's failure: E0921 is reported at `at` (if
// present) with the note (spec macro.fail.report).
pub Failure :: struct { pub at: code; pub note: string }

// ---- declarations, tags and doc comments ----------------------------------------------------------

// Returns the code of the constant declaration whose value created the
// nominal type t (for a type made by a type function, the type
// function's declaration), or absent for other types (spec
// code.ast.decl_of).
//
// Pure.
#tag raw.supplied
pub decl_of :: fn(t: type) -> code {
    return absent()
}

// Returns the doc comment (spec lex.comment.doc) of c, a declaration,
// field, member or variant of program text, or none.
//
// Pure.
#tag raw.supplied
pub doc :: fn(c: code) -> ?string {
    return none
}

// Returns the value of the first tag of type t's declaration whose value
// has type Tag (spec code.ast.tags), or none.
//
// Pure.
#tag raw.supplied
pub type_tag :: fn(t: type, $Tag: type) -> ?Tag {
    return none
}

// Returns the value of the first tag of field i of struct type t whose
// value has type Tag, or none; i must be a field index, as for
// `field_info`.
//
// Pure.
#tag raw.supplied
pub field_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag {
    return none
}

// The same for member i of enum type t.
//
// Pure.
#tag raw.supplied
pub member_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag {
    return none
}

// The same for variant i of union type t.
//
// Pure.
#tag raw.supplied
pub variant_tag :: fn(t: type, i: int, $Tag: type) -> ?Tag {
    return none
}
