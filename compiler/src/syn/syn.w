// syn: code values (spec §24): the store of syntax trees that compile-time
// code computes with, and the std/ast primitives over it.
//
// A code value is a handle: an index into `ents` (0: the absent code).
// An entry names a node or a list of a *tree*: a loaded file (a view of
// program text, spec code.value.kinds) or the store's own tree, which has
// the layout of a file (ast.Ast nodes, a lex.Lexed of tokens) so that every
// walk (copying, comparing, formatting) works on both.  Store nodes only
// have store children: a view put into a store node is copied first
// (`own`), with each token remembering the file token it came from
// (`TokInfo.file/tok`), so that splicing it back into that file reuses the
// token, its position and its hygiene.  Nothing in the store is ever
// changed: building returns new nodes.
//
// Files of the module:
//   syn.w   the store, handles, decoding and encoding std/ast `Node`s, valid
//   copy.w  copying trees: views into the store, quotes, splicing into files
//   text.w  ast.format (canonical text) and ast.source
//
// Hygiene (spec §24.5).  A store token has a context (`TokInfo.ctx`): 0
// for use-site identifiers, else an index into `ctxs`: the quote context of
// a module, or a fresh context.  Splicing gives quote-context identifiers
// the expansion's mark; an identifier with a quote or fresh context
// becomes an *alias* name (intern.alias) whose tag is the index of its
// context with the mark, so it binds and resolves only with identifiers of
// the same name, context and mark; the checker falls back from a miss to
// the quote's module scope (`alias_module`).
str    :: import "std/str"
vec    :: import "vec"
intern :: import "intern"
lex    :: import "lex"
ast    :: import "ast"
load   :: import "load"
types  :: import "types"
parse  :: import "parse"

Kind :: ast.Kind
Tok  :: lex.Tok

pub Ent :: struct {
    pub tree: int       // the file, -1: the store, HL: a list of handles (idx: in hl)
    pub list: bool      // idx is a list (an index into extra), else a node
    pub idx:  u32
}

// A store token's origin (file -1: none) and hygiene context; and where
// it was written, for diagnostics (`org`, origin).
pub TokInfo :: struct {
    pub file: int
    pub tok:  u32
    pub ctx:  u32
    org:      Org
}

// Where a token was written (file1 0: unknown): token tok of file file1 - 1,
// in a quote (quote) or as program text.  For a synthetic token of a file
// this is its quote origin (debugger.md §2.3): what diagnostics, trap
// reports and `w1 expand` show as "written by the quote at".
pub Org :: struct {
    pub file1: int
    pub tok:   u32
    pub quote: bool
}

// The origin of synthetic token tok of a file (Store.origins).
Origin :: struct {
    tok: u32
    org: Org
}

// A hygiene context: the quote context of module m with mark k (k 0: not
// yet marked), or (fresh) the k-th fresh context.
pub Ctx :: struct {
    pub fresh: bool
    pub m:     int
    pub k:     u32
}

// A position: token tok of file (file -1: none).
pub Pos :: struct {
    pub file: int
    pub tok:  u32
}

// The tree of a list of handles: hl[idx] is the count, then the handles.
pub HL :: -3

pub Store :: struct {
    a:      *Allocator
    hl:     vec.Vec(u32)        // lists of handles (HL)
    prog:   *load.Program
    names:  *intern.Interner
    pub tt: *types.Table
    pub tree: ast.Ast
    pub lx:   lex.Lexed
    tinfo:  vec.Vec(TokInfo)    // per store token
    npos:   vec.Vec(Pos)        // per store node: the position given by ast.with_pos
    pub ents: vec.Vec(Ent)
    strs:   vec.Vec(string)     // strings handed out (texts), owned by the store
    pub ctxs: vec.Vec(Ctx)
    aliases: Map                // (ctx << 32 | name) → alias
    qctxs:  Map                 // ((m + 1) << 32 | mark) → the index of a quote context
    nfresh: u32
    stack:  vec.Vec(u32)        // scratch for list items
    pub marks: u32              // expansions so far (the mark of the next one)
    // the failure of the last macro evaluation (macro.fail.report)
    pub failed:    bool
    pub fail_at:   u32
    pub fail_msg:  string
    pub fail_name: string       // the error's canonical name
    pub fail_note: string
    origins: []vec.Vec(Origin)      // per file: the origins of its synthetic tokens, by token
    old_nodes: vec.Vec([]ast.Node)  // arrays of files replaced while splicing (see splice)
    old_extra: vec.Vec([]u32)
    old_toks:  vec.Vec([]lex.Token)
    pub started: bool
}

pub init :: fn(a: *Allocator, prog: *load.Program, names: *intern.Interner, tt: *types.Table) -> Store {
    return Store.{ a = a, prog = prog, names = names, tt = tt }
}

// Allocates the store's tables on first use (code that uses no code
// values pays nothing).
start :: fn(s: *Store) {
    if s.started { return }
    s.started = true
    s.tree = ast.init(s.a, 64)
    vec.push(&s.lx.toks, s.a, lex.Token.{})
    vec.push(&s.tinfo, s.a, TokInfo.{ file = -1 })
    vec.push(&s.npos, s.a, Pos.{ file = -1 })
    vec.push(&s.ents, s.a, Ent.{ tree = -1 })
    vec.push(&s.ctxs, s.a, Ctx.{})
    s.aliases = map_init(s.a)
    s.qctxs = map_init(s.a)
    s.origins = vec.make(vec.Vec(Origin), s.a, s.prog.files.n)
}

pub release :: fn(s: *Store) {
    if !s.started { return }
    ast.release(&s.tree, s.a)
    lex.release(&s.lx, s.a)
    vec.free(&s.tinfo, s.a)
    vec.free(&s.npos, s.a)
    vec.free(&s.ents, s.a)
    vec.free(&s.hl, s.a)
    for i in 0..s.strs.n { str.free(s.a, s.strs.items[i]) }
    vec.free(&s.strs, s.a)
    vec.free(&s.ctxs, s.a)
    map_release(&s.aliases, s.a)
    map_release(&s.qctxs, s.a)
    for i in 0..len(s.origins) { vec.free(&s.origins[i], s.a) }
    vec.free_slice(s.a, s.origins)
    vec.free(&s.stack, s.a)
    for i in 0..s.old_nodes.n { vec.free_slice(s.a, s.old_nodes.items[i]) }
    for i in 0..s.old_extra.n { vec.free_slice(s.a, s.old_extra.items[i]) }
    for i in 0..s.old_toks.n { vec.free_slice(s.a, s.old_toks.items[i]) }
    vec.free(&s.old_nodes, s.a)
    vec.free(&s.old_extra, s.a)
    vec.free(&s.old_toks, s.a)
}

// ---- trees ------------------------------------------------------------------------------------

// A tree: a file's or the store's.
pub Tr :: struct {
    pub t:    *ast.Ast
    pub lx:   *lex.Lexed
    pub file: int
    pub src:  []u8
}

pub tree :: fn(s: *Store, f: int) -> Tr {
    if f < 0 { return Tr.{ t = &s.tree, lx = &s.lx, file = -1 } }
    return file_tree(s.prog, f)
}

nd :: fn(tr: Tr, n: u32) -> ast.Node { return tr.t.nodes.items[n] }

// Node n of the store's tree (after the call that made it: the array may
// have grown).
snode_of :: fn(s: *Store, n: u32) -> ast.Node { return s.tree.nodes.items[n] }

tk :: fn(tr: Tr, t: u32) -> lex.Token { return tr.lx.toks.items[t] }

// ---- handles ----------------------------------------------------------------------------------

new_ent :: fn(s: *Store, e: Ent) -> u32 {
    start(s)
    vec.push(&s.ents, s.a, e)
    return cast(u32, s.ents.n - 1)
}

pub ent :: fn(s: *Store, h: u32) -> Ent { return s.ents.items[h] }

// The code of node n of file f (a view of program text).
pub view :: fn(s: *Store, f: int, n: u32) -> u32 {
    if n == 0 { return 0 }
    return new_ent(s, Ent.{ tree = f, idx = n })
}

// The code of list l of file f.
pub view_list :: fn(s: *Store, f: int, l: u32) -> u32 { return new_ent(s, Ent.{ tree = f, list = true, idx = l }) }

hnode :: fn(s: *Store, tr: Tr, n: u32) -> u32 {
    if n == 0 { return 0 }
    return new_ent(s, Ent.{ tree = tr.file, idx = n })
}

hlist :: fn(s: *Store, tr: Tr, l: u32) -> u32 { return new_ent(s, Ent.{ tree = tr.file, list = true, idx = l }) }

// A new store node.
snode :: fn(s: *Store, n: ast.Node) -> u32 {
    start(s)
    vec.push(&s.npos, s.a, Pos.{ file = -1 })
    return ast.add(&s.tree, s.a, n)
}

// A new store list of the items stack[from..].
slist :: fn(s: *Store, from: int) -> u32 { return ast.make_list(&s.tree, s.a, &s.stack, from) }

// A new store token.
stok :: fn(s: *Store, t: lex.Token, info: TokInfo) -> u32 {
    start(s)
    vec.push(&s.tinfo, s.a, info)
    return lex.add_token(&s.lx, s.a, t)
}

