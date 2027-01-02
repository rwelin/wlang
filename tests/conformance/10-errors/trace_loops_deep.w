// rules: err.trace.source
// kind: run
// 20 nested loops: the trace plan walks each loop once per entry state
// (linear in the depth, not exponential); the program prints nothing
A :: error "a"
f :: fn(x: int) -> Error {
    if x > 5 { return A }
    return ok
}
g :: fn(n: int) -> Error {
    e: Error = ok
    for i0 in 0..n {
        e = f(i0)
        if e != ok { e = f(i0 + 1) }
        for i1 in 0..n {
            e = f(i1)
            if e != ok { e = f(i1 + 1) }
            for i2 in 0..n {
                e = f(i2)
                if e != ok { e = f(i2 + 1) }
                for i3 in 0..n {
                    e = f(i3)
                    if e != ok { e = f(i3 + 1) }
                    for i4 in 0..n {
                        e = f(i4)
                        if e != ok { e = f(i4 + 1) }
                        for i5 in 0..n {
                            e = f(i5)
                            if e != ok { e = f(i5 + 1) }
                            for i6 in 0..n {
                                e = f(i6)
                                if e != ok { e = f(i6 + 1) }
                                for i7 in 0..n {
                                    e = f(i7)
                                    if e != ok { e = f(i7 + 1) }
                                    for i8 in 0..n {
                                        e = f(i8)
                                        if e != ok { e = f(i8 + 1) }
                                        for i9 in 0..n {
                                            e = f(i9)
                                            if e != ok { e = f(i9 + 1) }
                                            for i10 in 0..n {
                                                e = f(i10)
                                                if e != ok { e = f(i10 + 1) }
                                                for i11 in 0..n {
                                                    e = f(i11)
                                                    if e != ok { e = f(i11 + 1) }
                                                    for i12 in 0..n {
                                                        e = f(i12)
                                                        if e != ok { e = f(i12 + 1) }
                                                        for i13 in 0..n {
                                                            e = f(i13)
                                                            if e != ok { e = f(i13 + 1) }
                                                            for i14 in 0..n {
                                                                e = f(i14)
                                                                if e != ok { e = f(i14 + 1) }
                                                                for i15 in 0..n {
                                                                    e = f(i15)
                                                                    if e != ok { e = f(i15 + 1) }
                                                                    for i16 in 0..n {
                                                                        e = f(i16)
                                                                        if e != ok { e = f(i16 + 1) }
                                                                        for i17 in 0..n {
                                                                            e = f(i17)
                                                                            if e != ok { e = f(i17 + 1) }
                                                                            for i18 in 0..n {
                                                                                e = f(i18)
                                                                                if e != ok { e = f(i18 + 1) }
                                                                                for i19 in 0..n {
                                                                                    e = f(i19)
                                                                                    if e != ok { e = f(i19 + 1) }
                                                                                    if e == A { return e }
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    return e
}
main :: fn(sys: *System) -> int {
    _ = g(1)
    return 0
}
