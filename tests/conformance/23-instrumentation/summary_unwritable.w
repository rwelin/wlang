// rules: instr.out.unobservable entry.main.exit_flush
// kind: run
// flags: --instrument=zones --profile-summary=no/such/dir/summary.txt
// stderr: ignore
// failing to write the summary does not change the exit status
fmt :: import "std/fmt"
prof :: import "std/prof"
main :: fn(sys: *System) -> int {
    @prof.zone("z") { _ = fmt.print(sys.stdout, "done\n") }
    return 3
}
