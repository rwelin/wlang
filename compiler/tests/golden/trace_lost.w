// A trap while an error is handled whose record is lost: 40 records
// pushed while it is held leave it below the 32 kept, so the report
// names no code (trap.report.backtrace, spec §10.4).
Missing :: error "missing"
Deep :: error "deep"

find :: fn() -> Error { return Missing }

deep :: fn(n: int) -> Error {
    if n == 0 { return Deep }
    return deep(n - 1)
}

main :: fn(sys: *System) -> int {
    e := find()
    if e != ok {
        _ = deep(40)
        panic("lost")
    }
    return 0
}

// A during record whose next record is lost: 31 records above it leave
// it the oldest kept, so no "while handling:" line follows it.
Other :: error "other"

again :: fn() -> Error {
    e := find()
    if e != ok { return Other }
    return ok
}

test "a during entry at the end of what is kept" (sys: *System) {
    e := again()
    if e != ok {
        _ = deep(30)
        panic("lost below")
    }
}
