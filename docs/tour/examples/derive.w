fmt :: import "std/fmt"
enums :: import "std/enums"
ast :: import "std/ast"

Color :: enum { red; green; blue }

// A library macro at module scope declares the names you give it.
@enums.to_string(Color, color_name)

// Your own: one getter per field, each a function a user could write.
getters :: fn($T: type) -> code {
    out := ast.list()
    for i in 0..unwrap(type_info(T).record) {
        f := field_info(T, i)
        out = ast.concat(out, #quote {
            $(ast.join("get_", f.name)) :: fn(v: $(T)) -> $(f.type) { return v.$(f.name) }
        })
    }
    return out
}

Pixel :: struct { color: Color; level: u8 }
@getters(Pixel)

main :: fn(sys: *System) -> int {
    p := Pixel.{ color = .green, level = 7 }
    _ = fmt.print(sys.stdout, "% %\n", color_name(get_color(p)), get_level(p))
    return 0
}
