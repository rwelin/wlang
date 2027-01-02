// ast: the syntax tree of one file, in flat arrays.
//
// Nodes are 20-byte records in one array, referenced by u32 index; node 0
// is the null node ("absent").  Token references are indices into the
// file's token array (lex.Lexed.toks); token 0 is a placeholder, so 0 also
// means "no token".  Variable-length children live in `extra`: a list is
// the index L of its length, `extra[L]`, followed by the items; list 0 is
// the empty list (`extra[0]` = 0).
//
// Layout per kind (fields not mentioned are 0).  "tok" is the token the
// node is located at for diagnostics unless `first_token` says otherwise.
//
// A name (spec §3.1 `Name`, `Str`) is a token: an IDENT or STRING, or,
// inside a quote, the `$(` of an unquote, whose node `unquote_at` finds.
// "tags" is the list of the `#tag` expressions applying to the item
// (decl.tag.form), 0 for none.
//
//   file         a = list of top-level declarations
//   const_decl   tok = name; a = declared type (0); b = value; c = tags   flags PUB
//                (module or block constant: X :: e, X : T : e)
//   var_decl     tok = name; a = type (0 for `:=` forms is never used); b = init (0)
//   test_decl    tok = name STRING; a = param (0); b = block       flags PARENS
//   insert       tok = #insert; a = expr                [later] (operand or decl)
//   macro_call   tok = '@'; a = the path (ident, or select of a path);
//                b = list of arguments; c = trailing block (0)   [later]
//   lint_decl    tok = #lint; a = expr                  [later]
//   block        tok = '{'; a = list of statements; b = token of the '}'
//   if_stmt      tok = if; a = condition (expr or cond_bind); b = then block;
//                c = else (if_stmt, block or 0)
//   cond_bind    tok = the name; a = expr                (if x := e / while x := e)
//   while_stmt   tok = while; a = condition; b = body
//   for_stmt     tok = for; a = for_head; b = body
//   for_head     tok = first binding name; a = second binding name token (0);
//                b = sequence (or range start); c = range end (0)   flags REF
//   parallel_stmt tok = parallel; a = pool; b = for_head (0 for a task block);
//                c = extra record [body, worker (0), reductions list] [later]
//   worker_clause tok = worker; a = name token; b = scratch expr
//   reduction    tok = reduce; a = operator token; b = variable name token
//   labeled      tok = label name; a = the loop statement
//   switch_stmt  tok = switch; a = operand; b = list of case_clause
//   case_clause  tok = case/else; a = list of values (0 for else); b = list of
//                statements; c = tags                         flags ELSE
//   return_stmt  tok = return; a = list of values (0)
//   break_stmt / continue_stmt   tok = keyword; a = label token (0)
//   defer_stmt   tok = defer; a = statement
//   unsafe_block tok = unsafe; a = block
//   unchecked    tok = #unchecked; a = block               [later]
//   assert_stmt  tok = assert/audit; a = condition; b = message STRING token (0);
//                c = list of message arguments              flags AUDIT
//   expr_stmt    tok = first token; a = the expression
//   define       tok = ':='; a = list of left expressions; b = list of values
//   assign       tok = '='; a = list of places; b = list of values
//   op_assign    tok = operator; op = its token kind; a = place; b = value
//   or_else      tok = else; a = the statement (define, assign or expr_stmt);
//                b = block; c = list of the names (ident nodes: error, detail)
//                flag RETURN (`else return [.v]`): tok = return; b = 0;
//                c = list of the variant name (ident node; empty without .v)
//
//   ident        tok (name = token aux)
//   int_lit, float_lit, char_lit, string_lit, true_lit, false_lit, none_lit   tok
//   paren        tok = '('; a = expr
//   implicit_sel tok = '.'; a = name token                 (.m)
//   composite    tok = '.{'; a = type (0 for an untyped .{}); b = list of elements
//   field_init   tok = field name; a = value                (name = value element)
//   dollar       tok = '$'; a = name token
//   fn_expr      tok = fn; a = list of param; b = list of results (types, or
//                result nodes if named); c = extra record [contracts list, body (0),
//                first node of the subtree (its nodes are first ..= the fn_expr)]
//                flags UNSAFE, FN_TYPE (no body: a function type), RESULTS_PAREN,
//                RESULTS_NAMED
//   param        tok = name; a = type     flags DOLLAR (`$name`), VARIADIC (`..T`)
//   result       tok = name; a = type     (a named result)
//   contract     tok = requires/ensures; a = expr          flags AUDIT, ENSURES
//   struct_type  tok = struct; a = list of field
//   field        tok = name; a = type; b = tags     flags PUB
//   enum_type    tok = enum; a = backing type (0); b = list of member
//   member       tok = name; a = value (0); b = tags
//   union_type   tok = union; a = list of variant
//   variant      tok = name; a = payload type (0); b = tags
//   distinct_type tok; a = operand
//   import_expr  tok = import; a = path STRING token
//   error_expr   tok = error; a = message STRING token
//   run          tok = #run; a = operand
//   system       tok = #system                             [later]
//   foreign      tok = #foreign; a = name STRING token; b = type
//   export_expr  tok = #export; a = name STRING token; b = fn_expr   [later]
//   quote        tok = #quote; a = expr, or (flag LIST) list of items   [later]
//   unquote      tok = '$('; a = expr           flags SPLICE (`$(..e)`)   [later]
//   unary        tok = operator; op = its token kind (- ! ~ &); a = operand
//   ptr_type     tok = '*'; a = element
//   opt_type     tok = '?'; a = element
//   slice_type   tok = '['; a = element                    ([]T)
//   array_type   tok = '['; a = length; b = element        ([N]T, [_]T)
//   binary       tok = operator; op = its token kind; a = left; b = right
//   call         tok = '('; a = callee; b = list of arguments
//   spread       tok = '..'; a = expr                      (..xs argument)
//   index        tok = '['; a = base; b = index
//   slice_expr   tok = '['; a = base; b = low (0); c = high (0)
//   select       tok = the selected name; a = base         (x.f; '.' is tok - 1)
//   deref        tok = '.*'; a = base
//
// Kinds made only by the compiler, in spliced code and code values (spec §24):
//
//   type_ref     tok = a token for its position; a = the type        (ast.Node.type_ref)
//   value_ref    tok = a STRING token holding the value's canonical text;
//                a = the checker's value; b = its type                (ast.Node.value)
vec :: import "vec"
lex :: import "lex"