pub tok_info :: fn(s: *Store, t: u32) -> TokInfo { return s.tinfo.items[t] }

// Where token t of file f was written: for a synthetic token its recorded
// origin (file1 0 if none: made by ast.make, ast.ident, a parse or an
// unquote of a value), otherwise t itself (program text).
pub origin :: fn(s: *Store, f: int, t: u32) -> Org {
    tr := file_tree(s.prog, f)
    if tr.lx.toks.items[t].flags & lex.SYNTH == 0 { return Org.{ file1 = f + 1, tok = t } }
    if !s.started { return Org.{} }
    xs := vec.view(&s.origins[f])
    lo := 0
    hi := len(xs)
    while lo < hi {
        mid := (lo + hi) / 2
        if xs[mid].tok < t { lo = mid + 1 } else { hi = mid }
    }
    if lo < len(xs) && xs[lo].tok == t { return xs[lo].org }
    return Org.{}
}

// Records the origin of new synthetic token t of file f.
add_origin :: fn(s: *Store, f: int, t: u32, o: Org) {
    if o.file1 == 0 { return }
    vec.push(&s.origins[f], s.a, Origin.{ tok = t, org = o })
}

// A string owned by the store.
keep :: fn(s: *Store, b: []u8) -> string {
    x, err := str.from_bytes(s.a, b)
    if err != ok { x = "" }
    vec.push(&s.strs, s.a, x)
    return x
}

// The store node of handle h (absent: 0): a store node, or a copy of the
// viewed node.  A list is not a node (0).
pub own :: fn(s: *Store, h: u32) -> u32 {
    if h == 0 { return 0 }
    e := s.ents.items[h]
    if e.list { return 0 }
    if e.tree < 0 { return e.idx }
    return copy_view(s, tree(s, e.tree), e.idx)
}

// The store list of list handle h (a copy of a viewed list).
own_list :: fn(s: *Store, h: u32) -> u32 {
    e := s.ents.items[flat(s, h)]
    if e.tree < 0 { return e.idx }
    tr := tree(s, e.tree)
    from := s.stack.n
    for i in 0..ast.list_len(tr.t, e.idx) { vec.push(&s.stack, s.a, ast.list_at(tr.t, e.idx, i)) }
    // copy after collecting: copying uses the stack too
    for i in from..s.stack.n { s.stack.items[i] = copy_view(s, tr, s.stack.items[i]) }
    return slist(s, from)
}

// ---- categories and lists (std/ast category, len, at, list, push, concat) ----------------------

pub Category :: enum u8 { absent; list; expr; stmt; decl; part }

pub kind_category :: fn(k: Kind) -> Category {
    switch k {
    case .field_init, .spread, .case_clause, .param, .result, .contract, .field, .member, .variant:
        return .part
    case .block, .if_stmt, .while_stmt, .for_stmt, .switch_stmt, .return_stmt, .break_stmt, .continue_stmt,
         .labeled, .defer_stmt, .unsafe_block, .unchecked, .parallel_stmt, .assert_stmt,
         .expr_stmt, .define, .assign, .op_assign, .or_else, .var_decl:
        return .stmt
    case .const_decl, .test_decl:
        return .decl
    else:
        return .expr
    }
}

pub category :: fn(s: *Store, h: u32) -> Category {
    if h == 0 { return .absent }
    e := s.ents.items[h]
    if e.list { return .list }
    return kind_category(nd(tree(s, e.tree), e.idx).kind)
}

// The kind of the expression of expression statement h (null if h is
// not one).
pub stmt_expr_kind :: fn(s: *Store, h: u32) -> Kind {
    if kind_of(s, h) != .expr_stmt { return .null }
    tr := tree(s, s.ents.items[h].tree)
    return nd(tr, nd(tr, s.ents.items[h].idx).a).kind
}

// The kind of node handle h (null for absent and lists).
pub kind_of :: fn(s: *Store, h: u32) -> Kind {
    if h == 0 { return .null }
    e := s.ents.items[h]
    if e.list { return .null }
    return nd(tree(s, e.tree), e.idx).kind
}

pub count :: fn(s: *Store, h: u32) -> int {
    e := s.ents.items[h]
    if e.tree == HL { return cast(int, s.hl.items[e.idx]) }
    return ast.list_len(tree(s, e.tree).t, e.idx)
}

pub at :: fn(s: *Store, h: u32, i: int) -> u32 {
    e := s.ents.items[h]
    if e.tree == HL { return s.hl.items[cast(int, e.idx) + 1 + i] }
    tr := tree(s, e.tree)
    return hnode(s, tr, ast.list_at(tr.t, e.idx, i))
}

// The list of the items: absent items are left out, and a list item
// stands for its items (lists hold nodes).  If an item is program text,
// the list is a list of handles (HL), so that its items stay views (a
// lint's `ast.children` keeps the checker's annotations); otherwise it is
// a store list.
pub list :: fn(s: *Store, items: []u32) -> u32 {
    start(s)
    if has_view(s, items) {
        at0 := s.hl.n
        vec.push(&s.hl, s.a, 0)
        for h in items { push_handles(s, h) }
        s.hl.items[at0] = cast(u32, s.hl.n - at0 - 1)
        return new_ent(s, Ent.{ tree = HL, list = true, idx = cast(u32, at0) })
    }
    from := s.stack.n
    for h in items { push_item(s, h) }
    return new_ent(s, Ent.{ tree = -1, list = true, idx = slist(s, from) })
}

// Is one of the items program text?
has_view :: fn(s: *Store, items: []u32) -> bool {
    for h in items {
        if h != 0 && s.ents.items[h].tree != -1 { return true }
    }
    return false
}

// Appends the handles of the nodes of h to s.hl.
push_handles :: fn(s: *Store, h: u32) {
    if h == 0 { return }
    e := s.ents.items[h]
    if !e.list {
        vec.push(&s.hl, s.a, h)
        return
    }
    for i in 0..count(s, h) { vec.push(&s.hl, s.a, at(s, h, i)) }
}

// h, or for a list of handles the equal store list (for the walks over a
// tree's lists: copying, formatting, sizes).
pub flat :: fn(s: *Store, h: u32) -> u32 {
    if h == 0 || s.ents.items[h].tree != HL { return h }
    from := s.stack.n
    push_item(s, h)
    return new_ent(s, Ent.{ tree = -1, list = true, idx = slist(s, from) })
}

push_item :: fn(s: *Store, h: u32) {
    if h == 0 { return }
    e := s.ents.items[h]
    if e.tree == HL {
        // own() may grow the stack: collect first
        n := count(s, h)
        from := s.stack.n
        for i in 0..n { vec.push(&s.stack, s.a, 0) }
        for i in 0..n {
            x := own(s, at(s, h, i))
            s.stack.items[from + i] = x
        }
        return
    }
    if e.list {
        tr := tree(s, e.tree)
        n := ast.list_len(tr.t, e.idx)
        for i in 0..n {
            x := ast.list_at(tr.t, e.idx, i)
            if e.tree >= 0 { x = copy_view(s, tr, x) }
            vec.push(&s.stack, s.a, x)
        }
        return
    }
    vec.push(&s.stack, s.a, own(s, h))
}

// ast.push(l, x): l with x appended.
pub push :: fn(s: *Store, l: u32, x: u32) -> u32 {
    from := s.stack.n
    push_item(s, l)
    push_item(s, x)
    return new_ent(s, Ent.{ tree = -1, list = true, idx = slist(s, from) })
}

// ast.concat(a, b): the items of both.
pub concat :: fn(s: *Store, a: u32, b: u32) -> u32 {
    two := [2]u32.{ a, b }
    return list(s, two[..])
}

// ---- names -----------------------------------------------------------------------------------

// Is s an IDENT that is not a keyword (ast.is_name)?
pub is_name :: fn(s: string) -> bool {
    if len(s) == 0 { return false }
    for i in 0..len(s) {
        ch := s[i]
        letter := ch >= 'a' && ch <= 'z' || ch >= 'A' && ch <= 'Z' || ch == '_'
        if !letter && !(i > 0 && ch >= '0' && ch <= '9') { return false }
    }
    for k in intern.KEYWORDS {
        if k == s { return false }
    }
    return true
}

// A new identifier node named s, with hygiene context ctx (0: use-site).
pub ident :: fn(s: *Store, name: string, ctx: u32) -> u32 {
    id := intern.intern_string(s.names, name)
    t := stok(s, lex.Token.{ kind = .ident, aux = id }, TokInfo.{ file = -1, ctx = ctx })
    return new_ent(s, Ent.{ tree = -1, idx = snode(s, ast.Node.{ kind = .ident, tok = t }) })
}

// ast.fresh(base): an identifier with a new fresh context.
pub fresh :: fn(s: *Store, name: string) -> u32 {
    start(s)
    s.nfresh += 1
    vec.push(&s.ctxs, s.a, Ctx.{ fresh = true, k = s.nfresh })
    return ident(s, name, cast(u32, s.ctxs.n - 1))
}

