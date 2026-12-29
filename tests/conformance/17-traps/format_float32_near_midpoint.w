// rules: trap.format.float trap.format.float.exact trap.format.values
// kind: trap
// f32 values next to a midpoint between two f32 values that has a short
// decimal form very close to it (closer than half an f64 ulp): a formatter
// that reads candidates back inexactly could pick the wrong one. For
// 0x15ae43fe, reading 7.038531e-26 back via f64 and then f32 gives 0x15ae43fe,
// but correctly rounded to f32 it is 0x15ae43fd.
f :: fn(u: u32) -> f32 { return bitcast(f32, u) }
main :: fn(sys: *System) -> int {
    panic("% % % % % % % % % % % %", f(0x15ae43fd), f(0x15ae43fe), f(0x37de6021), f(0x37de6022), f(0x385e6021), f(0x385e6022),
        f(0x008394ec), f(0x008394ed), f(0x60623a02), f(0x60623a03), f(0x6f90ea49), f(0x6f90ea4a))
}
