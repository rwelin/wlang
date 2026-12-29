// Tests of the parser (spec §3): the trees of small programs, as
// s-expressions (ast.dump), and syntax error locations.
mem    :: import "std/mem"

// A copy of s as bytes (free with mem.free_slice).
to_bytes :: fn(a: *Allocator, s: string) -> []u8 {
    b, err := str.to_bytes(a, s)
    if err != ok { panic("out of memory") }
    return b
}

// The dump of src, or "error E0nnn at OFF".
tree_of :: fn(a: *Allocator, src: string) -> string {
    ar := mem.arena(a, 4096)
    ma := mem.arena_allocator(&ar)
    defer mem.arena_release(&ar)
    names := intern.init(a)
    defer intern.release(&names)
    bs := to_bytes(a, src)
    defer mem.free_slice(a, bs)
    lx := lex.lex(bs, &names, a)
    defer lex.release(&lx, a)
    b := str.builder(a)
    if lx.err_code != 0 {
        _ = str.append(&b, "lex error")
        return str.finish(&b)
    }
    pr := parse(&lx, &names, a, &ma)
    defer release(&pr, a)
    if pr.err_code != 0 {
        _ = str.append(&b, "error E0")
        _ = str.append_int(&b, cast(i64, pr.err_code))
        _ = str.append(&b, " at ")
        _ = str.append_int(&b, cast(i64, pr.err_off))
        return str.finish(&b)
    }
    ast.dump(&pr.tree, &lx, &names, &b)
    return str.finish(&b)
}

// Panics (failing the test) unless src parses to want.
check_tree :: fn(a: *Allocator, src: string, want: string) {
    got := tree_of(a, src)
    if got != want { panic("parse of `%`:\n  got:  %\n  want: %", src, got, want) }
    str.free(a, got)
}

test "precedence and associativity" (sys: *System) {
    a := sys.alloc
    check_tree(a, "x :: a + b * c", "(const x _ (binary + a (binary * b c)))\n")
    check_tree(a, "x :: a - b - c", "(const x _ (binary - (binary - a b) c))\n")
    check_tree(a, "x :: a || b && c == d", "(const x _ (binary || a (binary && b (binary == c d))))\n")
    check_tree(a, "x :: -a.b[1].*", "(const x _ (unary - (deref (index (select a b) 1))))\n")
}

test "declarations" (sys: *System) {
    a := sys.alloc
    check_tree(a, "pub x : u8 : 1", "(const pub x u8 1)\n")
    check_tree(a, "f :: fn() { x := 1; y : u8 = 2 }",
        "(const f _ (fn [] [] [] (block [(define [x] [1]) (var y u8 2)])))\n")
    check_tree(a, "x : int", "error E0221 at 0")
    check_tree(a, "T :: struct { pub a: int; b: ?*T }",
        "(const T _ (struct [(field pub a int) (field b (opt (ptr T)))]))\n")
}

test "functions and type context" (sys: *System) {
    a := sys.alloc
    check_tree(a, "f :: fn(x: int) -> int { return x }",
        "(const f _ (fn [(param x int)] [int] [] (block [(return [x])])))\n")
    // in a type context, `fn(...)` is a function type, not a literal
    check_tree(a, "F :: []fn(x: int)",
        "(const F _ (slice (fn type [(param x int)] [] [] _)))\n")
}

test "statements" (sys: *System) {
    a := sys.alloc
    check_tree(a, "f :: fn() { x, y = y, x; i += 1; if v := g() { h() } }",
        "(const f _ (fn [] [] [] (block [(assign [x y] [y x]) (op_assign += i 1) (if (bind v (call g [])) (block [(expr (call h []))]) _)])))\n")
    // `.{` is one token, so a composite literal needs no parentheses in a header
    check_tree(a, "f :: fn() { for x in T.{} {} }",
        "(const f _ (fn [] [] [] (block [(for (head x _ (lit T []) _) (block []))])))\n")
    // a named element's name must be an identifier
    check_tree(a, "x :: T.{a.b = 1}", "error E0217 at 8")
    // comparison operators do not chain
    check_tree(a, "x :: a < b < c", "error E0201 at 11")
    // an expression statement must be a call
    check_tree(a, "f :: fn() { x + 1 }", "error E0210 at 12")
}
