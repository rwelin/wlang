# std/sort

Sorting and binary search of slices. The order is a
compile-time parameter, `$less: fn(a: T, b: T) -> bool` (a strict weak
order: `less(a, b)` is "a goes before b"), so each comparison is a
direct call. `less_int`, `less_string` and `less_f64` are ready-made
orders; a function literal makes any other:
`sort.sort(people, fn(a: Person, b: Person) -> bool { return a.age < b.age })`.

Nothing here allocates or fails.

```w
xs := [6]int.{ 5, 2, 9, 1, 5, 6 }
sort.sort(xs[..], sort.less_int)
assert(sort.is_sorted(xs[..], sort.less_int) && xs[0] == 1 && xs[5] == 9)
```

Declarations: [`sort`](#sort) · [`sort_stable`](#sort_stable) · [`is_sorted`](#is_sorted) · [`lower_bound`](#lower_bound) · [`upper_bound`](#upper_bound) · [`search`](#search) · [`less_int`](#less_int) · [`less_string`](#less_string) · [`less_f64`](#less_f64)

## `sort`

```w
pub sort :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool)
```

Sorts xs in place by less; elements that are neither less than the
other may end up in any order (use `sort_stable` to keep their order).

Introsort: quicksort with median-of-three pivots, insertion sort below
16 elements, heapsort where the recursion gets deeper than 2 log2 n.
Cost: O(n log n) comparisons in the worst case, no allocation;
instantiates 6 small functions per (T, less).

## `sort_stable`

```w
pub sort_stable :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool)
```

Sorts xs in place by less, keeping elements that are neither less than
the other in their order.

Insertion sort of blocks of 20, then in-place merges by rotation (the
SymMerge algorithm of Kim and Kutzner), so it needs no allocation.
Cost: O(n log n) comparisons and O(n log² n) moves; instantiates 6
small functions per (T, less).

Example:

```w
// A record, ordered by one field.
Person :: struct { name: string; age: int }

ps := [3]Person.{ .{ name = "ada", age = 36 }, .{ name = "alan", age = 41 }, .{ name = "grace", age = 36 } }
sort.sort_stable(ps[..], fn(a: Person, b: Person) -> bool { return a.age < b.age })
assert(ps[0].name == "ada" && ps[1].name == "grace" && ps[2].name == "alan")
```

## `is_sorted`

```w
pub is_sorted :: fn(xs: []$T, $less: fn(a: T, b: T) -> bool) -> bool
```

Reports whether xs is sorted by less (no element is less than the one
before it).

Pure.

## `lower_bound`

```w
pub lower_bound :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> int
    requires audit is_sorted(xs, less)
```

Returns the first index i of the sorted xs with !less(xs[i], x): where x
would be inserted before its equals.

Cost: O(log n). Pure.

Example:

```w
xs := [5]int.{ 1, 3, 3, 7, 9 }
assert(sort.lower_bound(xs[..], 3, sort.less_int) == 1 && sort.upper_bound(xs[..], 3, sort.less_int) == 3)
assert(unwrap(sort.search(xs[..], 7, sort.less_int)) == 3 && sort.search(xs[..], 4, sort.less_int) == none)
```

## `upper_bound`

```w
pub upper_bound :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> int
    requires audit is_sorted(xs, less)
```

Returns the first index i of the sorted xs with less(x, xs[i]): where x
would be inserted after its equals.

Cost: O(log n). Pure.

## `search`

```w
pub search :: fn(xs: []$T, x: T, $less: fn(a: T, b: T) -> bool) -> ?int
    requires audit is_sorted(xs, less)
```

Returns the index of an element of the sorted xs equal to x (neither is
less than the other), the first such one, or none.

Cost: O(log n). Pure.

## `less_int`

```w
pub less_int :: fn(a: int, b: int) -> bool
```

Reports whether a < b: the order of ints.

Pure.

## `less_string`

```w
pub less_string :: fn(a: string, b: string) -> bool
```

Reports whether a goes before b byte by byte (as `str.compare(a, b) <
0`): for UTF-8, the order of code points.

Pure.

## `less_f64`

```w
pub less_f64 :: fn(a: f64, b: f64) -> bool
```

Reports whether a goes before b in the total order of IEEE 754: -NaN
first, then -inf … -0.0, 0.0 … inf, then NaN; so a slice with NaNs
sorts too.

Pure.

