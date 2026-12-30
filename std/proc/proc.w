// std/proc: the process's environment (spec §18.4), through the
// `Process` capability (`sys.process`).
core :: import "std/core"

// The process capability (`core.Process`).
pub Process :: core.Process

// Returns the value of the environment variable name, or none if it is
// not set.
//
// The result is valid for the whole run.
pub env :: fn(p: *Process, name: string) -> ?string { return p.env(p.data, name) }

// Returns a Process with no environment: env returns none. data is its
// `data` (std.cap.unsupported).
pub unsupported :: fn(data: any) -> Process {
    return Process.{ data = data, env = no_env }
}

no_env :: fn(data: any, name: string) -> ?string { return none }
