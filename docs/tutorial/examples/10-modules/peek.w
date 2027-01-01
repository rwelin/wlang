stock :: import "shop/stock"
list  :: import "std/list"

plum :: fn() -> stock.Item {
    return stock.Item.{ name = "plum", count = 100 }
}

kinds :: fn(s: *stock.Stock) -> int {
    return list.count(&s.items)
}

main :: fn(sys: *System) -> int {
    return 0
}