// The index of the quote context of module m with mark k.
pub quote_ctx :: fn(s: *Store, m: int, k: u32) -> u32 {
    start(s)
    key := cast(u64, m + 1) << 32 | cast(u64, k)
    x := map_get(&s.qctxs, key)
    if x != 0 { return x }
    vec.push(&s.ctxs, s.a, Ctx.{ m = m, k = k })
    x = cast(u32, s.ctxs.n - 1)
    map_put(&s.qctxs, s.a, key, x)
    return x
}

// The alias of name with context index ctx (made once per pair).
pub alias :: fn(s: *Store, name: u32, ctx: u32) -> u32 {
    key := cast(u64, ctx) << 32 | cast(u64, name)
    id := map_get(&s.aliases, key)
    if id != 0 { return id }
    id = intern.alias(s.names, name, ctx)
    map_put(&s.aliases, s.a, key, id)
    return id
}

// A map from u64 keys to non-zero u32 values (open addressing; a slot
// holds key + 1, 0 is empty).
pub Map :: struct {
    keys: []u64
    vals: []u32
    used: int
}

pub map_init :: fn(a: *Allocator) -> Map { return Map.{ keys = vec.make(u64, a, 256), vals = vec.make(u32, a, 256) } }

pub map_release :: fn(m: *Map, a: *Allocator) {
    vec.free_slice(a, m.keys)
    vec.free_slice(a, m.vals)
}

map_slot :: fn(keys: []u64, key: u64) -> int {
    mask := len(keys) - 1
    i := cast(int, ((key + 1) *% 0x9E3779B97F4A7C15) >> 40) & mask
    while keys[i] != 0 && keys[i] != key + 1 { i = (i + 1) & mask }
    return i
}

// The value of key (0: none).
pub map_get :: fn(m: *Map, key: u64) -> u32 {
    i := map_slot(m.keys, key)
    if m.keys[i] == 0 { return 0 }
    return m.vals[i]
}

// Adds key (not in m) with value v.
pub map_put :: fn(m: *Map, a: *Allocator, key: u64, v: u32) {
    i := map_slot(m.keys, key)
    m.keys[i] = key + 1
    m.vals[i] = v
    m.used += 1
    if m.used * 2 <= len(m.keys) { return }
    ok_ := m.keys
    ov := m.vals
    m.keys = vec.make(u64, a, 2 * len(ok_))
    m.vals = vec.make(u32, a, 2 * len(ok_))
    for j in 0..len(ok_) {
        if ok_[j] == 0 { continue }
        p := map_slot(m.keys, ok_[j] - 1)
        m.keys[p] = ok_[j]
        m.vals[p] = ov[j]
    }
    vec.free_slice(a, ok_)
    vec.free_slice(a, ov)
}

// The module of the quote context of alias name id: -1 for a fresh
// context, -2 if id is not an alias.
pub alias_module :: fn(s: *Store, names: *intern.Interner, id: u32) -> int {
    if !intern.is_alias(names, id) { return -2 }
    x := s.ctxs.items[intern.tag(names, id)]
    if x.fresh { return -1 }
    return x.m
}

// ---- std/ast Node (spec §18.10) --------------------------------------------------------------

// The variants of ast.Node, in the order of std/ast.
pub V :: enum u8 {
    absent; list; ident; int_lit; float_lit; char_lit; string_lit; true_lit; false_lit; none_lit
    value; type_ref
    paren; implicit_sel; composite; field_init; dollar; unary; binary; call; spread; index; slice
    select; deref; fn_expr; ptr_type; opt_type; slice_type; array_type; struct_type; enum_type
    union_type; distinct_type; import_expr; error_expr; run; system; foreign; export_expr; insert
    macro_call
    block; if_stmt; while_stmt; for_stmt; switch_stmt; return_stmt; break_stmt; continue_stmt
    labeled; defer_stmt; unsafe_block; unchecked; parallel_stmt; assert_stmt
    expr_stmt; define; assign; op_assign; var_decl; or_else
    const_decl; test_decl
    case_clause; param; result; contract; field; member; variant
}

// The roles of the payload fields of each variant (std.ast.categories):
//   e expr   o expr or absent   n ident   N ident or absent   b body (a
//   block or a list of statements)   B a body or absent   q a statement
//   E else (if_stmt, a body, or absent)   L a while or for statement
//   m a param or absent   G a string_lit or absent
//   lists: A arguments   Z composite elements   Y expressions   X the
//   left side of an assignment (expressions or _)   J idents
//   S statements   P params   R results   C contracts   F fields   M members
//   W variants   K cases   T tags   H a path (idents, at least one)
//   scalars: f bool   k enum   u u64   r rune   s string   t type
//   c int   v value id
ROLES :: [71]string.{
    "", "c", "s", "u", "s", "r", "s", "", "", "",
    "tsv", "t",
    "e", "n", "oZ", "ne", "n", "ke", "kee", "eA", "e", "ee", "eoo",
    "en", "e", "fPRCB", "e", "e", "e", "oe", "F", "oM",
    "W", "e", "s", "s", "e", "", "se", "se", "e",
    "HAB",
    "S", "NebE", "Neb", "fnNeob", "eK", "Y", "N", "N",
    "nL", "q", "b", "b", "-", "feGY",
    "e", "XY", "XY", "kee", "noo", "qNNBfN",
    "fTnoe", "smb",
    "fYS", "ffne", "Ne", "ffe", "fTne", "Tno", "Tno",
}

// The number of members of the enums UnOp, BinOp, AssignOp.
UNOPS :: 4
BINOPS :: 21
ASSIGNOPS :: 13

UN_TOKS :: [4]Tok.{ .minus, .bang, .tilde, .amp }
BIN_TOKS :: [21]Tok.{ .oror, .andand, .eq, .ne, .lt, .le, .gt, .ge, .plus, .minus, .plus_wrap, .minus_wrap,
    .pipe, .caret, .star, .slash, .percent, .star_wrap, .shl, .shr, .amp }
ASSIGN_TOKS :: [13]Tok.{ .plus_assign, .minus_assign, .star_assign, .slash_assign, .percent_assign,
    .plus_wrap_assign, .minus_wrap_assign, .star_wrap_assign, .amp_assign, .pipe_assign, .caret_assign,
    .shl_assign, .shr_assign }

// The index of operator token k in UN_TOKS (which 0), BIN_TOKS (1) or
// ASSIGN_TOKS (2).
op_index :: fn(which: int, k: Tok) -> u64 {
    for i in 0..BINOPS {
        if op_tok(which, cast(u64, i)) == k { return cast(u64, i) }
    }
    return 0
}

op_tok :: fn(which: int, i: u64) -> Tok {
    j := cast(int, i)
    if which == 0 {
        if j < UNOPS { return UN_TOKS[j] }
    } else if which == 1 {
        if j < BINOPS { return BIN_TOKS[j] }
    } else if j < ASSIGNOPS {
        return ASSIGN_TOKS[j]
    }
    return .none_
}

// A decoded node: its variant and payload fields (x: scalars and codes, s:
// strings), by field index.
pub Fields :: struct {
    pub v: V
    pub x: [6]u64
    pub s: [6]string
}

