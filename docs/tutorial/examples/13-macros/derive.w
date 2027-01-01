ast   :: import "std/ast"
enums :: import "std/enums"
fmt   :: import "std/fmt"
meta  :: import "std/meta"

Suit :: enum { clubs; diamonds; hearts; spades }

// A standard macro at module scope: it declares the function you name.
@enums.to_string(Suit, suit_name)

Score :: struct {
    player: string
    points: int
    won:    bool
}

// Your own: @printer(T, name) declares a function that prints each field.
printer :: fn($T: type, name: code) -> code {
    body := ast.list()
    for i in 0..meta.field_count(T) {
        f := field_info(T, i)
        body = ast.concat(body, #quote {
            _ = fmt.print(w, " %=%", $(f.name), v.$(f.name))
        })
    }
    return #quote {
        $(name) :: fn(w: *fmt.Writer, v: $(T)) {
            _ = fmt.print(w, "%", $(type_name(T)))
            $(body)
            _ = fmt.print(w, "\n")
        }
    }
}

@printer(Score, print_score)

main :: fn(sys: *System) -> int {
    print_score(sys.stdout, .{ player = "Ada", points = 42, won = true })
    for s in [_]Suit.{ .hearts, .spades } {
        _ = fmt.print(sys.stdout, "%\n", suit_name(s))
    }
    return 0
}
