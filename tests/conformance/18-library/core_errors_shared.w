// rules: core.errors.shared std.core.api err.decl.alias
// kind: run
// The shared errors of std/core, their messages, and their re-exports.
core :: import "std/core"
fmt :: import "std/fmt"
fs :: import "std/fs"
io :: import "std/io"
str :: import "std/str"

main :: fn(sys: *System) -> int {
    w := sys.stdout
    es := [10]Error.{ core.End, core.UnexpectedEof, core.InvalidData, core.LimitExceeded,
        core.ChecksumMismatch, core.Timeout, core.WouldBlock, core.ConnectionRefused,
        core.ConnectionReset, core.Closed }
    for e in es { _ = fmt.print(w, "%: %\n", error_name(e), error_message(e)) }
    _ = fmt.print(w, "% % % %\n", fs.NotFound == core.NotFound, fs.IsDirectory == core.IsDirectory,
        io.Unsupported == core.Unsupported, str.InvalidUtf8 == core.InvalidUtf8)
    return 0
}
