// rules: ct.typeinfo.def
// kind: compile-error
// flags: --lib
// An accessor requires the kind it reads: with comptime-known arguments a
// violation is E0444 at the call.
N :: member_info(int, 0).pattern
