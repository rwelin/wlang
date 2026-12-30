// rules: v0.later.report
// kind: compile-error
// flags: --lib
// #tag in field, member and variant lists: E0001 at the first one.
Point :: struct {
    x: f64
    #tag "label"
    pub title: string
}
Color :: enum { red; #tag 1; green = 5 }
Shape :: union {
    #tag 1
    circle: f64
    none_
}
