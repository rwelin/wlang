# std/proc

The process (spec §18.4), through the `Process` capability
(`sys.process`): its environment, and child processes. `spawn` starts a
program described by a `Command` (plain data), `wait` waits for it to
end, and `run` does both and collects what it writes to its standard
output. A child's pipes are files of its `Child.fs`, the `Fs` of the
`Process` (for `sys.process`, `sys.fs`).
`spawn` and `wait` are optional members: their wrappers fail with
`Unsupported` when a `Process` has none.

Errors: as spec core.fs.errors says (`NotFound` for a program that does
not exist, `PermissionDenied`, …), with a `Detail` naming the operation
and the program; `show` prints it. `run` also fails with
`LimitExceeded`.

Declarations: [`Process`](#process) · [`Command`](#command) · [`Stdio`](#stdio) · [`Child`](#child) · [`ExitStatus`](#exitstatus) · [`Detail`](#detail) · [`Op`](#op) · [`NotFound`](#notfound-notdirectory-permissiondenied-invalidargument-iofailure) · [`NotDirectory`](#notfound-notdirectory-permissiondenied-invalidargument-iofailure) · [`PermissionDenied`](#notfound-notdirectory-permissiondenied-invalidargument-iofailure) · [`InvalidArgument`](#notfound-notdirectory-permissiondenied-invalidargument-iofailure) · [`IoFailure`](#notfound-notdirectory-permissiondenied-invalidargument-iofailure) · [`LimitExceeded`](#limitexceeded) · [`Unsupported`](#unsupported) · [`Writer`](#writer) · [`env`](#env) · [`spawn`](#spawn) · [`wait`](#wait) · [`success`](#success) · [`Output`](#output) · [`run`](#run) · [`show`](#show) · [`unsupported`](#unsupported-1)

## `Process`

```w
pub Process    :: core.Process
```

The process capability (`core.Process`).

## `Command`

```w
pub Command    :: core.Command
```

A program to run: its path, arguments, environment, directory and streams.

## `Stdio`

```w
pub Stdio      :: core.Stdio
```

What a child's standard stream is connected to.

## `Child`

```w
pub Child      :: core.Child
```

A running child process and its pipes.

## `ExitStatus`

```w
pub ExitStatus :: core.ExitStatus
```

How a child process ended.

## `Detail`

```w
pub Detail     :: core.ProcDetail
```

What failed: the operation, the program and the OS error.

## `Op`

```w
pub Op         :: core.ProcOp
```

The operation of a `Detail`.

## `NotFound`, `NotDirectory`, `PermissionDenied`, `InvalidArgument`, `IoFailure`

```w
pub NotFound         :: core.NotFound
pub NotDirectory     :: core.NotDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument  :: core.InvalidArgument
pub IoFailure        :: core.IoFailure
```

The errors of spec core.fs.errors that spawn and wait return.

## `LimitExceeded`

```w
pub LimitExceeded    :: core.LimitExceeded
```

The error of `run` when the output exceeds its limit.

## `Unsupported`

```w
pub Unsupported      :: core.Unsupported
```

The error of an absent optional member.

## `Writer`

```w
pub Writer           :: core.Writer
```

A sink of bytes (`core.Writer`), for `show`.

## `env`

```w
pub env :: fn(p: *Process, name: string) -> ?string
```

Returns the value of the environment variable name, or none if it is
not set.

The result is valid for the whole run.

Example:

```w
shell := "sh"
if s := proc.env(sys.process, "SHELL") { shell = s }
assert(len(shell) > 0)
```

## `spawn`

```w
pub spawn :: fn(p: *Process, cmd: Command) -> (Child, Error(Detail))
```

Starts the program cmd describes (spec core.proc.spawn).

Wait for it with `wait`, and close its pipes (`fs.close`) when done with
them. Errors: `NotFound` if there is no such program, those of
core.fs.errors, `Unsupported` if p has no `spawn`.

Example:

```w
// a child with a pipe to its input; its output goes where ours goes
c, err := proc.spawn(sys.process, proc.Command.{ path = "/bin/cat", stdin = .pipe, stdout = .null })
if err != ok { return }
msg := [3]u8.{ 'h', 'i', '\n' }
_ = fs.write(c.fs, c.stdin, msg[..])
_ = fs.close(c.fs, c.stdin)
st, err2 := proc.wait(sys.process, c)
assert(err2 == ok && st.code == 0 && st.signal == 0)
```

## `wait`

```w
pub wait :: fn(p: *Process, c: Child) -> (ExitStatus, Error(Detail))
```

Waits for the child c to end and returns how it ended.

Errors: `InvalidArgument` if c is not a child that has not been waited
for; `Unsupported` if p has no `wait`.

## `success`

```w
pub success :: fn(st: ExitStatus) -> bool
```

Returns whether st is a successful exit (status 0).

Pure.

## `Output`

```w
pub Output :: struct {
    pub status: ExitStatus
    pub stdout: []u8        // free with `mem.free_slice`
}
```

What `run` collects: how the child ended and its standard output.

## `run`

```w
pub run :: fn(p: *Process, a: *Allocator, cmd: Command, limit: int) -> (Output, Error(Detail))
    requires limit >= 0
    requires cmd.stdin != .pipe
```

Runs the program cmd describes to its end and returns its exit status
and everything it wrote to its standard output, in a new allocation
from a.

cmd.stdout is replaced by a pipe; the other streams are as cmd says.
Free the output with `mem.free_slice`. Errors: those of `spawn` and
`wait`; a failed read of the output or allocation (op `.wait`); and
`LimitExceeded` (op `.wait`) if the output is longer than limit bytes,
after the pipe is closed (which usually ends the program) and the
child has ended. On every error nothing it allocated remains allocated.

Example:

```w
args := [1]string.{ "hello" }
out, err, d := proc.run(sys.process, sys.alloc, proc.Command.{ path = "echo", args = args[..] }, 1 << 20)
if err != ok {
    _ = proc.show(sys.stderr, err, d)       // e.g. "spawn echo: not found"
    return
}
defer mem.free_slice(sys.alloc, out.stdout)
assert(proc.success(out.status) && len(out.stdout) == 6)
```

## `show`

```w
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error
```

Writes err and its detail to w as "OP PATH: MSG", for example
"spawn cc: not found" (spec std.proc.show; `core.show_proc`, the
formatter that `errors.show` uses for this detail).

PATH and its space are left out when d.path is empty. No newline is
written, and d.os is not shown.

## `unsupported`

```w
pub unsupported :: fn(data: any) -> Process
```

Returns a Process with no environment and no child processes: env
returns none, spawn and wait are absent (so their wrappers fail with
`Unsupported`). data is its `data` (std.cap.unsupported).