// ast.node(h): one level of h.
pub decode :: fn(s: *Store, h: u32) -> Fields {
    f := Fields.{}
    if h == 0 { return f }
    e := s.ents.items[h]
    if e.list {
        f.v = .list
        f.x[0] = cast(u64, count(s, h))
        return f
    }
    tr := tree(s, e.tree)
    n := nd(tr, e.idx)
    switch n.kind {
    case .ident:
        f.v = .ident
        f.s[0] = intern.name(s.names, tk(tr, n.tok).aux)
    case .int_lit:
        f.v = .int_lit
        f.x[0] = lex.int_value(tr.lx, n.tok)
    case .float_lit:
        f.v = .float_lit
        f.s[0] = float_digits(s, tr, n.tok)
    case .char_lit:
        f.v = .char_lit
        f.x[0] = cast(u64, tk(tr, n.tok).aux)
    case .string_lit:
        f.v = .string_lit
        f.s[0] = lex.string_value(tr.lx, n.tok)
    case .true_lit: f.v = .true_lit
    case .false_lit: f.v = .false_lit
    case .none_lit: f.v = .none_lit
    case .value_ref:
        f.v = .value
        f.x[0] = cast(u64, n.b)
        f.s[1] = lex.string_value(tr.lx, n.tok)
        f.x[2] = cast(u64, n.a)
    case .type_ref:
        f.v = .type_ref
        f.x[0] = cast(u64, n.a)
    case .paren: one(s, tr, &f, .paren, n.a)
    case .implicit_sel:
        f.v = .implicit_sel
        f.x[0] = cast(u64, hname(s, tr, n.a))
    case .composite:
        f.v = .composite
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hlist(s, tr, n.b))
    case .field_init:
        f.v = .field_init
        f.x[0] = cast(u64, hname(s, tr, n.tok))
        f.x[1] = cast(u64, hnode(s, tr, n.a))
    case .dollar:
        f.v = .dollar
        f.x[0] = cast(u64, hname(s, tr, n.a))
    case .unary:
        f.v = .unary
        f.x[0] = op_index(0, n.op)
        f.x[1] = cast(u64, hnode(s, tr, n.a))
    case .binary:
        f.v = .binary
        f.x[0] = op_index(1, n.op)
        f.x[1] = cast(u64, hnode(s, tr, n.a))
        f.x[2] = cast(u64, hnode(s, tr, n.b))
    case .call:
        f.v = .call
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hlist(s, tr, n.b))
    case .spread: one(s, tr, &f, .spread, n.a)
    case .index:
        f.v = .index
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hnode(s, tr, n.b))
    case .slice_expr:
        f.v = .slice
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hnode(s, tr, n.b))
        f.x[2] = cast(u64, hnode(s, tr, n.c))
    case .select:
        f.v = .select
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hname(s, tr, n.tok))
    case .deref: one(s, tr, &f, .deref, n.a)
    case .fn_expr:
        f.v = .fn_expr
        f.x[0] = flag(n, ast.UNSAFE)
        f.x[1] = cast(u64, hlist(s, tr, n.a))
        f.x[2] = cast(u64, results(s, tr, n))
        rec := cast(int, n.c)
        f.x[3] = cast(u64, hlist(s, tr, tr.t.extra.items[rec]))
        f.x[4] = cast(u64, hnode(s, tr, tr.t.extra.items[rec + 1]))
    case .ptr_type: one(s, tr, &f, .ptr_type, n.a)
    case .opt_type: one(s, tr, &f, .opt_type, n.a)
    case .slice_type: one(s, tr, &f, .slice_type, n.a)
    case .array_type:
        f.v = .array_type
        ln := nd(tr, n.a)
        if !(ln.kind == .ident && intern.name(s.names, tk(tr, ln.tok).aux) == "_") { f.x[0] = cast(u64, hnode(s, tr, n.a)) }
        f.x[1] = cast(u64, hnode(s, tr, n.b))
    case .struct_type:
        f.v = .struct_type
        f.x[0] = cast(u64, hlist(s, tr, n.a))
    case .enum_type:
        f.v = .enum_type
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hlist(s, tr, n.b))
    case .union_type:
        f.v = .union_type
        f.x[0] = cast(u64, hlist(s, tr, n.a))
    case .distinct_type: one(s, tr, &f, .distinct_type, n.a)
    case .import_expr:
        f.v = .import_expr
        f.s[0] = lex.string_value(tr.lx, n.a)
    case .error_expr:
        f.v = .error_expr
        f.s[0] = lex.string_value(tr.lx, n.a)
    case .run: one(s, tr, &f, .run, n.a)
    case .system: f.v = .system
    case .foreign, .export_expr:
        f.v = .foreign
        if n.kind == .export_expr { f.v = .export_expr }
        f.s[0] = lex.string_value(tr.lx, n.a)
        f.x[1] = cast(u64, hnode(s, tr, n.b))
    case .insert: one(s, tr, &f, .insert, n.a)
    case .macro_call:
        f.v = .macro_call
        f.x[0] = cast(u64, path_list(s, tr, n.a))
        f.x[1] = cast(u64, hlist(s, tr, n.b))
        f.x[2] = cast(u64, hnode(s, tr, n.c))
    case .block:
        f.v = .block
        f.x[0] = cast(u64, hlist(s, tr, n.a))
    case .if_stmt, .while_stmt:
        f.v = .if_stmt
        if n.kind == .while_stmt { f.v = .while_stmt }
        cn := nd(tr, n.a)
        if cn.kind == .cond_bind {
            f.x[0] = cast(u64, hname(s, tr, cn.tok))
            f.x[1] = cast(u64, hnode(s, tr, cn.a))
        } else {
            f.x[1] = cast(u64, hnode(s, tr, n.a))
        }
        f.x[2] = cast(u64, hnode(s, tr, n.b))
        f.x[3] = cast(u64, hnode(s, tr, n.c))
    case .for_stmt:
        f.v = .for_stmt
        hd := nd(tr, n.a)
        f.x[0] = flag(hd, ast.REF)
        f.x[1] = cast(u64, hname(s, tr, hd.tok))
        f.x[2] = cast(u64, hname(s, tr, hd.a))
        f.x[3] = cast(u64, hnode(s, tr, hd.b))
        f.x[4] = cast(u64, hnode(s, tr, hd.c))
        f.x[5] = cast(u64, hnode(s, tr, n.b))
    case .switch_stmt:
        f.v = .switch_stmt
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        f.x[1] = cast(u64, hlist(s, tr, n.b))
    case .return_stmt:
        f.v = .return_stmt
        f.x[0] = cast(u64, hlist(s, tr, n.a))
    case .break_stmt, .continue_stmt:
        f.v = .break_stmt
        if n.kind == .continue_stmt { f.v = .continue_stmt }
        f.x[0] = cast(u64, hname(s, tr, n.a))
    case .labeled:
        f.v = .labeled
        f.x[0] = cast(u64, hname(s, tr, n.tok))
        f.x[1] = cast(u64, hnode(s, tr, n.a))
    case .defer_stmt: one(s, tr, &f, .defer_stmt, n.a)
    case .unsafe_block: one(s, tr, &f, .unsafe_block, n.a)
    case .unchecked: one(s, tr, &f, .unchecked, n.a)
    case .assert_stmt:
        f.v = .assert_stmt
        f.x[0] = flag(n, ast.AUDIT)
        f.x[1] = cast(u64, hnode(s, tr, n.a))
        f.x[2] = cast(u64, hstring(s, tr, n.b))
        f.x[3] = cast(u64, hlist(s, tr, n.c))
    case .expr_stmt: one(s, tr, &f, .expr_stmt, n.a)
    case .define, .assign:
        f.v = .define
        if n.kind == .assign { f.v = .assign }
        f.x[0] = cast(u64, hlist(s, tr, n.a))
        f.x[1] = cast(u64, hlist(s, tr, n.b))
    case .op_assign:
        f.v = .op_assign
        f.x[0] = op_index(2, n.op)
        f.x[1] = cast(u64, hnode(s, tr, n.a))
        f.x[2] = cast(u64, hnode(s, tr, n.b))
    case .var_decl:
        f.v = .var_decl
        f.x[0] = cast(u64, hname(s, tr, n.tok))
        f.x[1] = cast(u64, hnode(s, tr, n.a))
        f.x[2] = cast(u64, hnode(s, tr, n.b))
    case .const_decl:
        f.v = .const_decl
        f.x[0] = flag(n, ast.PUB)
        f.x[1] = cast(u64, hlist(s, tr, n.c))
        f.x[2] = cast(u64, hname(s, tr, n.tok))
        f.x[3] = cast(u64, hnode(s, tr, n.a))
        f.x[4] = cast(u64, hnode(s, tr, n.b))
    case .test_decl:
        f.v = .test_decl
        f.s[0] = lex.string_value(tr.lx, n.tok)
        f.x[1] = cast(u64, hnode(s, tr, n.a))
        f.x[2] = cast(u64, hnode(s, tr, n.b))
    case .case_clause:
        f.v = .case_clause
        f.x[0] = flag(n, ast.ELSE)
        f.x[1] = cast(u64, hlist(s, tr, n.a))
        f.x[2] = cast(u64, hlist(s, tr, n.b))
    case .param:
        f.v = .param
        f.x[0] = flag(n, ast.DOLLAR)
        f.x[1] = flag(n, ast.VARIADIC)
        f.x[2] = cast(u64, hname(s, tr, n.tok))
        f.x[3] = cast(u64, hnode(s, tr, n.a))
    case .result:
        f.v = .result
        f.x[0] = cast(u64, hname(s, tr, n.tok))
        f.x[1] = cast(u64, hnode(s, tr, n.a))
    case .contract:
        f.v = .contract
        f.x[0] = flag(n, ast.ENSURES)
        f.x[1] = flag(n, ast.AUDIT)
        f.x[2] = cast(u64, hnode(s, tr, n.a))
    case .field:
        f.v = .field
        f.x[0] = flag(n, ast.PUB)
        f.x[1] = cast(u64, hlist(s, tr, n.b))
        f.x[2] = cast(u64, hname(s, tr, n.tok))
        f.x[3] = cast(u64, hnode(s, tr, n.a))
    case .member, .variant:
        f.v = .member
        if n.kind == .variant { f.v = .variant }
        f.x[0] = cast(u64, hlist(s, tr, n.b))
        f.x[1] = cast(u64, hname(s, tr, n.tok))
        f.x[2] = cast(u64, hnode(s, tr, n.a))
    case .or_else:
        f.v = .or_else
        f.x[0] = cast(u64, hnode(s, tr, n.a))
        nn := ast.list_len(tr.t, n.c)
        if n.flags & ast.RETURN != 0 {
            // else return [.v]: ret, variant
            f.x[4] = 1
            if nn > 0 { f.x[5] = cast(u64, hnode(s, tr, ast.list_at(tr.t, n.c, 0))) }
        } else {
            if nn > 0 { f.x[1] = cast(u64, hnode(s, tr, ast.list_at(tr.t, n.c, 0))) }
            if nn > 1 { f.x[2] = cast(u64, hnode(s, tr, ast.list_at(tr.t, n.c, 1))) }
            f.x[3] = cast(u64, hnode(s, tr, n.b))
        }
    else:
        // quotes, unquotes and parallel statements have no Node
    }
    return f
}

one :: fn(s: *Store, tr: Tr, f: *Fields, v: V, a: u32) {
    f.v = v
    f.x[0] = cast(u64, hnode(s, tr, a))
}

