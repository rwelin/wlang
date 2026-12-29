/* load.c - loading the module graph (spec 11): directories, files, imports,
 * and the module-scope symbol tables. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "checkint.h"
#include "lexer.h"
#include "osdir.h"

Prog prog;
double load_seconds;      /* time spent reading, lexing and parsing */
unsigned long load_lines; /* source lines loaded */

/* ---- strings and paths ---- */

static char *str_dup(const char *s)
{
    size_t n = strlen(s);
    char *p = (char *)xmalloc(n + 1);
    memcpy(p, s, n + 1);
    return p;
}

static char *path_join(const char *a, const char *b)
{
    size_t na = strlen(a), nb = strlen(b);
    char *p = (char *)xmalloc(na + nb + 2);
    memcpy(p, a, na);
    if (na && a[na - 1] != '/')
        p[na++] = '/';
    memcpy(p + na, b, nb + 1);
    return p;
}

/* Removes "." segments, empty segments and "x/.." pairs.  Keeps a leading
 * '/' and leading ".." segments.  Returns a malloc'd string ("." if empty). */
char *path_normalize(const char *in)
{
    size_t n = strlen(in), i = 0, nseg = 0, k;
    char *buf = (char *)xmalloc(n + 2), *out = (char *)xmalloc(n + 3);
    const char **segs = (const char **)xmalloc((n / 2 + 2) * sizeof(char *));
    int abs = in[0] == '/';
    char *o;
    memcpy(buf, in, n + 1);
    while (i < n) {
        size_t s;
        while (i < n && buf[i] == '/')
            i++;
        if (i >= n)
            break;
        s = i;
        while (i < n && buf[i] != '/')
            i++;
        buf[i] = 0;
        i++;
        if (strcmp(buf + s, ".") == 0)
            continue;
        if (strcmp(buf + s, "..") == 0 && nseg > 0 && strcmp(segs[nseg - 1], "..") != 0) {
            nseg--;
            continue;
        }
        if (strcmp(buf + s, "..") == 0 && abs)
            continue;
        segs[nseg++] = buf + s;
    }
    o = out;
    if (abs)
        *o++ = '/';
    for (k = 0; k < nseg; k++) {
        size_t l = strlen(segs[k]);
        if (k)
            *o++ = '/';
        memcpy(o, segs[k], l);
        o += l;
    }
    if (o == out)
        *o++ = '.';
    *o = 0;
    free(buf);
    free((void *)segs);
    return out;
}

static char *path_dirname(const char *p)
{
    const char *slash = strrchr(p, '/');
    char *r;
    if (!slash)
        return str_dup(".");
    if (slash == p)
        return str_dup("/");
    r = (char *)xmalloc((size_t)(slash - p) + 1);
    memcpy(r, p, (size_t)(slash - p));
    r[slash - p] = 0;
    return r;
}

/* ---- module scope ---- */

static U32 mhash(U32 module, U32 name)
{
    U32 h = (module * 2654435761UL) ^ (name * 40503UL);
    h ^= h >> 13;
    return h & 0xFFFFFFFFUL;
}

static void mtab_insert_raw(U32 s)
{
    U32 i = mhash(prog.syms[s].module, prog.syms[s].name) & prog.mtmask;
    while (prog.mtab[i])
        i = (i + 1) & prog.mtmask;
    prog.mtab[i] = s;
}

static void mtab_grow(void)
{
    U32 *old = prog.mtab, oldmask = prog.mtmask, i;
    prog.mtmask = prog.mtmask ? prog.mtmask * 2 + 1 : 1023;
    prog.mtab = (U32 *)xmalloc((prog.mtmask + 1) * sizeof(U32));
    memset(prog.mtab, 0, (prog.mtmask + 1) * sizeof(U32));
    if (old) {
        for (i = 0; i <= oldmask; i++)
            if (old[i])
                mtab_insert_raw(old[i]);
        free(old);
    }
}

U32 mod_lookup(U32 module, U32 name)
{
    U32 i, s;
    if (!prog.mtab)
        return 0;
    i = mhash(module, name) & prog.mtmask;
    while ((s = prog.mtab[i]) != 0) {
        if (prog.syms[s].module == module && prog.syms[s].name == name)
            return s;
        i = (i + 1) & prog.mtmask;
    }
    return 0;
}

static void mod_insert(U32 s)
{
    if ((prog.mtcount + 1) * 2 > prog.mtmask)
        mtab_grow();
    mtab_insert_raw(s);
    prog.mtcount++;
}

