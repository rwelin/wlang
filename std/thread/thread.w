// std/thread: [later] threads (spec §15, §18.9). Only the `Pool` type
// exists today, so that programs using `parallel for` reach the "not
// supported yet" diagnostic (E0001).
core :: import "std/core"

// The System's thread pool (spec std.thread.pool).
pub Pool :: core.ThreadPool
