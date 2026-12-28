pub BadChar  :: error "unexpected character"
pub TooMany  :: error "too many tokens"

is_digit :: fn(c: u8) -> bool { return c >= '0' && c <= '9' }

pub tokenize :: fn(src: string, out: []Token) -> (n: int, err: Error)
    ensures n >= 0 && n <= len(out)
{
    count := 0
    i := 0
    while i < len(src) {
        c := src[i]
        if c == ' ' {
            i += 1
            continue
        }
        if count == len(out) { return _, TooMany }
        if is_digit(c) {
            v : i64 = 0
            while i < len(src) && is_digit(src[i]) {
                v = v * 10 + cast(i64, src[i] - '0')
                i += 1
            }
            out[count] = .{ kind = .number, value = v }
            count += 1
            continue
        }
        k : Kind = .plus
        switch c {
        case '+': k = .plus
        case '-': k = .minus
        case '*': k = .star
        else: return _, BadChar
        }
        out[count] = .{ kind = k }
        count += 1
        i += 1
    }
    return count, ok
}
