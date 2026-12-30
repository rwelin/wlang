config :: fn(sys: *System) -> int { return len(sys.args) }

N :: #run config(#system)

main :: fn(sys: *System) -> int { return N }
