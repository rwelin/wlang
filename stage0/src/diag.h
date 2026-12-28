/* diag.h - diagnostics.
 *
 * Messages are printed as  path:line:col: error: message  followed by the
 * source line and a caret.  Columns count bytes from 1 (spec 2.1).
 */
#ifndef W_DIAG_H
#define W_DIAG_H

#include <stdio.h>
#include <stdarg.h>
#include "file.h"

extern FILE *diag_out;            /* defaults to stderr when null */
extern unsigned long diag_errors; /* number of errors reported */
extern int diag_show_source;      /* print source line + caret (default 1) */

/* printf-style; supports whatever vfprintf supports. */
void diag_error(File *f, U32 off, const char *fmt, ...);
void diag_verror(File *f, U32 off, const char *fmt, va_list ap);

#endif
