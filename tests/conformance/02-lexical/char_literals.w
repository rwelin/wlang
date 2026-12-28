// rules: lex.char.one lex.string.value expr.untyped.char
// kind: run
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := 'a'
    e := 'é'
    euro := '€'
    nl := '\n'
    q := '\''
    z := '\0'
    x := '\x41'
    u := '\u{1F600}'
    _ = fmt.print(sys.stdout, "% % % % % % % %\n", cast(u32, a), cast(u32, e), cast(u32, euro), cast(u32, nl), cast(u32, q), cast(u32, z), x, cast(u32, u))
    b : u8 = 'z'
    _ = fmt.print(sys.stdout, "% %\n", b, u)
    return 0
}