flag :: fn(n: ast.Node, fl: u16) -> u64 {
    if n.flags & fl != 0 { return 1 }
    return 0
}

// The ident code of name token t of tree tr (0: absent).
hname :: fn(s: *Store, tr: Tr, t: u32) -> u32 {
    if t == 0 { return 0 }
    st := t
    if tr.file >= 0 { st = token_from(s, tr, t) }
    return new_ent(s, Ent.{ tree = -1, idx = snode(s, ast.Node.{ kind = .ident, tok = st }) })
}

// The string_lit code of STRING token t (0: absent).
hstring :: fn(s: *Store, tr: Tr, t: u32) -> u32 {
    if t == 0 { return 0 }
    st := t
    if tr.file >= 0 { st = token_from(s, tr, t) }
    return new_ent(s, Ent.{ tree = -1, idx = snode(s, ast.Node.{ kind = .string_lit, tok = st }) })
}

// The results of fn_expr n as a list of result nodes.
results :: fn(s: *Store, tr: Tr, n: ast.Node) -> u32 {
    if n.flags & ast.RESULTS_NAMED != 0 { return hlist(s, tr, n.b) }
    from := s.stack.n
    for i in 0..ast.list_len(tr.t, n.b) {
        ty := ast.list_at(tr.t, n.b, i)
        if tr.file >= 0 { ty = copy_view(s, tr, ty) }
        vec.push(&s.stack, s.a, snode(s, ast.Node.{ kind = .result, a = ty }))
    }
    return new_ent(s, Ent.{ tree = -1, list = true, idx = slist(s, from) })
}

// The path of a macro invocation (an ident or a select chain) as a list
// of idents.
path_list :: fn(s: *Store, tr: Tr, p: u32) -> u32 {
    toks: vec.Vec(u32)
    defer vec.free(&toks, s.a)
    q := p
    while nd(tr, q).kind == .select {
        vec.push(&toks, s.a, nd(tr, q).tok)
        q = nd(tr, q).a
    }
    vec.push(&toks, s.a, nd(tr, q).tok)
    from := s.stack.n
    i := toks.n - 1
    while i >= 0 {
        t := toks.items[i]
        if tr.file >= 0 { t = token_from(s, tr, t) }
        vec.push(&s.stack, s.a, snode(s, ast.Node.{ kind = .ident, tok = t }))
        i -= 1
    }
    return new_ent(s, Ent.{ tree = -1, list = true, idx = slist(s, from) })
}

float_digits :: fn(s: *Store, tr: Tr, t: u32) -> string {
    b := lex.float_text(tr.lx, tr.src, t)
    out: vec.Vec(u8)
    defer vec.free(&out, s.a)
    for x in b {
        if x != '_' { vec.push(&out, s.a, x) }
    }
    return keep(s, vec.view(&out))
}

// ---- valid and make ------------------------------------------------------------------------------

// The roles of variant v.
roles :: fn(v: V) -> string { return ROLES[cast(int, v)] }

// ast.valid(f).
pub valid :: fn(s: *Store, f: Fields) -> bool {
    r := roles(f.v)
    if r == "-" { return false }
    for i in 0..len(r) {
        if !valid_field(s, f, r[i], f.x[i], f.s[i]) { return false }
    }
    switch f.v {
    case .ident: return is_name(f.s[0]) || f.s[0] == "_"
    case .float_lit: return valid_float(f.s[0])
    case .unary: return f.x[0] < cast(u64, UNOPS)
    case .binary: return f.x[0] < cast(u64, BINOPS)
    case .op_assign: return f.x[0] < cast(u64, ASSIGNOPS)
    case .value: return f.x[2] != 0
    case .expr_stmt:
        k := kind_of(s, cast(u32, f.x[0]))
        return k == .call || k == .macro_call || k == .insert       // syn.simple.shape
    case .or_else:
        // syn.else.shape: after `:=` or `=` with one value, or a call
        st := decode(s, cast(u32, f.x[0]))
        if f.x[2] != 0 && f.x[1] == 0 { return false }
        // with ret (else return [.v]) no names and no body; without it a body and no variant
        if f.x[4] != 0 && (f.x[1] != 0 || f.x[3] != 0) { return false }
        if f.x[4] == 0 && (f.x[3] == 0 || f.x[5] != 0) { return false }
        if st.v == .define || st.v == .assign { return count(s, cast(u32, st.x[1])) == 1 }
        return st.v == .expr_stmt && kind_of(s, cast(u32, st.x[0])) == .call
    case .fn_expr:
        // syn.results.all_or_none
        l := cast(u32, f.x[2])
        named := 0
        for i in 0..count(s, l) {
            if decode(s, at(s, l, i)).x[0] != 0 { named += 1 }
        }
        return named == 0 || named == count(s, l)
    case .composite:
        // syn.expr.elem_named: all elements named or none
        l := cast(u32, f.x[1])
        named := 0
        for i in 0..count(s, l) {
            if kind_of(s, at(s, l, i)) == .field_init { named += 1 }
        }
        return named == 0 || named == count(s, l)
    else:
        return true
    }
}

valid_float :: fn(d: string) -> bool {
    if len(d) == 0 || d[0] < '0' || d[0] > '9' { return false }
    for i in 0..len(d) {
        ch := d[i]
        if !(ch >= '0' && ch <= '9' || ch >= 'a' && ch <= 'f' || ch >= 'A' && ch <= 'F' || ch == '.' || ch == 'x' || ch == 'X' ||
             ch == 'p' || ch == 'P' || ch == '+' || ch == '-') {
            return false
        }
    }
    return true
}

valid_field :: fn(s: *Store, f: Fields, r: u8, x: u64, str_: string) -> bool {
    h := truncate(u32, x)      // a handle, for the roles that have one
    switch r {
    case 'e': return is_operand(s, h)
    case 'o': return h == 0 || is_operand(s, h)
    case 'n': return kind_of(s, h) == .ident
    case 'N': return h == 0 || kind_of(s, h) == .ident
    case 'b': return is_body(s, h)
    case 'B': return h == 0 || is_body(s, h)
    case 'q': return category(s, h) == .stmt || kind_of(s, h) == .const_decl
    case 'E': return h == 0 || kind_of(s, h) == .if_stmt || is_body(s, h)
    case 'L': return kind_of(s, h) == .while_stmt || kind_of(s, h) == .for_stmt
    case 'm': return h == 0 || kind_of(s, h) == .param
    case 'G': return h == 0 || kind_of(s, h) == .string_lit
    case 'A':
        if category(s, h) != .list { return false }
        n := count(s, h)
        for i in 0..n {
            k := kind_of(s, at(s, h, i))
            if !(is_operand(s, at(s, h, i)) || k == .spread && i == n - 1) { return false }
        }
        return true
    case 'Z':
        if category(s, h) != .list { return false }
        for i in 0..count(s, h) {
            if !(is_operand(s, at(s, h, i)) || kind_of(s, at(s, h, i)) == .field_init) { return false }
        }
        return true
    case 'Y', 'T': return all(s, h, .null, true)
    case 'X':
        if category(s, h) != .list { return false }
        for i in 0..count(s, h) {
            if category(s, at(s, h, i)) != .expr { return false }
        }
        return true
    case 'J', 'H':
        if r == 'H' && (category(s, h) != .list || count(s, h) == 0) { return false }
        return all(s, h, .ident, false)
    case 'S': return is_stmts(s, h)
    case 'P': return all(s, h, .param, false)
    case 'R': return all(s, h, .result, false)
    case 'C': return all(s, h, .contract, false)
    case 'F': return all(s, h, .field, false)
    case 'M': return all(s, h, .member, false)
    case 'W': return all(s, h, .variant, false)
    case 'K': return all(s, h, .case_clause, false)
    case 't': return x != 0 && cast(int, x) < s.tt.types.n
    case 'f': return x <= 1
    case 'r': return x <= 0x10FFFF
    else: return true
    }
}

// Is h a list whose items are all of kind k (expr: all expressions)?
// Is h an expression (an operand; `_` is one too: where it may not be,
// checking the spliced code reports it, code.ast.valid)?
is_operand :: fn(s: *Store, h: u32) -> bool { return category(s, h) == .expr }

all :: fn(s: *Store, h: u32, k: Kind, expr: bool) -> bool {
    if category(s, h) != .list { return false }
    for i in 0..count(s, h) {
        x := at(s, h, i)
        if expr {
            if !is_operand(s, x) { return false }
        } else if kind_of(s, x) != k {
            return false
        }
    }
    return true
}

is_stmts :: fn(s: *Store, h: u32) -> bool {
    if category(s, h) != .list { return false }
    for i in 0..count(s, h) {
        x := at(s, h, i)
        if category(s, x) != .stmt && kind_of(s, x) != .const_decl { return false }
    }
    return true
}

is_body :: fn(s: *Store, h: u32) -> bool { return kind_of(s, h) == .block || is_stmts(s, h) }

