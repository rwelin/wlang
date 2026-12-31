// the same import as a.w: each file names what it uses (decl.unique.import)
fmt :: import "std/fmt"
b :: fn(sys: *System) {
    _ = fmt.print(sys.stdout, "b\n")
}
