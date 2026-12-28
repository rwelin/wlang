// rules: err.id.order err.model.value
// kind: run
// ids are numbered from 1 in byte-wise order of canonical names; every
// program includes the errors of std/core, so only the relative order of
// these is fixed. The id is read through the 32-bit representation.
fmt :: import "std/fmt"
raw :: import "std/raw"
Zed :: error "z"
Alpha :: error "a"
Beta :: error "b"
id :: fn(e: Error) -> u32 {
    x := e
    unsafe { return raw.load(u32, raw.block_of(&x).addr) }
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % % %\n", id(Alpha) < id(Beta), id(Beta) < id(Zed), id(Alpha) != 0, id(ok), size_of(Error))
    return 0
}