const char *module_display(U32 m)
{
    return prog.mods[m].path[0] ? prog.mods[m].path : "main";
}

/* ---- modules and files ---- */

static U32 add_module(const char *canon, const char *dir, int is_std)
{
    Module *m;
    if (prog.nmods == prog.capmods)
        prog.mods = (Module *)grow_array(prog.mods, &prog.capmods, prog.nmods + 1, sizeof(Module));
    m = &prog.mods[prog.nmods];
    memset(m, 0, sizeof *m);
    m->path = str_dup(canon);
    m->dir = path_normalize(dir);
    m->is_std = is_std;
    return prog.nmods++;
}

static U32 find_module_dir(const char *dir)
{
    U32 i;
    char *nd = path_normalize(dir);
    for (i = 0; i < prog.nmods; i++) {
        if (strcmp(prog.mods[i].dir, nd) == 0) {
            free(nd);
            return i + 1;
        }
    }
    free(nd);
    return 0;
}

/* diag.loc.path: relative to the project directory; std files as
 * std/<module>/<file>.w. */
static char *display_path(const char *path, U32 module)
{
    const char *base = strrchr(path, '/');
    char *np, *r;
    size_t rl;
    base = base ? base + 1 : path;
    if (prog.mods[module].is_std)
        return path_join(prog.mods[module].path, base);
    np = path_normalize(path);
    rl = strlen(prog.proj_root);
    if (strcmp(prog.proj_root, ".") == 0 && np[0] != '/' && strncmp(np, "../", 3) != 0)
        return np;
    if (strncmp(np, prog.proj_root, rl) == 0 && np[rl] == '/') {
        r = str_dup(np + rl + 1);
        free(np);
        return r;
    }
    return np;
}

static U32 add_file(const char *path, U32 module)
{
    File *f = (File *)xmalloc(sizeof(File));
    U32 id;
    memset(f, 0, sizeof *f);
    if (prog.nfiles == prog.capfiles) {
        prog.files = (File **)grow_array(prog.files, &prog.capfiles, prog.nfiles + 1, sizeof(File *));
        prog.file_module = (U32 *)xrealloc(prog.file_module, prog.capfiles * sizeof(U32));
    }
    id = prog.nfiles++;
    prog.files[id] = f;
    prog.file_module[id] = module;
    f->path = str_dup(path);
    f->dpath = display_path(f->path, module);
    return id;
}

/* spec v0.later.syntactic: E0001 at every [later] construct that the syntax
 * alone identifies (nested ones included). */
static void report_later(File *f)
{
    U32 n;
    for (n = 1; n < f->ast.nnodes; n++) {
        const char *what;
        switch (f->ast.nodes[n].kind) {
        case N_PARALLEL: what = "'parallel for' is not supported in v0"; break;
        case N_TASKS: what = "'parallel' task blocks are not supported in v0"; break;
        case N_UNCHECKED: what = "'#unchecked' is not supported in v0"; break;
        case N_INSERT: what = "'#insert' is not supported in v0"; break;
        case N_HASH_SYSTEM: what = "'#system' is not supported in v0"; break;
        case N_EXPORT: what = "'#export' is not supported in v0"; break;
        default: continue;
        }
        diag_later(f, f->toks[ast_first_tok(&f->ast, n)].off, what);
    }
}

/* Reads, lexes and parses one file. */
static void load_file(U32 id)
{
    File *f = prog.files[id];
    U8 *data;
    U32 len, i;
    const char *path = f->path, *dpath = f->dpath;
    clock_t t0 = clock();
    if (!read_file(path, &data, &len)) {
        diag_plain("cannot read %s", path);
        f->broken = 1;
        f->src = 0;
        return;
    }
    file_init(f, path, data, len);
    f->dpath = dpath;
    f->id = id;
    if (!lex_file(&prog.ctx, f) || !parse_file(&prog.ctx, f))
        f->broken = 1;
    else
        report_later(f);
    for (i = 0; i < len; i++)
        if (data[i] == '\n')
            load_lines++;
    load_seconds += (double)(clock() - t0) / (double)CLOCKS_PER_SEC;
}

/* Loads every .w file of directory dir into module m.  Returns the number
 * of files (0 if none or not a directory). */
