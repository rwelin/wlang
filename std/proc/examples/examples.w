// The examples of std/proc, shown in its reference (std/STYLE.md §11).
proc :: import "std/proc"

test "example: proc.env" (sys: *System) {
    shell := "sh"
    if s := proc.env(sys.process, "SHELL") { shell = s }
    assert(len(shell) > 0)
}
