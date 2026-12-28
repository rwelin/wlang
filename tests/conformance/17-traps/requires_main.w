// rules: fn.requires.main trap.report.called_from
// kind: trap
main :: fn(sys: *System) -> int
    requires len(sys.args) > 5
{
    return 0
}
