pub BadDigit :: error "not a decimal digit"
pub Detail   :: struct { pub offset: int }
pub TooShort :: error "too short"
pub LengthDetail :: struct { pub need: int }

check_digits :: fn(s: string) -> Error(Detail) {
    for c, i in s {
        if c < '0' || c > '9' { return BadDigit, .{ offset = i } }
    }
    return ok
}

check_length :: fn(s: string, n: int) -> Error(LengthDetail) {
    if len(s) < n { return TooShort, .{ need = n } }
    return ok
}

// Forwarding a call: the detail types are the same, so the detail goes along.
check_pin :: fn(s: string) -> Error(Detail) {
    return check_digits(s)
}

// Here they differ, and forwarding would lose check_length's detail.
check_code :: fn(s: string) -> Error(Detail) {
    return check_length(s, 6)
}
