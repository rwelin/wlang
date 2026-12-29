// native/elf.w: the ELF64 file header and program headers of the static
// executable (one PT_LOAD segment, read + execute, at BASE; a PT_GNU_STACK
// header for a non-executable stack).  No section headers: the kernel needs
// none.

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
