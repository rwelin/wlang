// The examples of std/cli, shown in its reference (std/STYLE.md §11).
cli :: import "std/cli"

test "example: cli" (sys: *System) {
    flags := [3]cli.Flag.{
        cli.Flag.{ name = "verbose", short = 'v', help = "say what happens" },
        cli.Flag.{ name = "out", short = 'o', value = "FILE", help = "write to FILE" },
        cli.Flag.{ name = "jobs", short = 'j', value = "N", help = "run N jobs" },
    }
    args := [5]string.{ "-v", "--out=a.txt", "-j4", "in.txt", "-x" }
    rest, err := cli.parse(flags[..], args[..])
    assert(err == ok && len(rest) == 2 && rest[0] == "in.txt")
    assert(cli.given(flags[..], "verbose") && cli.text(flags[..], "out", "-") == "a.txt")
    jobs, err2 := cli.int_value(flags[..], "jobs", 1)
    assert(err2 == ok && jobs == 4)
    _ = cli.usage(sys.stdout, flags[..])
    //   -v, --verbose   say what happens
    //   -o, --out FILE  write to FILE
    //   -j, --jobs N    run N jobs
}

test "example: cli.show" (sys: *System) {
    flags := [1]cli.Flag.{ cli.Flag.{ name = "out", short = 'o', value = "FILE" } }
    args := [1]string.{ "--color" }
    _, err, d := cli.parse(flags[..], args[..])
    assert(err == cli.UnknownFlag && d.arg == "--color")
    _ = cli.show(sys.stderr, err, d)    // --color: unknown flag
}
