# std/proc

The process's environment (spec §18.4), through the
`Process` capability (`sys.process`).

Declarations: [`Process`](#process) · [`env`](#env) · [`unsupported`](#unsupported)

## `Process`

```w
pub Process :: core.Process
```

The process capability (`core.Process`).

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

## `unsupported`

```w
pub unsupported :: fn(data: any) -> Process
```

Returns a Process with no environment: env returns none. data is its
`data` (std.cap.unsupported).