pub Kind :: enum u8 {
    null
    file; const_decl; var_decl; test_decl; insert; macro_call; lint_decl
    block; if_stmt; cond_bind; while_stmt; for_stmt; for_head; parallel_stmt; worker_clause; reduction
    labeled; switch_stmt; case_clause; return_stmt; break_stmt; continue_stmt
    defer_stmt; unsafe_block; unchecked; assert_stmt
    expr_stmt; define; assign; op_assign; or_else
    ident; int_lit; float_lit; char_lit; string_lit; true_lit; false_lit; none_lit
    paren; implicit_sel; composite; field_init; dollar
    fn_expr; param; result; contract
    struct_type; field; enum_type; member; union_type; variant
    distinct_type; import_expr; error_expr; run; system; foreign; export_expr; quote; unquote
    unary; ptr_type; opt_type; slice_type; array_type
    binary; call; spread; index; slice_expr; select; deref
    type_ref; value_ref
}

// The shape of each kind, for the generic walks of spliced code and code
// values (copying, comparing, counting): one string per kind of four
// roles, for tok, a, b and c:
//   '-' unused    'n' a node    'l' a list    'v' a raw value (types, values)
//   'p' a token   'i' a name token (IDENT, or the `$(` of an unquote)
//   's' a string token (STRING, or `$(`)
//   'f' the fn_expr record [contracts list, body, first node]
//   'r' the parallel_stmt record [body, worker, reductions list]
//   'q' the quote operand: a list with flag LIST, else a node
pub SHAPES :: [78]string.{
    "----", "-l--", "innl", "inn-", "snn-", "pn--", "pnln", "pn--",
    "plp-", "pnnn", "in--", "pnn-", "pnn-", "iinn", "pnnr", "pin-",
    "ppi-", "in--", "pnl-", "plll", "pl--", "pi--", "pi--", "pn--",
    "pn--", "pn--", "pnsl", "pn--", "pll-", "pll-",
    "pnn-", "pnnl", "i---", "p---", "p---", "p---", "p---", "p---", "p---",
    "p---", "pn--", "pi--", "pnl-", "in--", "pi--", "pllf", "in--",
    "in--", "pn--", "pl--", "inl-", "pnl-", "inl-", "pl--", "inl-",
    "pn--", "ps--", "ps--", "pn--", "p---", "psn-", "psn-", "pq--",
    "pn--", "pn--", "pn--", "pn--", "pn--", "pnn-", "pnn-", "pnl-",
    "pn--", "pnn-", "pnnn", "in--", "pn--", "pv--", "svv-",
}


// Node flags.
pub PUB           : u16 : 1
pub PARENS        : u16 : 2     // test_decl: "(...)" present
pub REF           : u16 : 4     // for_head: `for &x`
pub ELSE          : u16 : 8     // case_clause: the else clause
pub AUDIT         : u16 : 16    // assert_stmt, contract
pub ENSURES       : u16 : 32    // contract: ensures (else requires)
pub UNSAFE        : u16 : 64    // fn_expr: unsafe fn
pub FN_TYPE       : u16 : 128   // fn_expr: a function type (no body)
pub RESULTS_PAREN : u16 : 256   // fn_expr: results in parentheses
pub RESULTS_NAMED : u16 : 512   // fn_expr: named results
pub DOLLAR        : u16 : 1024  // param: $name
pub VARIADIC      : u16 : 2048  // param: name: ..T
pub SPLICE        : u16 : 4096  // unquote: a list splice $(..e)
pub LIST          : u16 : 8192  // quote: #quote { items }
pub NOSCOPE       : u16 : 16384 // block: spliced statements, in the enclosing scope (macro.splice.category)
pub RETURN        : u16 : 32768 // or_else: `else return [.v]` (stmt.else.return)

