/* instr.h - the runtime's instrumentation recorder (spec 23).
 *
 * The interpreter calls these for the zone_begin / zone_end / count IR
 * instructions (docs/ir.md 4.8), which the lowering emits only with
 * --instrument=zones.  Records go to a buffer owned by the runtime (one
 * thread: the main thread); nothing here is visible to the program.  The
 * outputs (Chrome trace JSON, deterministic summary) are written by
 * instr_write when the run ends, after a trap report if there was one.
 */
#ifndef W_INSTR_H
#define W_INSTR_H
#include "base.h"
#include "u64.h"

/* Starts recording: resets the buffers and the time origin. */
void instr_begin(void);
void instr_zone_begin(const char *name, U32 len);
void instr_zone_end(void);
/* Adds amount (an i64) to counter name. */
void instr_count(const char *name, U32 len, U64 amount);
/* instr.zone.trap: closes every open zone, marking it as closed by a trap. */
void instr_trap_close(void);
/* instr.out.*: writes the configured outputs (failures are ignored) and
 * frees the buffers. */
void instr_write(void);
#endif
