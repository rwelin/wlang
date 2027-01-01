// rules: entry.main.sig entry.main.run
// kind: run
// `main` may be a constant naming a function of main's type; the program
// runs that function.
io :: import "std/io"
real_main :: fn(sys: *System) -> int {
    _ = io.write_str(sys.stdout, "real_main\n")
    return 3
}
main :: real_main
