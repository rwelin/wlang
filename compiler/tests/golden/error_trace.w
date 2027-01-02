// A trap while an error is handled: the report ends with its trace
// (trap.report.backtrace, spec §10.4), in a test too. An event-free
// handler (`if err != ok { assert(false) }`) holds nothing.
fs :: import "std/fs"

load :: fn(sys: *System) -> ([]u8, Error(fs.Detail)) {
    return fs.read_all(sys.fs, sys.alloc, "missing.ini")
}

main :: fn(sys: *System) -> int {
    data := load(sys) else { panic("no configuration") }
    _ = data
    return 0
}

test "a failing check while an error is handled" (sys: *System) {
    _ = load(sys) else { panic("cannot load") }
}
