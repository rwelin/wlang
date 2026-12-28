Value :: union { num: int; text: string }
main :: fn(sys: *System) -> int {
    v := Value.text("seven")
    return unwrap(v.num)
}
