/* osdir.h - the one platform hook of stage0: listing a directory.
 *
 * Standard C89 has no way to enumerate a directory, but modules are
 * directories (spec 11.1).  By default this uses POSIX opendir/readdir (the
 * same choice as the C target's runtime, spec 14.13); compile with
 * -DW_NO_POSIX to use a fallback that runs "ls" through system() and reads
 * its output from a temporary file (C89 library only).
 */
#ifndef W_OSDIR_H
#define W_OSDIR_H

#include "base.h"

/* Lists the regular entries of dir whose names end in ".w", sorted
 * byte-wise.  Returns 1 if dir could be opened as a directory (possibly with
 * no matching entries), else 0.  *names is a malloc'd array of malloc'd
 * strings; free with os_free_list. */
int os_list_w_files(const char *dir, char ***names, U32 *n);
void os_free_list(char **names, U32 n);

/* 1 if path names a directory. */
int os_is_dir(const char *path);

#endif
