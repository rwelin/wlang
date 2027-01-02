errors :: import "std/errors"
io     :: import "std/io"

NoSetting  :: error "no such setting"
Unreadable :: error "cannot read the settings"

find :: fn(settings: []string, key: string) -> (int, Error) {
    for i in 0..len(settings) {
        if settings[i] == key { return i, ok }
    }
    return _, NoSetting
}

port :: fn(settings: []string) -> (int, Error) {
    return find(settings, "port")
}

load :: fn(settings: []string) -> (int, Error) {
    i := port(settings) else return
    return i, ok
}

// a fallback that fails too: a new error while the first is handled
load_or_default :: fn(settings: []string, defaults: []string) -> (int, Error) {
    i := load(settings) else {
        j := port(defaults) else { return _, Unreadable }
        return j, ok
    }
    return i, ok
}

main :: fn(sys: *System) -> int {
    settings := [2]string.{ "host", "name" }
    _, err := load(settings[..])
    if err != ok {
        _ = io.write_str(sys.stdout, "load failed:\n")
        _ = errors.write_trace(sys.stdout)      // the error being handled
    }
    _ = load_or_default(settings[..], settings[..]) else {
        _ = io.write_str(sys.stdout, "load_or_default failed:\n")
        _ = errors.write_trace(sys.stdout)
        return 1
    }
    return 0
}
