// std/proc: the process (spec §18.4), through the `Process` capability
// (`sys.process`): its environment, and child processes. `spawn` starts a
// program described by a `Command` (plain data), `wait` waits for it to
// end, and `run` does both and collects what it writes to its standard
// output. A child's pipes are files of the runtime's `Fs` (`sys.fs`).
// `spawn` and `wait` are optional members: their wrappers fail with
// `Unsupported` when a `Process` has none.
//
// Errors: as spec core.fs.errors says (`NotFound` for a program that does
// not exist, `PermissionDenied`, …), with a `Detail` naming the operation
// and the program; `show` prints it. `run` also fails with
// `LimitExceeded`.
core :: import "std/core"
fs :: import "std/fs"
list :: import "std/list"

// The process capability (`core.Process`).
pub Process    :: core.Process
// A program to run: its path, arguments, environment, directory and streams.
pub Command    :: core.Command
// What a child's standard stream is connected to.
pub Stdio      :: core.Stdio
// A running child process and its pipes.
pub Child      :: core.Child
// How a child process ended.
pub ExitStatus :: core.ExitStatus
// What failed: the operation, the program and the OS error.
pub Detail     :: core.ProcDetail
// The operation of a `Detail`.
pub Op         :: core.ProcOp
// The errors of spec core.fs.errors that spawn and wait return.
pub NotFound         :: core.NotFound
pub NotDirectory     :: core.NotDirectory
pub PermissionDenied :: core.PermissionDenied
pub InvalidArgument  :: core.InvalidArgument
pub IoFailure        :: core.IoFailure
// The error of `run` when the output exceeds its limit.
pub LimitExceeded    :: core.LimitExceeded
// The error of an absent optional member.
pub Unsupported      :: core.Unsupported
Writer :: core.Writer

// Returns the value of the environment variable name, or none if it is
// not set.
//
// The result is valid for the whole run.
pub env :: fn(p: *Process, name: string) -> ?string { return p.env(p.data, name) }

// Starts the program cmd describes (spec core.proc.spawn).
//
// Wait for it with `wait`, and close its pipes (`fs.close`) when done with
// them. Errors: `NotFound` if there is no such program, those of
// core.fs.errors, `Unsupported` if p has no `spawn`.
pub spawn :: fn(p: *Process, cmd: Command) -> (Child, Error(Detail)) {
    if m := p.spawn { return m(p.data, cmd) }
    return _, Unsupported, Detail.{ op = .spawn, path = cmd.path }
}

// Waits for the child c to end and returns how it ended.
//
// Errors: `InvalidArgument` if c is not a child that has not been waited
// for; `Unsupported` if p has no `wait`.
pub wait :: fn(p: *Process, c: Child) -> (ExitStatus, Error(Detail)) {
    if m := p.wait { return m(p.data, c) }
    return _, Unsupported, Detail.{ op = .wait }
}

// Returns whether st is a successful exit (status 0).
//
// Pure.
pub success :: fn(st: ExitStatus) -> bool { return st.code == 0 }

// What `run` collects: how the child ended and its standard output.
pub Output :: struct {
    pub status: ExitStatus
    pub stdout: []u8        // free with `mem.free_slice`
}

// Runs the program cmd describes to its end and returns its exit status
// and everything it wrote to its standard output, in a new allocation
// from a; f is the `Fs` its pipe belongs to (the runtime's).
//
// cmd.stdout is replaced by a pipe; the other streams are as cmd says.
// Free the output with `mem.free_slice`. Errors: those of `spawn` and
// `wait`; a failed read of the output or allocation (op `.wait`); and
// `LimitExceeded` (op `.wait`) if the output is longer than limit bytes,
// after the pipe is closed (which usually ends the program) and the
// child has ended. On every error nothing it allocated remains allocated.
pub run :: fn(p: *Process, f: *fs.Fs, a: *Allocator, cmd: Command, limit: int) -> (Output, Error(Detail))
    requires limit >= 0
    requires cmd.stdin != .pipe
{
    c := cmd
    c.stdout = .pipe
    child, err, d := spawn(p, c)
    if err != ok { return _, err, d }
    out: list.List(u8) = list.init(a)
    buf: [4096]u8
    rerr := ok
    while rerr == ok {
        n, e := fs.read(f, child.stdout, buf[..])
        if e != ok || n == 0 {
            rerr = e
            break
        }
        if list.count(&out) + n > limit {
            rerr = LimitExceeded
        } else {
            rerr = list.push_slice(&out, buf[..n])
        }
    }
    _ = fs.close(f, child.stdout)
    st, werr, wd := wait(p, child)
    if werr == ok && rerr != ok {
        werr = rerr
        wd = Detail.{ op = .wait, path = cmd.path }
    }
    if werr != ok {
        list.release(&out)
        return _, werr, wd
    }
    return Output.{ status = st, stdout = list.take(&out) }, ok
}

// Writes err and its detail to w as "OP PATH: MSG", for example
// "spawn cc: not found" (spec std.proc.show).
//
// PATH and its space are left out when d.path is empty. No newline is
// written, and d.os is not shown.
pub show :: fn(w: *Writer, err: Error, d: Detail) -> Error {
    op := "spawn"
    if d.op == .wait { op = "wait" }
    e := w.write_str(w.data, op)
    if e == ok && len(d.path) > 0 {
        e = w.write_str(w.data, " ")
        if e == ok { e = w.write_str(w.data, d.path) }
    }
    if e == ok { e = w.write_str(w.data, ": ") }
    if e == ok { e = w.write_str(w.data, error_message(err)) }
    return e
}

// Returns a Process with no environment and no child processes: env
// returns none, spawn and wait are absent (so their wrappers fail with
// `Unsupported`). data is its `data` (std.cap.unsupported).
pub unsupported :: fn(data: any) -> Process {
    return Process.{ data = data, env = no_env }
}

no_env :: fn(data: any, name: string) -> ?string { return none }