pub Node :: struct {
    pub kind:  Kind
    pub op:    lex.Tok
    pub flags: u16
    pub tok:   u32
    pub a:     u32
    pub b:     u32
    pub c:     u32
}

pub Ast :: struct {
    pub nodes: vec.Vec(Node)
    pub extra: vec.Vec(u32)
    pub root:  u32              // the file node
    pub unquotes: vec.Vec(u32)  // the unquote nodes, in the order of their tokens
}

pub init :: fn(a: *Allocator, size_hint: int) -> Ast {
    t := Ast.{}
    vec.reserve(&t.nodes, a, size_hint + 16)
    vec.reserve(&t.extra, a, size_hint / 2 + 16)
    vec.push(&t.nodes, a, Node.{})      // the null node
    vec.push(&t.extra, a, 0)            // the empty list
    return t
}

pub release :: fn(t: *Ast, a: *Allocator) {
    vec.free(&t.nodes, a)
    vec.free(&t.extra, a)
    vec.free(&t.unquotes, a)
}

// The unquote node whose `$(` is token tok (a name that is an unquote).
// `unquotes` is sorted by token in a file without syntax errors: an
// unquote's operand contains no unquote (syn.unquote.where).
pub unquote_at :: fn(t: *Ast, tok: u32) -> u32 {
    lo := 0
    hi := t.unquotes.n
    while lo < hi {
        mid := (lo + hi) / 2
        n := t.unquotes.items[mid]
        nt := t.nodes.items[n].tok
        if nt == tok { return n }
        if nt < tok { lo = mid + 1 } else { hi = mid }
    }
    return 0
}

pub add :: fn(t: *Ast, a: *Allocator, n: Node) -> u32 {
    vec.push(&t.nodes, a, n)
    return cast(u32, t.nodes.n - 1)
}

// The node children of a node ('n' and 'l' roles of SHAPES), in order:
//     k := ast.kids(t, n)
//     while x := ast.next_kid(t, &k) { … }
pub Kids :: struct {
    nd:   Node
    slot: int       // 0..3: a, b, c
    i:    int       // the next item of a list slot
}

pub kids :: fn(t: *Ast, n: u32) -> Kids { return Kids.{ nd = t.nodes.items[n] } }

pub next_kid :: fn(t: *Ast, k: *Kids) -> ?u32 {
    sh := SHAPES[cast(int, k.nd.kind)]
    while k.slot < 3 {
        v := k.nd.a
        if k.slot == 1 { v = k.nd.b }
        if k.slot == 2 { v = k.nd.c }
        r := sh[k.slot + 1]
        if r == 'n' {
            k.slot += 1
            if v != 0 { return v }
        } else if r == 'l' && v != 0 && k.i < list_len(t, v) {
            k.i += 1
            return list_at(t, v, k.i - 1)
        } else {
            k.slot += 1
            k.i = 0
        }
    }
    return none
}

// The length of list L.
pub list_len :: fn(t: *Ast, l: u32) -> int { return cast(int, t.extra.items[l]) }

// Item i of list L.
pub list_at :: fn(t: *Ast, l: u32, i: int) -> u32 { return t.extra.items[cast(int, l) + 1 + i] }

// The items of list L (a view: stale once `extra` grows).
pub list_items :: fn(t: *Ast, l: u32) -> []u32 {
    s := cast(int, l) + 1
    return t.extra.items[s..s + cast(int, t.extra.items[l])]
}

// Moves the items stack[from..] into a new list and pops them.
pub make_list :: fn(t: *Ast, a: *Allocator, stack: *vec.Vec(u32), from: int) -> u32 {
    k := stack.n - from
    if k == 0 { return 0 }
    l := cast(u32, t.extra.n)
    vec.push(&t.extra, a, cast(u32, k))
    for i in from..stack.n { vec.push(&t.extra, a, stack.items[i]) }
    stack.n = from
    return l
}

// A record of k u32 values in extra; returns its index.
pub make_record :: fn(t: *Ast, a: *Allocator, x0: u32, x1: u32, x2: u32) -> u32 {
    r := cast(u32, t.extra.n)
    vec.push(&t.extra, a, x0)
    vec.push(&t.extra, a, x1)
    vec.push(&t.extra, a, x2)
    return r
}

// The first token of node n (diag.loc.primary: "the first token of the
// construct").
pub first_token :: fn(t: *Ast, n: u32) -> u32 {
    m := n
    while true {
        node := t.nodes.items[m]
        switch node.kind {
        case .binary, .call, .index, .slice_expr, .select, .deref:
            m = node.a
        case .composite:
            if node.a == 0 { return node.tok }
            m = node.a
        case .expr_stmt, .op_assign, .or_else:
            m = node.a
        case .define, .assign:
            m = list_at(t, node.a, 0)
        case .fn_expr:
            if (node.flags & UNSAFE) != 0 { return node.tok - 1 }
            return node.tok
        case .param:
            if (node.flags & DOLLAR) != 0 { return node.tok - 1 }
            return node.tok
        else:
            return node.tok
        }
    }
}
