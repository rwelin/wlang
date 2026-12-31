// rules: ct.build.option instr.flag.instrument
// kind: run
// flags: --instrument=zones --trace-out=trace.json
// build_option("instrument") is the --instrument setting.
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "instrument %\n", build_option("instrument"))
    return 0
}
