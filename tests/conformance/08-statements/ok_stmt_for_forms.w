// rules: stmt.for.forms conf.impl.accept
// kind: check
// flags: --lib
f :: fn(a: [3]u8, s: []int, str: string, p: *[2]int) -> int {
    t := 0
    for i in 0..10 { t += i }
    for x, i in s { t += x + i }
    for b in a { t += cast(int, b) }
    for c, i in str { _ = c; t += i }
    for x in p { t += x }
    arr := [2]int.{1, 2}
    for &e in arr { e.* += 1 }
    for &e, i in s { e.* = i }
    lo : u8 = 0
    for i in lo..10 { _ = i }
    for _, i in s { t += i }
    return t
}