// ast.make(f), for a valid f: a new store node.
pub make :: fn(s: *Store, f: Fields) -> u32 {
    if f.v == .absent { return 0 }
    if f.v == .list { return list(s, []u32.{}) }
    n := ast.Node.{}
    c := f.x
    switch f.v {
    case .ident: return ident(s, f.s[0], 0)
    case .int_lit:
        n = ast.Node.{ kind = .int_lit, tok = new_tok(s, .int_lit, lex.add_int(&s.lx, s.a, c[0]), 0) }
    case .float_lit:
        b: vec.Vec(u8)
        defer vec.free(&b, s.a)
        for i in 0..len(f.s[0]) { vec.push(&b, s.a, f.s[0][i]) }
        n = ast.Node.{ kind = .float_lit, tok = new_tok(s, .float_lit, lex.add_float(&s.lx, s.a, vec.view(&b)), lex.XSTR) }
    case .char_lit: n = ast.Node.{ kind = .char_lit, tok = new_tok(s, .char_lit, cast(u32, c[0]), 0) }
    case .string_lit: n = ast.Node.{ kind = .string_lit, tok = str_tok(s, f.s[0]) }
    case .true_lit: n = ast.Node.{ kind = .true_lit, tok = new_tok(s, .kw_true, 0, 0) }
    case .false_lit: n = ast.Node.{ kind = .false_lit, tok = new_tok(s, .kw_false, 0, 0) }
    case .none_lit: n = ast.Node.{ kind = .none_lit, tok = new_tok(s, .kw_none, 0, 0) }
    case .value:
        n = ast.Node.{ kind = .value_ref, tok = str_tok(s, f.s[1]), a = cast(u32, c[2]), b = cast(u32, c[0]) }
    case .type_ref: n = ast.Node.{ kind = .type_ref, tok = new_tok(s, .ident, 0, 0), a = cast(u32, c[0]) }
    case .paren: n = un(s, .paren, .lparen, c[0])
    case .implicit_sel: n = ast.Node.{ kind = .implicit_sel, tok = new_tok(s, .dot, 0, 0), a = name_tok(s, c[0]) }
    case .composite:
        n = ast.Node.{ kind = .composite, tok = new_tok(s, .dotbrace, 0, 0), a = own(s, cast(u32, c[0])), b = own_list(s, cast(u32, c[1])) }
    case .field_init: n = ast.Node.{ kind = .field_init, tok = name_tok(s, c[0]), a = own(s, cast(u32, c[1])) }
    case .dollar: n = ast.Node.{ kind = .dollar, tok = new_tok(s, .dollar, 0, 0), a = name_tok(s, c[0]) }
    case .unary:
        k := UN_TOKS[cast(int, c[0])]
        n = ast.Node.{ kind = .unary, op = k, tok = new_tok(s, k, 0, 0), a = own(s, cast(u32, c[1])) }
    case .binary:
        k := BIN_TOKS[cast(int, c[0])]
        n = ast.Node.{ kind = .binary, op = k, tok = new_tok(s, k, 0, 0), a = own(s, cast(u32, c[1])), b = own(s, cast(u32, c[2])) }
    case .call:
        n = ast.Node.{ kind = .call, tok = new_tok(s, .lparen, 0, 0), a = own(s, cast(u32, c[0])), b = own_list(s, cast(u32, c[1])) }
    case .spread: n = un(s, .spread, .dotdot, c[0])
    case .index:
        n = ast.Node.{ kind = .index, tok = new_tok(s, .lbrack, 0, 0), a = own(s, cast(u32, c[0])), b = own(s, cast(u32, c[1])) }
    case .slice:
        n = ast.Node.{ kind = .slice_expr, tok = new_tok(s, .lbrack, 0, 0), a = own(s, cast(u32, c[0])), b = own(s, cast(u32, c[1])),
            c = own(s, cast(u32, c[2])) }
    case .select: n = ast.Node.{ kind = .select, tok = name_tok(s, c[1]), a = own(s, cast(u32, c[0])) }
    case .deref: n = un(s, .deref, .dotstar, c[0])
    case .fn_expr: return make_fn(s, f)
    case .ptr_type: n = un(s, .ptr_type, .star, c[0])
    case .opt_type: n = un(s, .opt_type, .question, c[0])
    case .slice_type: n = un(s, .slice_type, .lbrack, c[0])
    case .array_type:
        ln := own(s, cast(u32, c[0]))
        if ln == 0 { ln = own(s, ident(s, "_", 0)) }
        n = ast.Node.{ kind = .array_type, tok = new_tok(s, .lbrack, 0, 0), a = ln, b = own(s, cast(u32, c[1])) }
    case .struct_type: n = ast.Node.{ kind = .struct_type, tok = new_tok(s, .kw_struct, 0, 0), a = own_list(s, cast(u32, c[0])) }
    case .enum_type:
        n = ast.Node.{ kind = .enum_type, tok = new_tok(s, .kw_enum, 0, 0), a = own(s, cast(u32, c[0])), b = own_list(s, cast(u32, c[1])) }
    case .union_type: n = ast.Node.{ kind = .union_type, tok = new_tok(s, .kw_union, 0, 0), a = own_list(s, cast(u32, c[0])) }
    case .distinct_type: n = un(s, .distinct_type, .kw_distinct, c[0])
    case .import_expr: n = ast.Node.{ kind = .import_expr, tok = new_tok(s, .kw_import, 0, 0), a = str_tok(s, f.s[0]) }
    case .error_expr: n = ast.Node.{ kind = .error_expr, tok = new_tok(s, .kw_error, 0, 0), a = str_tok(s, f.s[0]) }
    case .run: n = un(s, .run, .d_run, c[0])
    case .system: n = ast.Node.{ kind = .system, tok = new_tok(s, .d_system, 0, 0) }
    case .foreign: n = ast.Node.{ kind = .foreign, tok = new_tok(s, .d_foreign, 0, 0), a = str_tok(s, f.s[0]), b = own(s, cast(u32, c[1])) }
    case .export_expr:
        n = ast.Node.{ kind = .export_expr, tok = new_tok(s, .d_export, 0, 0), a = str_tok(s, f.s[0]), b = own(s, cast(u32, c[1])) }
    case .insert: n = un(s, .insert, .d_insert, c[0])
    case .macro_call:
        p := cast(u32, c[0])
        path := own(s, at(s, p, 0))
        for i in 1..count(s, p) { path = snode(s, ast.Node.{ kind = .select, tok = name_tok(s, cast(u64, at(s, p, i))), a = path }) }
        n = ast.Node.{ kind = .macro_call, tok = new_tok(s, .at, 0, 0), a = path, b = own_list(s, cast(u32, c[1])), c = body(s, cast(u32, c[2])) }
    case .block: return new_ent(s, Ent.{ tree = -1, idx = body(s, cast(u32, c[0])) })
    case .if_stmt, .while_stmt:
        cond := own(s, cast(u32, c[1]))
        if c[0] != 0 { cond = snode(s, ast.Node.{ kind = .cond_bind, tok = name_tok(s, c[0]), a = cond }) }
        if f.v == .if_stmt {
            els := cast(u32, c[3])
            e: u32 = 0
            if kind_of(s, els) == .if_stmt { e = own(s, els) } else { e = body(s, els) }
            n = ast.Node.{ kind = .if_stmt, tok = new_tok(s, .kw_if, 0, 0), a = cond, b = body(s, cast(u32, c[2])), c = e }
        } else {
            n = ast.Node.{ kind = .while_stmt, tok = new_tok(s, .kw_while, 0, 0), a = cond, b = body(s, cast(u32, c[2])) }
        }
    case .for_stmt:
        fl: u16 = 0
        if c[0] != 0 { fl = ast.REF }
        hd := snode(s, ast.Node.{ kind = .for_head, flags = fl, tok = name_tok(s, c[1]), a = name_tok(s, c[2]), b = own(s, cast(u32, c[3])),
            c = own(s, cast(u32, c[4])) })
        n = ast.Node.{ kind = .for_stmt, tok = new_tok(s, .kw_for, 0, 0), a = hd, b = body(s, cast(u32, c[5])) }
    case .switch_stmt:
        n = ast.Node.{ kind = .switch_stmt, tok = new_tok(s, .kw_switch, 0, 0), a = own(s, cast(u32, c[0])), b = own_list(s, cast(u32, c[1])) }
    case .return_stmt: n = ast.Node.{ kind = .return_stmt, tok = new_tok(s, .kw_return, 0, 0), a = own_list(s, cast(u32, c[0])) }
    case .break_stmt: n = ast.Node.{ kind = .break_stmt, tok = new_tok(s, .kw_break, 0, 0), a = name_tok(s, c[0]) }
    case .continue_stmt: n = ast.Node.{ kind = .continue_stmt, tok = new_tok(s, .kw_continue, 0, 0), a = name_tok(s, c[0]) }
    case .labeled: n = ast.Node.{ kind = .labeled, tok = name_tok(s, c[0]), a = own(s, cast(u32, c[1])) }
    case .defer_stmt: n = un(s, .defer_stmt, .kw_defer, c[0])
    case .unsafe_block: n = ast.Node.{ kind = .unsafe_block, tok = new_tok(s, .kw_unsafe, 0, 0), a = body(s, cast(u32, c[0])) }
    case .unchecked: n = ast.Node.{ kind = .unchecked, tok = new_tok(s, .d_unchecked, 0, 0), a = body(s, cast(u32, c[0])) }
    case .assert_stmt:
        fl: u16 = 0
        k := Tok.kw_assert
        if c[0] != 0 {
            fl = ast.AUDIT
            k = .kw_audit
        }
        msg: u32 = 0
        if c[2] != 0 { msg = nd(tree(s, -1), own(s, cast(u32, c[2]))).tok }
        n = ast.Node.{ kind = .assert_stmt, flags = fl, tok = new_tok(s, k, 0, 0), a = own(s, cast(u32, c[1])), b = msg,
            c = own_list(s, cast(u32, c[3])) }
    case .expr_stmt:
        a := own(s, cast(u32, c[0]))
        n = ast.Node.{ kind = .expr_stmt, tok = s.tree.nodes.items[a].tok, a = a }
    case .define, .assign:
        k := ast.Kind.define
        t := Tok.define
        if f.v == .assign {
            k = .assign
            t = .assign
        }
        n = ast.Node.{ kind = k, tok = new_tok(s, t, 0, 0), a = own_list(s, cast(u32, c[0])), b = own_list(s, cast(u32, c[1])) }
    case .op_assign:
        k := ASSIGN_TOKS[cast(int, c[0])]
        n = ast.Node.{ kind = .op_assign, op = k, tok = new_tok(s, k, 0, 0), a = own(s, cast(u32, c[1])), b = own(s, cast(u32, c[2])) }
    case .var_decl: n = ast.Node.{ kind = .var_decl, tok = name_tok(s, c[0]), a = own(s, cast(u32, c[1])), b = own(s, cast(u32, c[2])) }
    case .const_decl:
        fl: u16 = 0
        if c[0] != 0 { fl = ast.PUB }
        n = ast.Node.{ kind = .const_decl, flags = fl, tok = name_tok(s, c[2]), a = own(s, cast(u32, c[3])), b = own(s, cast(u32, c[4])),
            c = own_list(s, cast(u32, c[1])) }
    case .test_decl:
        fl: u16 = 0
        if c[1] != 0 { fl = ast.PARENS }
        n = ast.Node.{ kind = .test_decl, flags = fl, tok = str_tok(s, f.s[0]), a = own(s, cast(u32, c[1])), b = body(s, cast(u32, c[2])) }
    case .case_clause:
        fl: u16 = 0
        k := Tok.kw_case
        lv: u32 = 0
        if c[0] != 0 {
            fl = ast.ELSE
            k = .kw_else
        } else {
            lv = own_list(s, cast(u32, c[1]))
        }
        n = ast.Node.{ kind = .case_clause, flags = fl, tok = new_tok(s, k, 0, 0), a = lv, b = stmts_list(s, cast(u32, c[2])) }
    case .param:
        fl: u16 = 0
        if c[0] != 0 { fl |= ast.DOLLAR }
        if c[1] != 0 { fl |= ast.VARIADIC }
        n = ast.Node.{ kind = .param, flags = fl, tok = name_tok(s, c[2]), a = own(s, cast(u32, c[3])) }
    case .result: n = ast.Node.{ kind = .result, tok = name_tok(s, c[0]), a = own(s, cast(u32, c[1])) }
    case .contract:
        fl: u16 = 0
        k := Tok.kw_requires
        if c[0] != 0 {
            fl |= ast.ENSURES
            k = .kw_ensures
        }
        if c[1] != 0 { fl |= ast.AUDIT }
        n = ast.Node.{ kind = .contract, flags = fl, tok = new_tok(s, k, 0, 0), a = own(s, cast(u32, c[2])) }
    case .field:
        fl: u16 = 0
        if c[0] != 0 { fl = ast.PUB }
        n = ast.Node.{ kind = .field, flags = fl, tok = name_tok(s, c[2]), a = own(s, cast(u32, c[3])), b = own_list(s, cast(u32, c[1])) }
    case .member, .variant:
        k := ast.Kind.member
        if f.v == .variant { k = .variant }
        n = ast.Node.{ kind = k, tok = name_tok(s, c[1]), a = own(s, cast(u32, c[2])), b = own_list(s, cast(u32, c[0])) }
    case .or_else:
        st := own(s, cast(u32, c[0]))
        if c[4] != 0 {
            // else return [.v]
            v := own(s, cast(u32, c[5]))
            from := s.stack.n
            if v != 0 { vec.push(&s.stack, s.a, v) }
            n = ast.Node.{ kind = .or_else, flags = ast.RETURN, tok = new_tok(s, .kw_return, 0, 0), a = st, c = slist(s, from) }
        } else {
            e := own(s, cast(u32, c[1]))
            d := own(s, cast(u32, c[2]))
            b := body(s, cast(u32, c[3]))
            from := s.stack.n
            if e != 0 { vec.push(&s.stack, s.a, e) }
            if d != 0 { vec.push(&s.stack, s.a, d) }
            n = ast.Node.{ kind = .or_else, tok = new_tok(s, .kw_else, 0, 0), a = st, b = b, c = slist(s, from) }
        }
    else:
        return 0
    }
    return new_ent(s, Ent.{ tree = -1, idx = snode(s, n) })
}

