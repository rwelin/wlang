// rules: builtin.minmax.float
// kind: run
// min and max of floats with NaN operands and signed zeros, at run time
// (through a function, so nothing is folded) and at compile time.
fmt :: import "std/fmt"

N1 :: bitcast(f64, cast(u64, 0x7FF8_0000_0000_0001))
N2 :: bitcast(f64, cast(u64, 0x7FF8_0000_0000_0002))

// runtime operands
rt_min :: fn(a: f64, b: f64) -> f64 { return min(a, b) }
rt_max :: fn(a: f64, b: f64) -> f64 { return max(a, b) }
rt_min32 :: fn(a: f32, b: f32) -> f32 { return min(a, b) }
rt_max32 :: fn(a: f32, b: f32) -> f32 { return max(a, b) }

// the payload of a NaN result names the operand it came from
show :: fn(w: *fmt.Writer, x: f64) {
    u := bitcast(u64, x)
    if x != x {
        _ = fmt.print(w, " nan%", u & 0xF)
    } else {
        _ = fmt.print(w, " %", x)
    }
}

C1 :: min(0.0, -0.0)
C2 :: min(-0.0, 0.0)
C3 :: max(0.0, -0.0)
C4 :: max(-0.0, 0.0)
C5 :: min(N1, 1.0)
C6 :: min(1.0, N2)
C7 :: max(N1, N2)
C8 :: max(N2, N1)
C9 :: min(2.5, -1.5)
C10 :: max(2.5, -1.5)
Z : f32 : 0.0
NZ : f32 : -0.0
D1 :: min(Z, NZ)
D2 :: max(NZ, Z)

main :: fn(sys: *System) -> int {
    w := sys.stdout
    _ = fmt.print(w, "run:")
    show(w, rt_min(0.0, -0.0))
    show(w, rt_min(-0.0, 0.0))
    show(w, rt_max(0.0, -0.0))
    show(w, rt_max(-0.0, 0.0))
    show(w, rt_min(N1, 1.0))
    show(w, rt_min(1.0, N2))
    show(w, rt_max(N1, N2))
    show(w, rt_max(N2, N1))
    show(w, rt_min(2.5, -1.5))
    show(w, rt_max(2.5, -1.5))
    show(w, cast(f64, rt_min32(0.0, -0.0)))
    show(w, cast(f64, rt_max32(-0.0, 0.0)))
    _ = fmt.print(w, "\nct: ")
    show(w, C1)
    show(w, C2)
    show(w, C3)
    show(w, C4)
    show(w, C5)
    show(w, C6)
    show(w, C7)
    show(w, C8)
    show(w, C9)
    show(w, C10)
    show(w, cast(f64, D1))
    show(w, cast(f64, D2))
    _ = fmt.print(w, "\n")
    return 0
}
