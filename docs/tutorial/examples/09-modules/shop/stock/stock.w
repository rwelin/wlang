// The stock of a shop: how many of each item are left.

list :: import "std/list"

pub OutOfStock :: error "not enough items in stock"

pub Item :: struct {
    pub name: string
    count:    int          // internal: only this module can change it
}

pub Stock :: struct {
    items: list.List(Item)
}

pub init :: fn(a: *Allocator) -> Stock {
    return .{ items = list.init(Item, a) }
}

pub release :: fn(s: *Stock) {
    list.release(&s.items)
}

pub add :: fn(s: *Stock, name: string, count: int) -> Error
    requires count > 0
{
    for &it in list.items(&s.items) {
        if it.name == name {
            it.count += count
            return ok
        }
    }
    return list.push(&s.items, .{ name = name, count = count })
}

pub take :: fn(s: *Stock, name: string, count: int) -> Error
    requires count > 0
{
    for &it in list.items(&s.items) {
        if it.name == name && it.count >= count {
            it.count -= count
            return ok
        }
    }
    return OutOfStock
}

pub count :: fn(s: *Stock, name: string) -> int {
    for it in list.items(&s.items) {
        if it.name == name { return it.count }
    }
    return 0
}