make_fn :: fn(s: *Store, f: Fields) -> u32 {
    c := f.x
    fl: u16 = 0
    if c[0] != 0 { fl |= ast.UNSAFE }
    if c[4] == 0 { fl |= ast.FN_TYPE }
    tok := new_tok(s, .kw_fn, 0, 0)
    first := cast(u32, s.tree.nodes.n)
    params := own_list(s, cast(u32, c[1]))
    rl := cast(u32, c[2])
    nr := count(s, rl)
    named := nr > 0 && decode(s, at(s, rl, 0)).x[0] != 0
    from := s.stack.n
    for i in 0..nr {
        r := at(s, rl, i)
        if named { vec.push(&s.stack, s.a, own(s, r)) } else { vec.push(&s.stack, s.a, own(s, cast(u32, decode(s, r).x[1]))) }
    }
    res := slist(s, from)
    if named { fl |= ast.RESULTS_NAMED | ast.RESULTS_PAREN } else if nr != 1 { fl |= ast.RESULTS_PAREN }
    contracts := own_list(s, cast(u32, c[3]))
    bd := body(s, cast(u32, c[4]))
    rec := ast.make_record(&s.tree, s.a, contracts, bd, first)
    return new_ent(s, Ent.{ tree = -1, idx = snode(s, ast.Node.{ kind = .fn_expr, flags = fl, tok = tok, a = params, b = res, c = rec }) })
}

un :: fn(s: *Store, k: Kind, t: Tok, x: u64) -> ast.Node {
    return ast.Node.{ kind = k, tok = new_tok(s, t, 0, 0), a = own(s, cast(u32, x)) }
}

new_tok :: fn(s: *Store, k: Tok, aux: u32, flags: u8) -> u32 {
    return stok(s, lex.Token.{ kind = k, aux = aux, flags = flags }, TokInfo.{ file = -1 })
}

str_tok :: fn(s: *Store, v: string) -> u32 {
    return stok(s, lex.Token.{ kind = .string_lit, flags = lex.XSTR, aux = lex.add_string(&s.lx, s.a, v) }, TokInfo.{ file = -1 })
}

// The token of ident handle x (0: absent).
name_tok :: fn(s: *Store, x: u64) -> u32 {
    if x == 0 { return 0 }
    return snode_of(s, own(s, cast(u32, x))).tok
}

// A block node of body h (a block, or a list of statements; absent: 0).
body :: fn(s: *Store, h: u32) -> u32 {
    if h == 0 { return 0 }
    if kind_of(s, h) == .block { return own(s, h) }
    return snode(s, ast.Node.{ kind = .block, tok = new_tok(s, .lbrace, 0, 0), a = own_list(s, h), b = new_tok(s, .rbrace, 0, 0) })
}

// The statements of body h as a store list.
stmts_list :: fn(s: *Store, h: u32) -> u32 {
    if kind_of(s, h) == .block { return snode_of(s, own(s, h)).a }
    return own_list(s, h)
}

// ---- equal and children ----------------------------------------------------------------------------

// ast.equal(a, b): the same structure and names (not contexts, positions).
pub equal :: fn(s: *Store, a: u32, b: u32) -> bool {
    if a == 0 || b == 0 { return a == b }
    ea := s.ents.items[a]
    eb := s.ents.items[b]
    if ea.list != eb.list { return false }
    if ea.list {
        n := count(s, a)
        if n != count(s, b) { return false }
        for i in 0..n {
            if !equal(s, at(s, a, i), at(s, b, i)) { return false }
        }
        return true
    }
    fa := decode(s, a)
    fb := decode(s, b)
    if fa.v != fb.v { return false }
    r := roles(fa.v)
    for i in 0..len(r) {
        switch r[i] {
        case 's':
            if fa.s[i] != fb.s[i] { return false }
        case 'f', 'k', 'u', 'r', 't', 'c':
            if fa.x[i] != fb.x[i] { return false }
        case 'v':
        else:
            if !equal(s, cast(u32, fa.x[i]), cast(u32, fb.x[i])) { return false }
        }
    }
    return true
}