static U32 load_dir_files(U32 m, const char *dir)
{
    char **names;
    U32 n, i;
    if (!os_list_w_files(dir, &names, &n))
        return 0;
    prog.mods[m].first_file = prog.nfiles;
    for (i = 0; i < n; i++) {
        char *p = path_join(prog.mods[m].dir, names[i]);
        load_file(add_file(p, m));
        free(p);
    }
    prog.mods[m].nfiles = n;
    os_free_list(names, n);
    return n;
}

static int valid_import_path(Str s)
{
    U32 i, seglen = 0;
    if (s.len == 0)
        return 0;
    for (i = 0; i < s.len; i++) {
        char c = s.p[i];
        if (c == '/') {
            if (seglen == 0)
                return 0;
            seglen = 0;
        } else if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_') {
            seglen++;
        } else {
            return 0;
        }
    }
    return seglen > 0;
}

/* Resolves an import path to a module index (loading it if new).  Returns
 * U32_MAX after reporting an error. */
static U32 resolve_import(U32 from_file, U32 node, Str path)
{
    File *f = prog.files[from_file];
    U32 off = f->toks[f->ast.nodes[node].tok + 1].off, m, from = prog.file_module[from_file];
    char *rel, *dir, *canon;
    int is_std;
    if (!valid_import_path(path)) {
        diag_error(f, off, 318, "invalid import path \"%.*s\" (segments of [a-z0-9_] separated by '/')",
                   (int)path.len, path.p);
        return U32_MAX;
    }
    if (path.len == 4 && memcmp(path.p, "main", 4) == 0) {
        /* mod.import.main: the canonical path of the root module */
        diag_error(f, off, 318, "invalid import path \"main\" (reserved for the root module)");
        return U32_MAX;
    }
    rel = (char *)xmalloc(path.len + 1);
    memcpy(rel, path.p, path.len);
    rel[path.len] = 0;
    is_std = strcmp(rel, "std") == 0 || strncmp(rel, "std/", 4) == 0;
    if (is_std)
        dir = path_join(prog.std_root, rel[3] ? rel + 4 : "");
    else
        dir = path_join(prog.proj_root, rel);
    canon = rel;
    m = find_module_dir(dir);
    if (m) {
        m--;
        if (m == from) {
            diag_error(f, off, 320, "module \"%s\" imports itself", canon);
            free(dir);
            free(rel);
            return U32_MAX;
        }
        free(dir);
        free(rel);
        return m;
    }
    m = add_module(canon, dir, is_std);
    if (load_dir_files(m, prog.mods[m].dir) == 0) {
        diag_error(f, off, 319, "cannot import \"%s\": %s is not a directory containing .w files",
                   canon, prog.mods[m].dir);
        prog.mods[m].first_file = prog.nfiles;
        free(dir);
        free(rel);
        return U32_MAX;
    }
    free(dir);
    free(rel);
    return m;
}

U32 sym_alloc(void)
{
    if (prog.nsyms == prog.capsyms)
        prog.syms = (Sym *)grow_array(prog.syms, &prog.capsyms, prog.nsyms + 1, sizeof(Sym));
    memset(&prog.syms[prog.nsyms], 0, sizeof(Sym));
    return prog.nsyms++;
}

static void loc_of(U32 file, U32 off, char *buf)
{
    U32 line, col;
    file_linecol(prog.files[file], off, &line, &col);
    sprintf(buf, "%.200s:%lu:%lu", FILE_DPATH(prog.files[file]), (unsigned long)line, (unsigned long)col);
}

