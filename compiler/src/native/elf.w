// native/elf.w: the ELF64 file of the static executable: the file header,
// the program headers (one PT_LOAD segment, read + execute, at BASE; a
// PT_GNU_STACK header for a non-executable stack) and, after the loaded
// part, a symbol table with its section headers (the kernel needs none).

// Writes the headers into out[0 .. CODE_OFF); filesz is the whole file,
// mapped at BASE.
write_elf :: fn(out: []u8, entry: u64, filesz: u64) {
    // e_ident
    out[0] = 0x7F
    out[1] = 'E'
    out[2] = 'L'
    out[3] = 'F'
    out[4] = 2          // ELFCLASS64
    out[5] = 1          // little-endian
    out[6] = 1          // EV_CURRENT
    out[7] = 0          // System V ABI
    put_u16(out, 16, 2)                 // ET_EXEC
    put_u16(out, 18, 183)               // EM_AARCH64
    put_u32(out, 20, 1)                 // e_version
    put_u64(out, 24, entry)
    put_u64(out, 32, 64)                // e_phoff
    put_u64(out, 40, 0)                 // e_shoff
    put_u32(out, 48, 0)                 // e_flags
    put_u16(out, 52, 64)                // e_ehsize
    put_u16(out, 54, 56)                // e_phentsize
    put_u16(out, 56, 2)                 // e_phnum
    put_u16(out, 58, 64)                // e_shentsize
    put_u16(out, 60, 0)                 // e_shnum
    put_u16(out, 62, 0)                 // e_shstrndx
    // PT_LOAD: everything, R + X
    p := 64
    put_u32(out, p, 1)
    put_u32(out, p + 4, 5)              // PF_R | PF_X
    put_u64(out, p + 8, 0)              // p_offset
    put_u64(out, p + 16, BASE)          // p_vaddr
    put_u64(out, p + 24, BASE)          // p_paddr
    put_u64(out, p + 32, filesz)
    put_u64(out, p + 40, filesz)
    put_u64(out, p + 48, 0x10000)       // p_align (64 KiB: any page size)
    // PT_GNU_STACK: RW
    p = 64 + 56
    put_u32(out, p, 0x6474E551)
    put_u32(out, p + 4, 6)              // PF_R | PF_W
    for i in 8..56 { out[p + i] = 0 }
    put_u64(out, p + 48, 16)
}

put_u16 :: fn(b: []u8, at: int, x: u16) {
    b[at] = truncate(u8, x)
    b[at + 1] = truncate(u8, x >> 8)
}

// The non-loaded tail of the file: a symbol table of the functions (for
// debuggers and profilers, mem.target.frame_pointers), its string table,
// the section-name table and the section headers (.text, .symtab, .strtab,
// .shstrtab).  base is the tail's file offset; returns the file offset of
// the section headers.
symbols :: fn(g: *Gen, b: *Buf, base: int, code_addr: u64) -> int {
    a := g.a
    m := g.m
    // .strtab
    strtab: Buf
    defer vec.free(&strtab, a)
    vec.push(&strtab, a, 0)
    // .symtab
    sym: Buf
    defer vec.free(&sym, a)
    for i in 0..24 { vec.push(&sym, a, 0) }
    nsym := 1
    add_sym(g, &sym, &strtab, "_start", code_addr + cast(u64, g.w_start) * 4, cast(u64, g.w_memmove - g.w_start) * 4)
    add_sym(g, &sym, &strtab, "w_memmove", code_addr + cast(u64, g.w_memmove) * 4, cast(u64, g.w_memset - g.w_memmove) * 4)
    first := cast(i64, g.code.n)
    if g.p.funcs.n > 0 { first = g.fentry.items[cast(int, g.p.funcs.items[0])] }
    // the trace wrappers that were emitted, in order, after memset
    ends: [5]i64
    names := [4]string.{ "w_tr_ret", "w_tr_exit", "w_tr_enter", "w_tr_release" }
    nw := 0
    for w in 0..4 {
        if g.w_tr[w] > 0 {
            ends[nw] = g.w_tr[w]
            nw += 1
        }
    }
    ends[nw] = first
    add_sym(g, &sym, &strtab, "w_memset", code_addr + cast(u64, g.w_memset) * 4, cast(u64, ends[0] - g.w_memset) * 4)
    nsym += 3
    k := 0
    for w in 0..4 {
        if g.w_tr[w] > 0 {
            add_sym(g, &sym, &strtab, names[w], code_addr + cast(u64, g.w_tr[w]) * 4, cast(u64, ends[k + 1] - g.w_tr[w]) * 4)
            nsym += 1
            k += 1
        }
    }
    for i in 0..g.p.funcs.n {
        f := g.p.funcs.items[i]
        e := g.fentry.items[cast(int, f)]
        next := cast(i64, g.code.n)
        if i + 1 < g.p.funcs.n { next = g.fentry.items[cast(int, g.p.funcs.items[i + 1])] }
        add_sym(g, &sym, &strtab, m.funcs.items[cast(int, f)].name, code_addr + cast(u64, e) * 4, cast(u64, next - e) * 4)
        nsym += 1
    }
    shstr := "\0.text\0.symtab\0.strtab\0.shstrtab\0"
    // layout: symtab (8-aligned), strtab, shstrtab, section headers (8-aligned)
    pad_to(b, a, base, 8)
    sym_off := base + b.n
    for x in vec.view(&sym) { vec.push(b, a, x) }
    str_off := base + b.n
    for x in vec.view(&strtab) { vec.push(b, a, x) }
    shs_off := base + b.n
    vec.push_str(b, a, shstr)
    pad_to(b, a, base, 8)
    sh_off := base + b.n
    for i in 0..64 { vec.push(b, a, 0) }
    section(b, a, 1, 1, 6, code_addr, cast(int, CODE_OFF), g.code.n * 4, 0, 0, 4, 0)
    section(b, a, 7, 2, 0, 0, sym_off, sym.n, 3, cast(u32, nsym), 8, 24)
    section(b, a, 15, 3, 0, 0, str_off, strtab.n, 0, 0, 1, 0)
    section(b, a, 23, 3, 0, 0, shs_off, len(shstr), 0, 0, 1, 0)
    return sh_off
}

add_sym :: fn(g: *Gen, sym: *Buf, strtab: *Buf, name: string, addr: u64, size: u64) {
    a := g.a
    off := strtab.n
    vec.push_str(strtab, a, name)
    vec.push(strtab, a, 0)
    t: [24]u8
    put_u32(t[..], 0, cast(u32, off))
    t[4] = 2            // STB_LOCAL, STT_FUNC
    t[6] = 1            // section 1 (.text)
    put_u64(t[..], 8, addr)
    put_u64(t[..], 16, size)
    for x in t { vec.push(sym, a, x) }
}

pad_to :: fn(b: *Buf, a: *Allocator, base: int, al: int) {
    while (base + b.n) % al != 0 { vec.push(b, a, 0) }
}

section :: fn(b: *Buf, a: *Allocator, name: u32, ty: u32, flags: u64, addr: u64, off: int, size: int,
              link: u32, info: u32, al: u64, ent: u64) {
    t: [64]u8
    put_u32(t[..], 0, name)
    put_u32(t[..], 4, ty)
    put_u64(t[..], 8, flags)
    put_u64(t[..], 16, addr)
    put_u64(t[..], 24, cast(u64, off))
    put_u64(t[..], 32, cast(u64, size))
    put_u32(t[..], 40, link)
    put_u32(t[..], 44, info)
    put_u64(t[..], 48, al)
    put_u64(t[..], 56, ent)
    for x in t { vec.push(b, a, x) }
}
