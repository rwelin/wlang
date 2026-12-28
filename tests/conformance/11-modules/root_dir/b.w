main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "% %\n", type_name(inner.Thing), inner.name())
    return 0
}
