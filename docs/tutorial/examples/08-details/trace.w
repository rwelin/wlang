errors :: import "std/errors"
fs     :: import "std/fs"
io     :: import "std/io"

Unreadable :: error "cannot read the settings"

read_settings :: fn(sys: *System, path: string) -> (string, Error(fs.Detail)) {
    return fs.read_text(sys.fs, sys.alloc, path)
}

load :: fn(sys: *System) -> (string, Error) {
    text := read_settings(sys, "settings.ini") else return
    return text, ok
}

// a fallback that fails too: a new error while the first is handled
load_or_default :: fn(sys: *System) -> (string, Error) {
    text := load(sys) else {
        t := read_settings(sys, "default.ini") else { return _, Unreadable }
        return t, ok
    }
    return text, ok
}

main :: fn(sys: *System) -> int {
    _, err := load(sys)
    if err != ok {
        _ = io.write_str(sys.stdout, "load failed:\n")
        _ = errors.write_trace(sys.stdout)      // the error being handled
    }
    _ = load_or_default(sys) else {
        _ = io.write_str(sys.stdout, "load_or_default failed:\n")
        _ = errors.write_trace(sys.stdout)
        return 1
    }
    return 0
}
