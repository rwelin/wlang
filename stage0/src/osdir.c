/* osdir.c - see osdir.h. */
#ifndef W_NO_POSIX
#define _POSIX_C_SOURCE 200112L
#include <sys/types.h>
#include <sys/stat.h>
#include <dirent.h>
#include <time.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>
#include "osdir.h"
#include "u64.h"

static int ends_w(const char *s)
{
    size_t n = strlen(s);
    return n > 2 && s[n - 2] == '.' && s[n - 1] == 'w' && s[0] != '.';
}

static int cmp_str(const void *a, const void *b)
{
    return strcmp(*(char *const *)a, *(char *const *)b);
}

static char *dupstr(const char *s)
{
    size_t n = strlen(s);
    char *p = (char *)xmalloc(n + 1);
    memcpy(p, s, n + 1);
    return p;
}

static void add_name(char ***names, U32 *n, U32 *cap, const char *s)
{
    if (*n == *cap)
        *names = (char **)grow_array(*names, cap, *n + 1, sizeof(char *));
    (*names)[(*n)++] = dupstr(s);
}

void os_free_list(char **names, U32 n)
{
    U32 i;
    for (i = 0; i < n; i++)
        free(names[i]);
    free(names);
}

#ifndef W_NO_POSIX

int os_is_dir(const char *path)
{
    struct stat st;
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
}

void os_make_executable(const char *path)
{
    struct stat st;
    if (stat(path, &st) == 0)
        chmod(path, st.st_mode | (st.st_mode & 0444) >> 2);
}

int os_list_w_files(const char *dir, char ***names, U32 *n)
{
    DIR *d = opendir(dir);
    struct dirent *e;
    U32 cap = 0;
    *names = 0;
    *n = 0;
    if (!d)
        return 0;
    while ((e = readdir(d)) != 0) {
        if (ends_w(e->d_name)) {
            /* skip subdirectories that happen to end in .w */
            size_t dl = strlen(dir), nl = strlen(e->d_name);
            char *full = (char *)xmalloc(dl + nl + 2);
            memcpy(full, dir, dl);
            full[dl] = '/';
            memcpy(full + dl + 1, e->d_name, nl + 1);
            if (!os_is_dir(full))
                add_name(names, n, &cap, e->d_name);
            free(full);
        }
    }
    closedir(d);
    if (*n)
        qsort(*names, *n, sizeof(char *), cmp_str);
    return 1;
}

int os_list_dir(const char *dir, char ***names, U32 *n)
{
    DIR *d = opendir(dir);
    struct dirent *e;
    U32 cap = 0;
    *names = 0;
    *n = 0;
    if (!d)
        return 0;
    while ((e = readdir(d)) != 0)
        if (strcmp(e->d_name, ".") != 0 && strcmp(e->d_name, "..") != 0)
            add_name(names, n, &cap, e->d_name);
    closedir(d);
    if (*n)
        qsort(*names, *n, sizeof(char *), cmp_str);
    return 1;
}

static U64 ns_of(struct timespec *ts)
{
    U64 r = u64_from_ul((unsigned long)ts->tv_sec);
    r = u64_mul(r, u64_from_ul(1000000000UL));
    return u64_add(r, u64_from_ul((unsigned long)ts->tv_nsec));
}

U64 os_monotonic_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ns_of(&ts);
}

U64 os_wall_ns(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return ns_of(&ts);
}

#else /* W_NO_POSIX: C89 library only */

void os_make_executable(const char *path)
{
    (void)path;
}

static int run_ls(const char *opts, const char *dir, char ***names, U32 *n)
{
    char tmp[L_tmpnam + 1], *cmd;
    FILE *f;
    char line[4096];
    U32 cap = 0;
    int rc;
    *names = 0;
    *n = 0;
    if (!tmpnam(tmp))
        return 0;
    cmd = (char *)xmalloc(strlen(dir) + strlen(tmp) + 64);
    sprintf(cmd, "ls %s '%s' > '%s' 2>/dev/null", opts, dir, tmp);
    rc = system(cmd);
    free(cmd);
    f = fopen(tmp, "r");
    if (!f)
        return 0;
    while (fgets(line, sizeof line, f)) {
        size_t l = strlen(line);
        while (l && (line[l - 1] == '\n' || line[l - 1] == '\r'))
            line[--l] = 0;
        add_name(names, n, &cap, line);
    }
    fclose(f);
    remove(tmp);
    return rc == 0;
}

int os_is_dir(const char *path)
{
    char **names;
    U32 n;
    int ok = run_ls("-1d", path, &names, &n) && n == 1;
    char *p;
    if (ok) {
        /* "ls -1dp" would mark directories; keep to plain options and test
         * by listing the directory itself */
        os_free_list(names, n);
        p = (char *)xmalloc(strlen(path) + 3);
        sprintf(p, "%s/.", path);
        ok = run_ls("-1d", p, &names, &n) && n == 1;
        free(p);
    }
    if (names)
        os_free_list(names, n);
    return ok;
}

int os_list_w_files(const char *dir, char ***names, U32 *n)
{
    char **all;
    U32 nall, i, cap = 0;
    *names = 0;
    *n = 0;
    if (!os_is_dir(dir))
        return 0;
    if (!run_ls("-1", dir, &all, &nall))
        return 0;
    for (i = 0; i < nall; i++)
        if (ends_w(all[i]))
            add_name(names, n, &cap, all[i]);
    os_free_list(all, nall);
    if (*n)
        qsort(*names, *n, sizeof(char *), cmp_str);
    return 1;
}

int os_list_dir(const char *dir, char ***names, U32 *n)
{
    *names = 0;
    *n = 0;
    if (!os_is_dir(dir))
        return 0;
    if (!run_ls("-1", dir, names, n))
        return 0;
    if (*n)
        qsort(*names, *n, sizeof(char *), cmp_str);
    return 1;
}

U64 os_monotonic_ns(void)
{
    double s = (double)clock() / CLOCKS_PER_SEC;
    return u64_make((unsigned long)(s * 1e9 / 4294967296.0),
                    (unsigned long)fmod(s * 1e9, 4294967296.0));
}

U64 os_wall_ns(void)
{
    double s = (double)time(0);
    return u64_make((unsigned long)(s * 1e9 / 4294967296.0),
                    (unsigned long)fmod(s * 1e9, 4294967296.0));
}

#endif