// ast.children(h): every non-absent child, in order.
pub children :: fn(s: *Store, h: u32) -> u32 {
    if h == 0 { return list(s, []u32.{}) }
    if s.ents.items[h].list {
        one := [1]u32.{ h }
        return list(s, one[..])
    }
    f := decode(s, h)
    r := roles(f.v)
    items: vec.Vec(u32)
    defer vec.free(&items, s.a)
    for i in 0..len(r) {
        switch r[i] {
        case 's', 'f', 'k', 'u', 'r', 't', 'c', 'v':
        else:
            if f.x[i] != 0 { vec.push(&items, s.a, cast(u32, f.x[i])) }
        }
    }
    return list(s, vec.view(&items))
}

// ---- parsing (ast.parse_expr, ast.parse_list) ----------------------------------------------------

// Parses text as an Expr or a QuoteList: the code (identifiers with
// use-site context), or 0 and the offset and message of the syntax error.
pub parse_text :: fn(s: *Store, text: string, is_list: bool, ma: *Allocator) -> (u32, int, string) {
    start(s)
    b := vec.make(u8, s.a, len(text))
    defer vec.free_slice(s.a, b)
    for i in 0..len(text) { b[i] = text[i] }
    lx := lex.lex(b, s.names, s.a)
    defer lex.release(&lx, s.a)
    if lx.err_code != 0 { return 0, lx.err_off, lx.err_msg }
    p := parse.parse_code(&lx, s.names, is_list, s.a, ma)
    defer parse.release(&p, s.a)
    if p.err_code != 0 { return 0, p.err_off, p.err_msg }
    tr := Tr.{ t = &p.tree, lx = &lx, file = -2, src = b }
    if is_list {
        from := s.stack.n
        for i in 0..ast.list_len(tr.t, p.tree.root) { vec.push(&s.stack, s.a, ast.list_at(tr.t, p.tree.root, i)) }
        for i in from..s.stack.n { s.stack.items[i] = copy_parsed(s, tr, s.stack.items[i]) }
        return new_ent(s, Ent.{ tree = -1, list = true, idx = slist(s, from) }), 0, ""
    }
    return new_ent(s, Ent.{ tree = -1, idx = copy_parsed(s, tr, p.tree.root) }), 0, ""
}

// ---- the std/ast primitives --------------------------------------------------------------------

// The std/ast functions implemented by the compiler, by name; the index is
// the operation (ir.Intrin.code's sub-operation).  QUOTE evaluates a quote.
pub OPS :: [23]string.{
    "", "node", "make", "valid", "category", "equal", "children", "count", "at", "list", "push", "concat",
    "is_name", "ident", "fresh", "value", "source", "format", "cat", "parse", "with_pos", "decl_of", "doc",
}
pub OP_NODE : u32 : 1
pub OP_MAKE : u32 : 2
pub OP_VALID : u32 : 3
pub OP_CATEGORY : u32 : 4
pub OP_EQUAL : u32 : 5
pub OP_CHILDREN : u32 : 6
pub OP_COUNT : u32 : 7
pub OP_AT : u32 : 8
pub OP_LIST : u32 : 9
pub OP_PUSH : u32 : 10
pub OP_CONCAT : u32 : 11
pub OP_IS_NAME : u32 : 12
pub OP_IDENT : u32 : 13
pub OP_FRESH : u32 : 14
pub OP_VALUE : u32 : 15
pub OP_SOURCE : u32 : 16
pub OP_FORMAT : u32 : 17
pub OP_CAT : u32 : 18
pub OP_PARSE : u32 : 19
pub OP_WITH_POS : u32 : 20
pub OP_DECL_OF : u32 : 21
pub OP_DOC : u32 : 22
pub QUOTE : u32 : 23
pub FAIL  : u32 : 24     // records a macro's failure (macro.fail.report)
pub OP_TAG : u32 : 25    // the tag queries (type_tag …: an operand says which), at their call sites

// The std/lint functions implemented by the compiler (spec §18.11), by
// name; the operation is LINT_OP + the index.  They are answered by the
// checker (interp.ValueHook.lint).
pub LINT_OPS :: [15]string.{
    "", "items", "item", "path", "expansion", "expr_type", "denoted", "target_of", "callee", "is_builtin_call",
    "module_of", "is_pure", "position", "emit", "heap",
}
pub LINT_OP : u32 : 64
pub L_ITEMS : u32 : 65
pub L_ITEM : u32 : 66
pub L_PATH : u32 : 67
pub L_EXPANSION : u32 : 68
pub L_EXPR_TYPE : u32 : 69
pub L_DENOTED : u32 : 70
pub L_TARGET : u32 : 71
pub L_CALLEE : u32 : 72
pub L_BUILTIN : u32 : 73
pub L_MODULE_OF : u32 : 74
pub L_PURE : u32 : 75
pub L_POSITION : u32 : 76
pub L_EMIT : u32 : 77
pub L_HEAP : u32 : 78

// The operation of std/ast function name (0: not one).
pub op_of :: fn(name: string) -> u32 {
    for i in 1..len(OPS) {
        if OPS[i] == name { return cast(u32, i) }
    }
    return 0
}

// The operation of std/lint function name (0: not one).
pub lint_op_of :: fn(name: string) -> u32 {
    for i in 1..len(LINT_OPS) {
        if LINT_OPS[i] == name { return LINT_OP + cast(u32, i) }
    }
    return 0
}

// The tree of file f of prog (for walks that need no store).
pub file_tree :: fn(prog: *load.Program, f: int) -> Tr {
    fl := &prog.files.items[f]
    return Tr.{ t = &fl.parsed.tree, lx = &fl.lexed, file = f, src = fl.src.bytes }
}

// The position of code h (file -1: none).
pub position :: fn(s: *Store, h: u32) -> Pos { return first_pos(s, h) }

// A string owned by the store (a copy of b).
pub own_string :: fn(s: *Store, b: string) -> string {
    x, err := str.clone(s.a, b)
    if err != ok { x = "" }
    vec.push(&s.strs, s.a, x)
    return x
}

// a followed by b (owned by the store; the helper of ast.join).
pub cat :: fn(s: *Store, a: string, b: string) -> string {
    bd := str.builder(s.a)
    _ = str.append(&bd, a)
    _ = str.append(&bd, b)
    x := str.finish(&bd)
    vec.push(&s.strs, s.a, x)
    return x
}

// The code of a value (ast.value): a type_ref, a string_lit or a value
// node.
pub value_code :: fn(s: *Store, v: UVal) -> u32 {
    start(s)
    n := ast.Node.{}
    switch v.kind {
    case U_TYPE: n = ast.Node.{ kind = .type_ref, tok = new_tok(s, .ident, 0, 0), a = v.h }
    case U_STRING: n = ast.Node.{ kind = .string_lit, tok = str_tok(s, v.s) }
    case U_VALUE: n = ast.Node.{ kind = .value_ref, tok = str_tok(s, v.s), a = v.h, b = v.ty }
    else: return v.h
    }
    return new_ent(s, Ent.{ tree = -1, idx = snode(s, n) })
}

// ---- doc comments (lex.comment.doc) --------------------------------------------------------------

// The doc comment of code h if it is a view of a module-scope constant
// declaration, field, member or variant of program text (ast.doc).
pub doc :: fn(s: *Store, h: u32) -> ?string {
    if h == 0 { return none }
    e := s.ents.items[h]
    if e.list || e.tree < 0 { return none }
    tr := tree(s, e.tree)
    n := nd(tr, e.idx)
    tags: u32 = 0
    switch n.kind {
    case .const_decl: tags = n.c
    case .field, .member, .variant: tags = n.b
    else: return none
    }
    // the item's first token, or the first `#tag` before it
    t := ast.first_token(tr.t, e.idx)
    if tags != 0 && ast.list_len(tr.t, tags) > 0 {
        tt := ast.first_token(tr.t, ast.list_at(tr.t, tags, 0)) - 1
        if tt < t { t = tt }
    }
    if tk(tr, t).flags & lex.SYNTH != 0 { return none }
    src := tr.src
    ls := cast(int, tk(tr, t).pos)
    while ls > 0 && src[ls - 1] != '\n' { ls -= 1 }
    // the comment lines above, bottom up: (start, end) of each text
    spans: vec.Vec(int)
    defer vec.free(&spans, s.a)
    e2 := ls - 1
    while e2 >= 0 {
        b := e2
        while b > 0 && src[b - 1] != '\n' { b -= 1 }
        j := b
        while j < e2 && (src[j] == ' ' || src[j] == '\t') { j += 1 }
        if j + 1 >= e2 + 1 || src[j] != '/' || src[j + 1] != '/' { break }
        k := j + 2
        if k < e2 && src[k] == ' ' { k += 1 }
        vec.push(&spans, s.a, k)
        vec.push(&spans, s.a, e2)
        e2 = b - 1
    }
    if spans.n == 0 { return none }
    bd := str.builder(s.a)
    i := spans.n - 2
    while i >= 0 {
        x, err := str.from_bytes(s.a, src[spans.items[i]..spans.items[i + 1]])
        if err == ok {
            _ = str.append(&bd, x)
            str.free(s.a, x)
        }
        if i > 0 { _ = str.append(&bd, "\n") }
        i -= 2
    }
    r := str.finish(&bd)
    vec.push(&s.strs, s.a, r)
    return r
}
