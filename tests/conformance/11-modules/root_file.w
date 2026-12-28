// rules: mod.root.file mod.path.canonical mod.package
// kind: run
// only this file is the root module: other.w next to it is not part of
// it (it would not compile), but the subdirectory sub is importable
fmt :: import "std/fmt"
sub :: import "sub"
T :: struct {}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % %\n", type_name(T), type_name(sub.S), type_name(fmt.Writer))
    return 0
}
