// Absolute type ids and error ids (generic.any.ids, err.id.order). The
// program's modules are this root module, zz, std/core and the std modules
// they import; an implementation's runtime adds no ids. zz sorts after
// std/, so any type or error the runtime numbered would shift its ids.
fmt :: import "std/fmt"
raw :: import "std/raw"
str :: import "std/str"
zz  :: import "zz"
M :: struct { y: int }
id :: fn(e: Error) -> u32 {
    x := e
    unsafe { return raw.load(u32, raw.block_of(&x).addr) }
}
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% % % %\n", type_id(zz.Z), type_id(str.Builder), type_id(int), type_id(M))
    _ = fmt.print(sys.stdout, "%\n", id(zz.Late))
    return 0
}
