# std on the real runtime

The programs here test the library against the runtime's capabilities
rather than fakes (std/STYLE.md §12): `os/` the S2 capabilities (`Fs`
members and helpers in a temporary directory, `Clock.sleep`, `Random`,
`Process.spawn`/`wait` and `proc.run` of `/bin/echo`, `/bin/sh` and
`/bin/cat`), and larger checks that would slow the unit tests down
(`time/dates.w`: civil dates day by day over ±10 000 years against a
brute-force day counter).

`tools/std_os_test.sh <w1> interp|c|native <workdir>` runs each program in
an empty working directory and compares its standard output with
`NAME.stdout`; `make check` runs it on all three (`std-os-interp`,
`std-os-c`, `std-os-native`). The programs assume a POSIX system with
`/bin/sh`, `/bin/echo`, `/bin/cat` and an `echo` on `PATH`.
