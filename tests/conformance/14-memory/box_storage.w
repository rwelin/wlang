// rules: mem.box.storage mem.box.def
// kind: run
// one storage per boxed local for the whole invocation: references taken
// in different iterations refer to the same variable
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    ps : [3]?*int
    for i in 0..3 {
        x := i * 10
        ps[i] = &x
    }
    a := unwrap(ps[0])
    b := unwrap(ps[2])
    _ = fmt.print(sys.stdout, "% % %\n", a.*, b.*, a == b)
    return 0
}