/* Creates the module-scope symbols of module m and loads imported modules. */
static void collect_module(U32 m)
{
    U32 fi;
    for (fi = prog.mods[m].first_file; fi < prog.mods[m].first_file + prog.mods[m].nfiles; fi++) {
        File *f = prog.files[fi];
        U32 decls, i;
        if (f->broken)
            continue;
        decls = f->ast.nodes[f->ast.root].a;
        for (i = 0; i < AST_LIST_LEN(&f->ast, decls); i++) {
            U32 d = AST_LIST_AT(&f->ast, decls, i), s, name, prev;
            Node *nd = &f->ast.nodes[d];
            if (nd->kind == N_INSERT)
                continue;   /* reported by report_later */
            if (nd->kind == N_TEST) {
                s = sym_alloc();
                prog.syms[s].kind = SK_TEST;
                prog.syms[s].module = m;
                prog.syms[s].file = fi;
                prog.syms[s].node = d;
                prog.syms[s].tok = nd->tok;
                if (prog.ntests == prog.captests)
                    prog.tests = (U32 *)grow_array(prog.tests, &prog.captests, prog.ntests + 1, sizeof(U32));
                prog.tests[prog.ntests++] = s;
                continue;
            }
            /* N_CONST */
            name = f->toks[nd->a].aux;
            s = sym_alloc();
            nd = &f->ast.nodes[d];
            prog.syms[s].kind = SK_CONST;
            prog.syms[s].flags = SF_GLOBAL | ((nd->flags & DECL_PUB) ? SF_PUB : 0);
            prog.syms[s].name = name;
            prog.syms[s].module = m;
            prog.syms[s].file = fi;
            prog.syms[s].node = d;
            prog.syms[s].tok = nd->a;
            if (name == ck.names_blank) {
                prog.syms[s].flags |= SF_BLANK;
            } else if (name < prog.univ_cap && prog.univ[name] &&
                       !(m == prog.core_module &&
                         (name == ck.names_system || name == ck.names_allocator || name == ck.names_nodetail)) &&
                       !(prog.mods[m].is_std && strcmp(prog.mods[m].path, "std/c") == 0)) {
                diag_error(f, f->toks[nd->a].off, 303, "'%s' is a predeclared name and cannot be declared at module scope",
                           intern_str(&prog.ctx.names, name).p);
                prog.syms[s].state = SS_ERROR;
            } else if ((prev = mod_lookup(m, name)) != 0) {
                char where[256];
                loc_of(prog.syms[prev].file, prog.files[prog.syms[prev].file]->toks[prog.syms[prev].tok].off, where);
                diag_error(f, f->toks[nd->a].off, 302, "'%s' is already declared in this module (at %s)",
                           intern_str(&prog.ctx.names, name).p, where);
                prog.syms[s].state = SS_ERROR;
            } else {
                mod_insert(s);
            }
            if (f->ast.nodes[nd->c].kind == N_IMPORT) {
                U32 target;
                prog.syms[s].kind = SK_IMPORT;
                if (nd->b) {
                    diag_error(f, f->toks[ast_first_tok(&f->ast, nd->b)].off, 321, "an import cannot have a type annotation");
                    prog.syms[s].state = SS_ERROR;
                    continue;
                }
                target = resolve_import(fi, nd->c, f->strs[f->ast.nodes[nd->c].a]);
                /* the module array may have moved; f stays valid */
                if (target == U32_MAX) {
                    prog.syms[s].state = SS_ERROR;
                } else {
                    prog.syms[s].val = target;
                    prog.syms[s].state = SS_DONE;
                }
            }
        }
    }
}

int load_program(const CheckOptions *opt)
{
    U32 m, root;
    char *dir;
    int isdir = os_is_dir(opt->path);
    if (isdir)
        dir = str_dup(opt->path);
    else
        dir = path_dirname(opt->path);
    prog.proj_root = opt->proj_root ? path_normalize(opt->proj_root) : path_normalize(dir);
    prog.std_root = path_normalize(opt->std_root);
    {
        /* a module of the standard library checked directly keeps its name */
        char *nd = path_normalize(dir);
        size_t sl = strlen(prog.std_root);
        if (isdir && strncmp(nd, prog.std_root, sl) == 0 && nd[sl] == '/') {
            char *canon = (char *)xmalloc(strlen(nd + sl) + 4);
            sprintf(canon, "std%s", nd + sl);
            root = add_module(canon, dir, 1);
            free(canon);
        } else {
            root = add_module("", dir, 0);
        }
        free(nd);
    }
    if (isdir) {
        if (load_dir_files(root, prog.mods[root].dir) == 0) {
            diag_plain("no .w files in directory %s", opt->path);
            free(dir);
            return 0;
        }
    } else {
        char *p = path_normalize(opt->path);
        prog.mods[root].first_file = prog.nfiles;
        prog.mods[root].nfiles = 1;
        load_file(add_file(p, root));
        free(p);
    }
    free(dir);
    /* std/core is always part of the program (System, Allocator) */
    {
        char *cdir = path_join(prog.std_root, "core");
        U32 c = find_module_dir(cdir);
        if (c) {
            prog.core_module = c - 1;
        } else {
            prog.core_module = add_module("std/core", cdir, 1);
            if (load_dir_files(prog.core_module, prog.mods[prog.core_module].dir) == 0) {
                diag_plain("cannot find std/core in %s (set the std root with --std)", prog.std_root);
                free(cdir);
                return 0;
            }
        }
        free(cdir);
    }
    for (m = 0; m < prog.nmods; m++)
        collect_module(m);
    return 1;
}
