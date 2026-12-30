// std/thread [later] (spec §15, §18.9). STUB: only the type exists, so that
// programs using `parallel for` reach the "not supported in v0" diagnostic.
core :: import "std/core"

// The System's thread pool (spec std.thread.pool).
pub Pool :: core.ThreadPool
