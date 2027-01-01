// std/prof: instrumentation as library macros (spec §18.12, §23.9).
//
// `@prof.zone("parse") { … }` records a zone around a block,
// `@prof.count("bytes", n)` adds to a counter, and
// `@prof.zoned("lex", fn(…) -> … { … })` is a function literal whose body
// is a zone. Under `--instrument=zones` the runtime pairs the events into
// zones and writes the trace and the summary (spec §23.6); with
// instrumentation off (the default) the macros expand to their block, or
// to nothing, so they cost nothing.
//
// Zones and counters are named by the keys of the static registries
// `Zone` and `Counter` (spec §13.11).
//
// Errors: `EmptyName`, `TooManyAmounts`, `NotLiteral` (failures of the
// macros).
ast :: import "std/ast"
raw :: import "std/raw"

// The static registry of zone names (spec §13.11).
pub Zone :: struct {}

// The static registry of counter names.
pub Counter :: struct {}

// The name of a zone or counter is "".
pub EmptyName :: error "an instrumentation name must not be empty"
// `@prof.count` has more than one amount.
pub TooManyAmounts :: error "prof.count takes at most one amount"
// The argument of `@prof.zoned` is not a function literal with a body.
pub NotLiteral :: error "prof.zoned needs a function literal with a body"

// ---- macros -------------------------------------------------------------------------------------

// Records the zone `name` around a block: `@prof.zone("parse") { … }`
// (spec instr.prof.zone). The zone ends on every path out of the block,
// after the block's defers.
//
// Errors: `EmptyName` if name is "".
pub zone :: fn(name: string, body: code) -> (code, Error(ast.Failure)) {
    if len(name) == 0 { return ast.absent(), EmptyName, ast.Failure.{} }
    return zone_block(name, body), ok
}

// Adds an amount (default 1) to the counter `name`: `@prof.count("calls")`,
// `@prof.count("bytes", len(b))` (spec instr.prof.count). The amount is an
// `int` and must be pure; it is evaluated only when instrumentation is on.
//
// Errors: `EmptyName` if name is ""; `TooManyAmounts` for more than one
// amount.
pub count :: fn(name: string, amount: ..code) -> (code, Error(ast.Failure)) {
    if len(name) == 0 { return ast.absent(), EmptyName, ast.Failure.{} }
    if len(amount) > 1 { return ast.absent(), TooManyAmounts, ast.Failure.{} }
    on := build_option("instrument") != "off"
    if len(amount) == 0 {
        if !on { return ast.absent(), ok }
        return #quote { record(.count, static_id(Counter, $(name)), now(), 1) }, ok
    }
    v := amount[0]
    // checked in every build, never evaluated: the type and purity of the amount
    check := #quote { if false { assert(is_amount($(v))) } }
    if !on { return check, ok }
    return ast.concat(check, #quote { record(.count, static_id(Counter, $(name)), now(), $(v)) }), ok
}

// The function literal f with its body enclosed in the zone `name`:
// `lex :: @prof.zoned("lex", fn(src: string) -> int { … })` (spec
// instr.prof.zoned). Its contracts stay outside the zone.
//
// Errors: `EmptyName` if name is ""; `NotLiteral` if f is not a function
// literal with a body.
pub zoned :: fn(name: string, f: code) -> (code, Error(ast.Failure)) {
    if len(name) == 0 { return ast.absent(), EmptyName, ast.Failure.{} }
    lit := ast.node(f).fn_expr
    if lit == none || !ast.present(unwrap(lit).body) { return ast.absent(), NotLiteral, ast.Failure.{ at = f } }
    if build_option("instrument") == "off" { return f, ok }
    p := unwrap(lit)
    p.body = ast.at(zone_block(name, p.body), 0)
    return ast.make(ast.Node.fn_expr(p)), ok
}

// The code of a zone around body (a block): `{ B }` with instrumentation
// off (instr.off.nothing); otherwise a block that records the zone's
// beginning, registers its end as its first defer, and then contains B.
zone_block :: fn(name: string, body: code) -> code {
    if build_option("instrument") == "off" { return body }
    return #quote {
        {
            record(.begin, static_id(Zone, $(name)), now(), 0)
            defer record(.end, static_id(Zone, $(name)), now(), 0)
            $(body)
        }
    }
}

// The expected type of a counter's amount.
is_amount :: fn(v: int) -> bool { return true }

// ---- primitives (spec §23.9; pure, fn.pure.instr) -----------------------------------------------

// The kind of an event of `record`.
pub EventKind :: enum { begin; end; count }

// A reading of the runtime's monotonic clock (`now`).
pub Stamp :: struct {
    ns: i64
}

// Reads the runtime's monotonic clock (spec instr.prim.record); a zero
// stamp when instrumentation is off.
//
// Pure. The call in the body is the intrinsic (implemented by the
// compiler).
#tag raw.supplied
pub now :: fn() -> Stamp {
    return now()
}

// Appends an event to the runtime's buffer of the current thread: the
// beginning (`.begin`) or end (`.end`) of a zone, or the addition of
// amount to a counter (`.count`), named `static_key(id)`, at time at (spec
// instr.prim.record). Does nothing when instrumentation is off.
//
// Pure. The call in the body is the intrinsic (implemented by the
// compiler).
#tag raw.supplied
pub record :: fn(kind: EventKind, id: StaticId, at: Stamp, amount: int) {
    record(kind, id, at, amount)
}
