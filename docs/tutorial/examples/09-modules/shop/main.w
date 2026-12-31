fmt   :: import "std/fmt"
stock :: import "stock"

main :: fn(sys: *System) -> int {
    s := stock.init(sys.alloc)
    defer stock.release(&s)
    if stock.add(&s, "apple", 5) != ok { return 1 }
    if stock.add(&s, "pear", 2) != ok { return 1 }
    orders := [_]int.{ 3, 3 }
    for n in orders {
        err := stock.take(&s, "apple", n)
        _ = fmt.print(sys.stdout, "take % apples: %\n", n, error_message(err))
    }
    _ = fmt.print(sys.stdout, "apples left: %, pears left: %\n",
                  stock.count(&s, "apple"), stock.count(&s, "pear"))
    return 0
}
