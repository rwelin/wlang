stock :: import "shop/stock"

plum :: fn() -> stock.Item {
    return stock.Item.{ name = "plum", count = 100 }
}

kinds :: fn(s: *stock.Stock) -> int {
    return len(s.items)
}

main :: fn(sys: *System) -> int {
    return 0
}
