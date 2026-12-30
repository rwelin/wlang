// The examples of std/unicode, shown in its reference (std/STYLE.md §11).
unicode :: import "std/unicode"
str     :: import "std/str"

test "example: unicode" {
    assert(unicode.is_letter('λ') && unicode.is_digit('\u{663}') && unicode.is_space('\u{3000}'))
    assert(unicode.to_upper('é') == 'É' && unicode.to_lower('Σ') == 'σ')
}

test "example: unicode.is_id_start" {
    // the identifiers of a language with "_": [_ XID_Start] XID_Continue*
    name := "größe_2"
    i := 0
    ok_ := true
    while i < len(name) {
        r, size := str.decode(name, i)
        if i == 0 { ok_ = r == '_' || unicode.is_id_start(r) } else if !unicode.is_id_continue(r) { ok_ = false }
        i += size
    }
    assert(ok_)
}
