// rules: syn.tag.target syn.case.end decl.tag.form
// kind: check
// flags: --lib
// Tags may precede the case clauses of a switch, on their own lines or
// with ';', and end the statements of the clause before them.
Mark :: struct { n: int }
f :: fn(x: int) -> int {
    switch x {
    #tag Mark.{ n = 1 }
    case 1: return 1
    case 2:
        y := x * 2
        if y > 3 { return y }
    #tag Mark.{ n = 2 }
    #tag 3
    else: return 0
    }
    return -1
}
g :: fn(x: int) -> int {
    switch x { case 1: return 1; #tag Mark.{}; else: return 0 }
}
