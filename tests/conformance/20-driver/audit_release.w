// rules: build.mode.audit build.driver.flags assert.audit
// kind: run
// flags: --release
io :: import "std/io"
sorted :: fn(xs: []int) -> bool {
    for i in 1..len(xs) { if xs[i - 1] > xs[i] { return false } }
    return true
}
main :: fn(sys: *System) -> int {
    xs := [3]int.{ 3, 1, 2 }
    audit(sorted(xs[..]))
    _ = io.write_str(sys.stdout, "audits are off\n")
    return 0
}
