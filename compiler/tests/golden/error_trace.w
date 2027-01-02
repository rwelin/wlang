// A trap while an error is handled: the report ends with its trace
// (trap.report.backtrace, spec §10.4), in a test too. An event-free
// handler (`if err != ok { assert(false) }`) holds nothing.
Missing :: error "missing"

find :: fn(key: string) -> (int, Error) {
    if key != "" { return _, Missing }
    return 0, ok
}

load :: fn() -> (int, Error) { return find("port") }

main :: fn(sys: *System) -> int {
    port := load() else { panic("no configuration") }
    return port
}

test "a failing check while an error is handled" (sys: *System) {
    _ = load() else { panic("cannot load") }
}
