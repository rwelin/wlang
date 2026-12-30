// The examples of std/sort, shown in its reference (std/STYLE.md §11).
sort :: import "std/sort"

test "example: sort" {
    xs := [6]int.{ 5, 2, 9, 1, 5, 6 }
    sort.sort(xs[..], sort.less_int)
    assert(sort.is_sorted(xs[..], sort.less_int) && xs[0] == 1 && xs[5] == 9)
}

// A record, ordered by one field.
Person :: struct { name: string; age: int }

test "example: sort.sort_stable" {
    ps := [3]Person.{ .{ name = "ada", age = 36 }, .{ name = "alan", age = 41 }, .{ name = "grace", age = 36 } }
    sort.sort_stable(ps[..], fn(a: Person, b: Person) -> bool { return a.age < b.age })
    assert(ps[0].name == "ada" && ps[1].name == "grace" && ps[2].name == "alan")
}

test "example: sort.lower_bound" {
    xs := [5]int.{ 1, 3, 3, 7, 9 }
    assert(sort.lower_bound(xs[..], 3, sort.less_int) == 1 && sort.upper_bound(xs[..], 3, sort.less_int) == 3)
    assert(unwrap(sort.search(xs[..], 7, sort.less_int)) == 3 && sort.search(xs[..], 4, sort.less_int) == none)
}
