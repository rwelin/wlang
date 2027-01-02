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
