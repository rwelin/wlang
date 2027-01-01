// rules: std.str.parse std.str.parse_float std.str.detail
// kind: run
// numbers from text: the accepted forms, the values, and the offsets of
// the details
fmt :: import "std/fmt"
str :: import "std/str"

p_int :: fn(sys: *System, s: string, base: int) {
    v, err, d := str.parse_int(s, base)
    if err == ok {
        _ = fmt.print(sys.stdout, "int % %: %\n", s, base, v)
        return
    }
    _ = fmt.print(sys.stdout, "int % %: ", s, base)
    _ = str.show(sys.stdout, err, d)
    _ = fmt.print(sys.stdout, "\n")
}

p_uint :: fn(sys: *System, s: string, base: int) {
    v, err, d := str.parse_uint(s, base)
    if err == ok {
        _ = fmt.print(sys.stdout, "uint % %: %\n", s, base, v)
        return
    }
    _ = fmt.print(sys.stdout, "uint % %: % %\n", s, base, err, d.offset)
}

p_float :: fn(sys: *System, s: string, lit: f64) {
    v, err, d := str.parse_float(s)
    if err == ok {
        _ = fmt.print(sys.stdout, "float %: % same bits %\n", s, v, bitcast(u64, v) == bitcast(u64, lit))
        return
    }
    _ = fmt.print(sys.stdout, "float %: % % ", s, err, d.offset)
    _ = str.show(sys.stdout, err, d)
    _ = fmt.print(sys.stdout, "\n")
}

main :: fn(sys: *System) -> int {
    p_int(sys, "-9223372036854775808", 10)
    p_int(sys, "9223372036854775807", 10)
    p_int(sys, "9223372036854775808", 10)
    p_int(sys, "-9223372036854775809", 10)
    p_int(sys, "+Zz", 36)
    p_int(sys, "-ff", 16)
    p_int(sys, "12a", 10)
    p_int(sys, "1_000", 10)
    p_int(sys, "0x10", 16)
    p_int(sys, "-", 10)
    p_int(sys, "", 10)
    p_uint(sys, "18446744073709551615", 10)
    p_uint(sys, "18446744073709551616", 10)
    p_uint(sys, "777", 8)
    p_uint(sys, "778", 8)
    p_uint(sys, "+1", 10)
    p_float(sys, "0.1", 0.1)
    p_float(sys, "-2.5e-3", -2.5e-3)
    p_float(sys, "1.7976931348623157e308", 1.7976931348623157e308)
    p_float(sys, "4.9406564584124654e-324", 4.9406564584124654e-324)
    p_float(sys, "2.4703282292062328e-324", 2.4703282292062328e-324)
    p_float(sys, "9007199254740993", 9007199254740993.0)
    p_float(sys, "1.00000000000000011102230246251565404236316680908203125", 1.00000000000000011102230246251565404236316680908203125)
    p_float(sys, "-1e-400", -0.0)
    p_float(sys, ".5", 0.5)
    p_float(sys, "5.", 5.0)
    p_float(sys, "1E+2", 100.0)
    p_float(sys, "-inf", -1.0 / 0.0)
    p_float(sys, "1e309", 0.0)
    p_float(sys, "1e", 0.0)
    p_float(sys, ".", 0.0)
    p_float(sys, "1.5x", 0.0)
    p_float(sys, "infinity", 0.0)
    v, err := str.parse_float("nan")
    _ = fmt.print(sys.stdout, "nan: % %\n", err, v != v)
    return 0
}
