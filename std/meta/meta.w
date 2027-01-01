// std/meta: type reflection over type_info (spec §18.4, §13.7).
//
// Every function here takes a `type` value, so it is compile-time-only
// (spec ct.only.fn): call it where code runs at compile time (a constant,
// a type, `#run`, a `requires` clause on `$` parameters, or other
// compile-time-only code).

// Returns the index of the field `name` of t; -1 if t is not a struct type or has
// no such field.
pub field_index :: fn(t: type, name: string) -> int {
    if n := type_info(t).record {
        for i in 0..n {
            if field_info(t, i).name == name { return i }
        }
    }
    return -1
}

// Returns the number of fields of struct type t.
pub field_count :: fn(t: type) -> int
    requires type_info(t).record != none
{
    return unwrap(type_info(t).record)
}

// Returns the number of members of enum type t.
pub member_count :: fn(t: type) -> int
    requires type_info(t).enumeration != none
{
    return unwrap(type_info(t).enumeration).members
}

// Returns the number of variants of union type t.
pub variant_count :: fn(t: type) -> int
    requires type_info(t).tagged != none
{
    return unwrap(type_info(t).tagged)
}

// Returns the offset in bytes of the field `name` of struct type t, in the
// target layout.
pub offset_of :: fn(t: type, name: string) -> int
    requires field_index(t, name) >= 0
{
    return field_info(t, field_index(t, name)).offset
}

// Reports whether t is C-compatible (spec ffi.ctype.def).
pub is_c_compatible :: fn(t: type) -> bool {
    switch type_info(t) {
    case .boolean, .integer, .float, .raw_pointer, .enumeration:
        return true
    case .array(a):
        return is_c_compatible(a.elem)
    case .distinct_type(b):
        return is_c_compatible(b)
    case .record(n):
        for i in 0..n {
            if !is_c_compatible(field_info(t, i).type) { return false }
        }
        return true
    case .function(f):
        if !f.is_unsafe { return false }
        for i in 0..f.params {
            if !is_c_compatible(param_info(t, i)) { return false }
        }
        for i in 0..f.results {
            if !is_c_compatible(result_info(t, i)) { return false }
        }
        return true
    else:
        return false
    }
}
