// std/ast — code as data (spec §18.10, §24.3).
// Every function is pure and compile-time-only.  The functions whose body
// only returns a placeholder are implemented by the compiler (intrinsics
// on its code store); the others are W on top of them.
fmt :: import "std/fmt"
str :: import "std/str"

pub VERSION :: 1

pub UnOp     :: enum { neg; not; bit_not; addr }
pub BinOp    :: enum { or; and; eq; ne; lt; le; gt; ge; add; sub; add_wrap; sub_wrap; bit_or; bit_xor;
                       mul; div; rem; mul_wrap; shl; shr; bit_and }
pub AssignOp :: enum { add; sub; mul; div; rem; add_wrap; sub_wrap; mul_wrap; bit_and; bit_or; bit_xor; shl; shr }
pub Category :: enum { absent; list; expr; stmt; decl; part }

pub Node :: union {
    absent
    list:          int
    ident:         string
    int_lit:       u64
    float_lit:     string
    char_lit:      rune
    string_lit:    string
    true_lit; false_lit; none_lit
    value:         Value
    type_ref:      type
    paren:         code
    implicit_sel:  code
    composite:     Composite
    field_init:    FieldInit
    dollar:        code
    unary:         Unary
    binary:        Binary
    call:          Call
    spread:        code
    index:         Index
    slice:         Slice
    select:        Select
    deref:         code
    fn_expr:       Fn
    ptr_type:      code
    opt_type:      code
    slice_type:    code
    array_type:    ArrayType
    struct_type:   code
    enum_type:     EnumType
    union_type:    code
    distinct_type: code
    import_expr:   string
    error_expr:    string
    run:           code
    system
    foreign:       Foreign
    export_expr:   Foreign
    insert:        code
    macro_call:    MacroCall
    block:         code
    if_stmt:       If
    while_stmt:    While
    for_stmt:      For
    switch_stmt:   Switch
    return_stmt:   code
    break_stmt:    code
    continue_stmt: code
    labeled:       Labeled
    defer_stmt:    code
    unsafe_block:  code
    unchecked:     code
    parallel_stmt: Parallel
    assert_stmt:   Assert
    zone_stmt:     Zone
    count_stmt:    Count
    expr_stmt:     code
    define:        Assign
    assign:        Assign
    op_assign:     OpAssign
    var_decl:      VarDecl
    const_decl:    ConstDecl
    test_decl:     TestDecl
    case_clause:   Case
    param:         Param
    result:        Result
    contract:      Contract
    field:         Field
    member:        Member
    variant:       Variant
}

// id: the compiler's value (internal: a Value is made by ast.value or $( )).
pub Value     :: struct { pub type: type; pub text: string; id: u32 }
pub Composite :: struct { pub type: code; pub elems: code }
pub FieldInit :: struct { pub name: code; pub value: code }
pub Unary     :: struct { pub op: UnOp; pub operand: code }
pub Binary    :: struct { pub op: BinOp; pub left: code; pub right: code }
pub Call      :: struct { pub callee: code; pub args: code }
pub Index     :: struct { pub base: code; pub index: code }
pub Slice     :: struct { pub base: code; pub low: code; pub high: code }
pub Select    :: struct { pub base: code; pub name: code }
pub Fn        :: struct { pub is_unsafe: bool; pub params: code; pub results: code
                          pub contracts: code; pub body: code }
pub ArrayType :: struct { pub len: code; pub elem: code }
pub EnumType  :: struct { pub backing: code; pub members: code }
pub Foreign   :: struct { pub symbol: string; pub type: code }
pub MacroCall :: struct { pub path: code; pub args: code; pub block: code }
pub If        :: struct { pub bind: code; pub cond: code; pub then: code; pub els: code }
pub While     :: struct { pub bind: code; pub cond: code; pub body: code }
pub For       :: struct { pub by_ref: bool; pub first: code; pub second: code
                          pub seq: code; pub end: code; pub body: code }
pub Switch    :: struct { pub operand: code; pub cases: code }
pub Case      :: struct { pub is_else: bool; pub values: code; pub body: code }
pub Labeled   :: struct { pub label: code; pub loop: code }
pub Parallel  :: struct { pub pool: code; pub head: code; pub reductions: code
                          pub worker_clause: code; pub body: code }
