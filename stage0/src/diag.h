/* diag.h - diagnostics (spec 0.4).
 *
 * Every error has a code from spec Appendix C, passed as its number
 * (412 for E0412; 0 for driver/internal errors that are not diagnostics of
 * the program).  Two output formats:
 *
 *   human (default)  DPATH:LINE:COL: error[E0412]: message
 *                    followed by the source line and a caret, and the
 *                    diag_trailer (instantiation chains)
 *   codes            DPATH:LINE:COL: E0412   (diag.format.codes), sorted
 *                    by display path, line, column, code; duplicates once
 *
 * DPATH is the file's display path (File.dpath, diag.loc.path).  Columns
 * count bytes from 1 (spec 2.1).
 */
#ifndef W_DIAG_H
#define W_DIAG_H

#include <stdio.h>
#include <stdarg.h>
#include "file.h"

extern FILE *diag_out;            /* defaults to stderr when null */
extern unsigned long diag_errors; /* number of errors reported */
extern int diag_show_source;      /* print source line + caret (default 1) */
extern int diag_codes;            /* 1: --diag-format=codes */
/* Called after each diagnostic (the checker prints instantiation chains). */
extern void (*diag_trailer)(FILE *out);

/* printf-style; supports whatever vfprintf supports. */
void diag_error(File *f, U32 off, int code, const char *fmt, ...);
void diag_verror(File *f, U32 off, int code, const char *fmt, va_list ap);
/* A diagnostic without a source file (driver errors): "w: error: msg". */
void diag_plain(const char *fmt, ...);

/* Between diag_buffer_begin and diag_buffer_flush, diagnostics are kept
 * (in a temporary file) and then printed sorted by (file id, offset), so
 * that the order does not depend on the order in which declarations were
 * checked.  The flush applies diag.report.syntax_first: if any lexical or
 * syntax error (E01xx, E02xx) was reported, only those are printed, the
 * first one of each file. */
void diag_buffer_begin(void);
void diag_buffer_flush(void);
/* Number of lexical/syntax errors reported since diag_buffer_begin. */
extern unsigned long diag_syntax_errors;
/* E0001 for a [later] construct recognised from the syntax alone (spec
 * v0.later.syntactic): if any is reported and there is no syntax error, the
 * flush keeps only these. */
void diag_later(File *f, U32 off, const char *msg);
extern unsigned long diag_later_errors;

#endif