pub Assert    :: struct { pub is_audit: bool; pub cond: code; pub message: code; pub args: code }
pub Zone      :: struct { pub name: code; pub body: code }
pub Count     :: struct { pub name: code; pub amount: code }
pub Assign    :: struct { pub left: code; pub right: code }
pub OpAssign  :: struct { pub op: AssignOp; pub place: code; pub value: code }
pub VarDecl   :: struct { pub name: code; pub type: code; pub init: code }
pub ConstDecl :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code; pub value: code }
pub TestDecl  :: struct { pub name: string; pub param: code; pub body: code }
pub Param     :: struct { pub is_ct: bool; pub variadic: bool; pub name: code; pub type: code }
pub Result    :: struct { pub name: code; pub type: code }
pub Contract  :: struct { pub is_ensures: bool; pub is_audit: bool; pub expr: code }
pub Field     :: struct { pub is_pub: bool; pub tags: code; pub name: code; pub type: code }
pub Member    :: struct { pub tags: code; pub name: code; pub value: code }
pub Variant   :: struct { pub tags: code; pub name: code; pub payload: code }

// ---- inspection and construction ----------------------------------------------------------------

pub node :: fn(c: code) -> Node {
    return Node.absent
}

pub make :: fn(n: Node) -> code
    requires valid(n)
{
    return absent()
}

pub valid :: fn(n: Node) -> bool {
    return false
}

pub category :: fn(c: code) -> Category {
    return .absent
}

pub present :: fn(c: code) -> bool { return category(c) != .absent }

pub absent :: fn() -> code {
    c: code
    return c
}

pub equal :: fn(a: code, b: code) -> bool {
    return false
}

pub children :: fn(c: code) -> code {
    return c
}

// ---- lists ----------------------------------------------------------------------------------------

pub count :: fn(l: code) -> int
    requires category(l) == .list
{
    return 0
}

pub at :: fn(l: code, i: int) -> code
    requires category(l) == .list && 0 <= i && i < count(l)
{
    return l
}

pub list :: fn(items: ..code) -> code {
    return absent()
}

pub push :: fn(l: code, x: code) -> code
    requires category(l) == .list
{
    return l
}

pub concat :: fn(a: code, b: code) -> code {
    return a
}

// ---- names ----------------------------------------------------------------------------------------

pub is_name :: fn(s: string) -> bool {
    return false
}

pub ident :: fn(name: string) -> code
    requires is_name(name)
{
    return absent()
}

pub fresh :: fn(base: string) -> code
    requires is_name(base)
{
    return absent()
}

pub name :: fn(c: code) -> string
    requires node(c).ident != none
{
    if s := node(c).ident { return s }
    return ""
}

// ---- values and literals --------------------------------------------------------------------------

pub value :: fn(v: $T) -> code {
    return absent()
}

pub int_lit :: fn(v: u64) -> code { return make(Node.int_lit(v)) }

pub float_lit :: fn(digits: string) -> code
    requires valid(Node.float_lit(digits))
{
    return make(Node.float_lit(digits))
}

pub char_lit :: fn(r: rune) -> code
    requires cast(u32, r) <= 0x10FFFF
{
    return make(Node.char_lit(r))
}

pub string_lit :: fn(s: string) -> code { return make(Node.string_lit(s)) }

// ---- text -----------------------------------------------------------------------------------------

pub source :: fn(c: code) -> ?string {
    return none
}

pub format :: fn(c: code) -> string {
    return ""
}

pub text :: fn(c: code) -> string {
    if s := source(c) { return s }
    return format(c)
}

// a ++ b (the join helper)
cat :: fn(a: string, b: string) -> string {
    return a
}

Joiner :: struct { s: string }

join_write_str :: fn(data: any, s: string) -> Error {
    j := from_any(Joiner, data)
    j.s = cat(j.s, s)
    return ok
}

join_write :: fn(data: any, bytes: []u8) -> Error {
    s := ""
    err := ok
    unsafe { s, err = str.view_bytes(bytes) }
    if err != ok { return err }
    return join_write_str(data, s)
}

pub join :: fn(parts: ..any) -> string {
    j := Joiner.{}
    w := fmt.Writer.{ data = to_any(&j), write = join_write, write_str = join_write_str }
    for p in parts { _ = fmt.write_any(&w, p) }
    return j.s
}

pub SyntaxError :: error "syntax error"
pub ParseDetail :: struct { pub offset: int; pub message: string }

// The code of s parsed as an Expr (list false) or a QuoteList; absent and
// the error's offset and message on failure.
parse :: fn(s: string, list: bool) -> (code, int, string) {
    return absent(), 0, ""
}

pub parse_expr :: fn(s: string) -> (code, Error(ParseDetail)) {
    c, off, msg := parse(s, false)
    if msg != "" { return c, SyntaxError, ParseDetail.{ offset = off, message = msg } }
    return c, ok
}

pub parse_list :: fn(s: string) -> (code, Error(ParseDetail)) {
    c, off, msg := parse(s, true)
    if msg != "" { return c, SyntaxError, ParseDetail.{ offset = off, message = msg } }
    return c, ok
}

// ---- positions and failures -----------------------------------------------------------------------

pub with_pos :: fn(c: code, like: code) -> code {
    return c
}

pub Failure :: struct { pub at: code; pub note: string }
