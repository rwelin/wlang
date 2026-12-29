// native/a64.w: encodings of the A64 instructions the native backend uses
// (Arm ARM, "A64 instruction set encoding").  Every function returns one
// 32-bit instruction word; registers are numbers 0..31, where 31 is SP or
// XZR depending on the instruction (as in the architecture).  `sf` selects
// the 64-bit form (1) or the 32-bit form (0).  Immediates must be in range;
// the callers (func.w) check encodability first.

pub SP  : u32 : 31
pub XZR : u32 : 31
pub FP  : u32 : 29
pub LR  : u32 : 30
pub IP0 : u32 : 16
pub IP1 : u32 : 17

// Condition codes.
pub EQ : u32 : 0
pub NE : u32 : 1
pub HS : u32 : 2
pub LO : u32 : 3
pub MI : u32 : 4
pub PL : u32 : 5
pub VS : u32 : 6
pub VC : u32 : 7
pub HI : u32 : 8
pub LS : u32 : 9
pub GE : u32 : 10
pub LT : u32 : 11
pub GT : u32 : 12
pub LE : u32 : 13
pub AL : u32 : 14

pub invert :: fn(c: u32) -> u32 { return c ^ 1 }

// Shift kinds of the shifted-register forms.
pub LSL : u32 : 0
pub LSR : u32 : 1
pub ASR : u32 : 2

// ---- moves -------------------------------------------------------------------------------

pub movz :: fn(sf: u32, rd: u32, imm: u32, hw: u32) -> u32 { return 0x52800000 | sf << 31 | hw << 21 | (imm & 0xFFFF) << 5 | rd }
pub movn :: fn(sf: u32, rd: u32, imm: u32, hw: u32) -> u32 { return 0x12800000 | sf << 31 | hw << 21 | (imm & 0xFFFF) << 5 | rd }
pub movk :: fn(sf: u32, rd: u32, imm: u32, hw: u32) -> u32 { return 0x72800000 | sf << 31 | hw << 21 | (imm & 0xFFFF) << 5 | rd }

// mov rd, rm (ORR rd, XZR, rm); not for SP.
pub mov :: fn(sf: u32, rd: u32, rm: u32) -> u32 { return 0x2A0003E0 | sf << 31 | rm << 16 | rd }

// mov rd, sp / mov sp, rn (ADD rd, rn, #0).
pub mov_sp :: fn(rd: u32, rn: u32) -> u32 { return addi(1, rd, rn, 0, 0) }

// ---- arithmetic --------------------------------------------------------------------------

// add/sub (immediate): imm 0..4095, optionally shifted left by 12.
pub addi :: fn(sf: u32, rd: u32, rn: u32, imm: u32, sh12: u32) -> u32 { return 0x11000000 | sf << 31 | sh12 << 22 | (imm & 0xFFF) << 10 | rn << 5 | rd }
pub subi :: fn(sf: u32, rd: u32, rn: u32, imm: u32, sh12: u32) -> u32 { return 0x51000000 | sf << 31 | sh12 << 22 | (imm & 0xFFF) << 10 | rn << 5 | rd }
pub addsi :: fn(sf: u32, rd: u32, rn: u32, imm: u32, sh12: u32) -> u32 { return 0x31000000 | sf << 31 | sh12 << 22 | (imm & 0xFFF) << 10 | rn << 5 | rd }
pub subsi :: fn(sf: u32, rd: u32, rn: u32, imm: u32, sh12: u32) -> u32 { return 0x71000000 | sf << 31 | sh12 << 22 | (imm & 0xFFF) << 10 | rn << 5 | rd }

// add/sub (shifted register).
pub addr :: fn(sf: u32, rd: u32, rn: u32, rm: u32, sh: u32, amt: u32) -> u32 { return 0x0B000000 | sf << 31 | sh << 22 | rm << 16 | amt << 10 | rn << 5 | rd }
pub subr :: fn(sf: u32, rd: u32, rn: u32, rm: u32, sh: u32, amt: u32) -> u32 { return 0x4B000000 | sf << 31 | sh << 22 | rm << 16 | amt << 10 | rn << 5 | rd }
pub addsr :: fn(sf: u32, rd: u32, rn: u32, rm: u32, sh: u32, amt: u32) -> u32 { return 0x2B000000 | sf << 31 | sh << 22 | rm << 16 | amt << 10 | rn << 5 | rd }
pub subsr :: fn(sf: u32, rd: u32, rn: u32, rm: u32, sh: u32, amt: u32) -> u32 { return 0x6B000000 | sf << 31 | sh << 22 | rm << 16 | amt << 10 | rn << 5 | rd }

// add/sub (extended register, UXTX = LSL): the forms that accept SP as rn
// (and rd for add/sub).
pub addx :: fn(rd: u32, rn: u32, rm: u32) -> u32 { return 0x8B206000 | rm << 16 | rn << 5 | rd }
pub subx :: fn(rd: u32, rn: u32, rm: u32) -> u32 { return 0xCB206000 | rm << 16 | rn << 5 | rd }
pub subsx :: fn(rd: u32, rn: u32, rm: u32) -> u32 { return 0xEB206000 | rm << 16 | rn << 5 | rd }

// cmp rn, rm / cmp rn, #imm / cmn rn, #imm
pub cmp :: fn(sf: u32, rn: u32, rm: u32) -> u32 { return subsr(sf, XZR, rn, rm, 0, 0) }
pub cmpi :: fn(sf: u32, rn: u32, imm: u32) -> u32 { return subsi(sf, XZR, rn, imm, 0) }
pub cmni :: fn(sf: u32, rn: u32, imm: u32) -> u32 { return addsi(sf, XZR, rn, imm, 0) }

// Logical (shifted register).
pub andr :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x0A000000 | sf << 31 | rm << 16 | rn << 5 | rd }
pub bicr :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x0A200000 | sf << 31 | rm << 16 | rn << 5 | rd }
pub orrr :: fn(sf: u32, rd: u32, rn: u32, rm: u32, sh: u32, amt: u32) -> u32 { return 0x2A000000 | sf << 31 | sh << 22 | rm << 16 | amt << 10 | rn << 5 | rd }
pub ornr :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x2A200000 | sf << 31 | rm << 16 | rn << 5 | rd }
pub eorr :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x4A000000 | sf << 31 | rm << 16 | rn << 5 | rd }
pub andsr :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x6A000000 | sf << 31 | rm << 16 | rn << 5 | rd }
pub tst :: fn(sf: u32, rn: u32, rm: u32) -> u32 { return andsr(sf, XZR, rn, rm) }
pub mvn :: fn(sf: u32, rd: u32, rm: u32) -> u32 { return ornr(sf, rd, XZR, rm) }

// Bitfield moves.
pub sbfm :: fn(sf: u32, rd: u32, rn: u32, immr: u32, imms: u32) -> u32 { return 0x13000000 | sf << 31 | sf << 22 | immr << 16 | imms << 10 | rn << 5 | rd }
pub ubfm :: fn(sf: u32, rd: u32, rn: u32, immr: u32, imms: u32) -> u32 { return 0x53000000 | sf << 31 | sf << 22 | immr << 16 | imms << 10 | rn << 5 | rd }
pub sxtb :: fn(rd: u32, rn: u32) -> u32 { return sbfm(1, rd, rn, 0, 7) }
pub sxth :: fn(rd: u32, rn: u32) -> u32 { return sbfm(1, rd, rn, 0, 15) }
pub sxtw :: fn(rd: u32, rn: u32) -> u32 { return sbfm(1, rd, rn, 0, 31) }
pub uxtb :: fn(rd: u32, rn: u32) -> u32 { return ubfm(0, rd, rn, 0, 7) }
pub uxth :: fn(rd: u32, rn: u32) -> u32 { return ubfm(0, rd, rn, 0, 15) }
pub uxtw :: fn(rd: u32, rn: u32) -> u32 { return mov(0, rd, rn) }
pub lsli :: fn(sf: u32, rd: u32, rn: u32, n: u32) -> u32 {
    w: u32 = 32
    if sf == 1 { w = 64 }
    return ubfm(sf, rd, rn, (w - n) % w, w - 1 - n)
}
pub lsri :: fn(sf: u32, rd: u32, rn: u32, n: u32) -> u32 { return ubfm(sf, rd, rn, n, 31 + 32 * sf) }
pub asri :: fn(sf: u32, rd: u32, rn: u32, n: u32) -> u32 { return sbfm(sf, rd, rn, n, 31 + 32 * sf) }

// Data processing (2 and 3 sources).
pub udiv :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1AC00800 | sf << 31 | rm << 16 | rn << 5 | rd }
pub sdiv :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1AC00C00 | sf << 31 | rm << 16 | rn << 5 | rd }
pub lslv :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1AC02000 | sf << 31 | rm << 16 | rn << 5 | rd }
pub lsrv :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1AC02400 | sf << 31 | rm << 16 | rn << 5 | rd }
pub asrv :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1AC02800 | sf << 31 | rm << 16 | rn << 5 | rd }
pub madd :: fn(sf: u32, rd: u32, rn: u32, rm: u32, ra: u32) -> u32 { return 0x1B000000 | sf << 31 | rm << 16 | ra << 10 | rn << 5 | rd }
pub msub :: fn(sf: u32, rd: u32, rn: u32, rm: u32, ra: u32) -> u32 { return 0x1B008000 | sf << 31 | rm << 16 | ra << 10 | rn << 5 | rd }
pub mul :: fn(sf: u32, rd: u32, rn: u32, rm: u32) -> u32 { return madd(sf, rd, rn, rm, XZR) }
pub smulh :: fn(rd: u32, rn: u32, rm: u32) -> u32 { return 0x9B407C00 | rm << 16 | rn << 5 | rd }
pub umulh :: fn(rd: u32, rn: u32, rm: u32) -> u32 { return 0x9BC07C00 | rm << 16 | rn << 5 | rd }

// Conditional select.
pub csel :: fn(sf: u32, rd: u32, rn: u32, rm: u32, cond: u32) -> u32 { return 0x1A800000 | sf << 31 | rm << 16 | cond << 12 | rn << 5 | rd }
pub csinc :: fn(sf: u32, rd: u32, rn: u32, rm: u32, cond: u32) -> u32 { return 0x1A800400 | sf << 31 | rm << 16 | cond << 12 | rn << 5 | rd }
pub csinv :: fn(sf: u32, rd: u32, rn: u32, rm: u32, cond: u32) -> u32 { return 0x5A800000 | sf << 31 | rm << 16 | cond << 12 | rn << 5 | rd }
pub csneg :: fn(sf: u32, rd: u32, rn: u32, rm: u32, cond: u32) -> u32 { return 0x5A800400 | sf << 31 | rm << 16 | cond << 12 | rn << 5 | rd }
pub cset :: fn(rd: u32, cond: u32) -> u32 { return csinc(0, rd, XZR, XZR, invert(cond)) }

// ---- loads and stores --------------------------------------------------------------------

// Opcode bases of the unsigned-offset forms (bit 24 set); the unscaled and
// register-offset forms are derived from them.
pub STRB  : u32 : 0x39000000
pub LDRB  : u32 : 0x39400000
pub LDRSB : u32 : 0x39800000     // to a 64-bit register
pub STRH  : u32 : 0x79000000
pub LDRH  : u32 : 0x79400000
pub LDRSH : u32 : 0x79800000
pub STRW  : u32 : 0xB9000000
pub LDRW  : u32 : 0xB9400000
pub LDRSW : u32 : 0xB9800000
pub STRX  : u32 : 0xF9000000
pub LDRX  : u32 : 0xF9400000
pub STRS  : u32 : 0xBD000000
pub LDRS  : u32 : 0xBD400000
pub STRD  : u32 : 0xFD000000
pub LDRD  : u32 : 0xFD400000
pub STRQ  : u32 : 0x3D800000
pub LDRQ  : u32 : 0x3DC00000

// The access size in bytes of a load/store opcode base.
pub ls_size :: fn(op: u32) -> u32 {
    if op == STRQ || op == LDRQ { return 16 }
    return cast(u32, 1) << (op >> 30)
}

// [rn, #off] with off a multiple of the size, off / size < 4096.
pub ldst :: fn(op: u32, rt: u32, rn: u32, off: u32) -> u32 { return op | (off / ls_size(op)) << 10 | rn << 5 | rt }

// [rn, #off] unscaled, -256 <= off < 256.
pub ldstu :: fn(op: u32, rt: u32, rn: u32, off: i64) -> u32 {
    return (op & ~cast(u32, 0x01000000)) | (bitcast(u32, truncate(i32, off)) & 0x1FF) << 12 | rn << 5 | rt
}

// [rn, #imm]! (pre-index) and [rn], #imm (post-index), -256 <= imm < 256.
pub ldst_pre :: fn(op: u32, rt: u32, rn: u32, imm: i64) -> u32 { return ldstu(op, rt, rn, imm) | 0xC00 }
pub ldst_post :: fn(op: u32, rt: u32, rn: u32, imm: i64) -> u32 { return ldstu(op, rt, rn, imm) | 0x400 }

// [rn, rm] (register offset, no shift).
pub ldstr :: fn(op: u32, rt: u32, rn: u32, rm: u32) -> u32 {
    return (op & ~cast(u32, 0x01000000)) | 0x00206800 | rm << 16 | rn << 5 | rt
}

// Pair forms: X registers (opc 10), D (01, V), Q (10, V).  off is a byte
// offset, a multiple of the register size, scaled to 7 bits.
pub PAIRX : u32 : 0xA8000000
pub PAIRD : u32 : 0x6C000000
pub PAIRQ : u32 : 0xAC000000
pub PAIR_OFF  : u32 : 0x01000000     // signed offset
pub PAIR_PRE  : u32 : 0x01800000
pub PAIR_POST : u32 : 0x00800000
pub PAIR_LOAD : u32 : 0x00400000

pub pair_size :: fn(kind: u32) -> i64 {
    if kind == PAIRQ { return 16 }
    return 8
}

pub ldstp :: fn(kind: u32, mode: u32, load: bool, rt: u32, rt2: u32, rn: u32, off: i64) -> u32 {
    l: u32 = 0
    if load { l = PAIR_LOAD }
    imm := bitcast(u32, truncate(i32, off / pair_size(kind))) & 0x7F
    return kind | mode | l | imm << 15 | rt2 << 10 | rn << 5 | rt
}

// ---- branches ----------------------------------------------------------------------------

// Offsets are in instructions (words), relative to the branch.
pub b :: fn(off: i64) -> u32 { return 0x14000000 | bitcast(u32, truncate(i32, off)) & 0x3FFFFFF }
pub bl :: fn(off: i64) -> u32 { return 0x94000000 | bitcast(u32, truncate(i32, off)) & 0x3FFFFFF }
pub bcond :: fn(cond: u32, off: i64) -> u32 { return 0x54000000 | (bitcast(u32, truncate(i32, off)) & 0x7FFFF) << 5 | cond }
pub cbz :: fn(sf: u32, rt: u32, off: i64) -> u32 { return 0x34000000 | sf << 31 | (bitcast(u32, truncate(i32, off)) & 0x7FFFF) << 5 | rt }
pub cbnz :: fn(sf: u32, rt: u32, off: i64) -> u32 { return 0x35000000 | sf << 31 | (bitcast(u32, truncate(i32, off)) & 0x7FFFF) << 5 | rt }
pub tbz :: fn(rt: u32, bit: u32, off: i64) -> u32 { return 0x36000000 | (bit >> 5) << 31 | (bit & 31) << 19 | (bitcast(u32, truncate(i32, off)) & 0x3FFF) << 5 | rt }
pub tbnz :: fn(rt: u32, bit: u32, off: i64) -> u32 { return 0x37000000 | (bit >> 5) << 31 | (bit & 31) << 19 | (bitcast(u32, truncate(i32, off)) & 0x3FFF) << 5 | rt }
pub br :: fn(rn: u32) -> u32 { return 0xD61F0000 | rn << 5 }
pub blr :: fn(rn: u32) -> u32 { return 0xD63F0000 | rn << 5 }
pub ret :: fn() -> u32 { return 0xD65F03C0 }

// Patches the offset field of a branch word w (b, bl, b.cond, cbz, tbz).
pub patch_branch :: fn(w: u32, off: i64) -> u32 {
    o := bitcast(u32, truncate(i32, off))
    if w & 0x7C000000 == 0x14000000 { return w & 0xFC000000 | o & 0x3FFFFFF }   // b, bl
    if w & 0x7E000000 == 0x36000000 { return w & 0xFFF8001F | (o & 0x3FFF) << 5 }   // tbz, tbnz
    return w & 0xFF00001F | (o & 0x7FFFF) << 5                                     // b.cond, cbz, cbnz
}

// adr rd, #off (bytes, ±1 MiB); adrp rd, #pages (±4 GiB).
pub adr :: fn(rd: u32, off: i64) -> u32 {
    o := bitcast(u32, truncate(i32, off))
    return 0x10000000 | (o & 3) << 29 | ((o >> 2) & 0x7FFFF) << 5 | rd
}
pub adrp :: fn(rd: u32, pages: i64) -> u32 {
    o := bitcast(u32, truncate(i32, pages))
    return 0x90000000 | (o & 3) << 29 | ((o >> 2) & 0x7FFFF) << 5 | rd
}

// ---- system ------------------------------------------------------------------------------

pub svc0 :: fn() -> u32 { return 0xD4000001 }
pub brk :: fn(imm: u32) -> u32 { return 0xD4200000 | (imm & 0xFFFF) << 5 }
pub nop :: fn() -> u32 { return 0xD503201F }
pub mrs_tp :: fn(rt: u32) -> u32 { return 0xD53BD040 | rt }
pub msr_tp :: fn(rt: u32) -> u32 { return 0xD51BD040 | rt }

// ---- floating point (ty: 0 single, 1 double) ---------------------------------------------

pub fadd :: fn(ty: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1E202800 | ty << 22 | rm << 16 | rn << 5 | rd }
pub fsub :: fn(ty: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1E203800 | ty << 22 | rm << 16 | rn << 5 | rd }
pub fmul :: fn(ty: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1E200800 | ty << 22 | rm << 16 | rn << 5 | rd }
pub fdiv :: fn(ty: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1E201800 | ty << 22 | rm << 16 | rn << 5 | rd }
pub fmax :: fn(ty: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1E204800 | ty << 22 | rm << 16 | rn << 5 | rd }
pub fmin :: fn(ty: u32, rd: u32, rn: u32, rm: u32) -> u32 { return 0x1E205800 | ty << 22 | rm << 16 | rn << 5 | rd }
pub fneg :: fn(ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E214000 | ty << 22 | rn << 5 | rd }
pub fabs :: fn(ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E20C000 | ty << 22 | rn << 5 | rd }
pub fsqrt :: fn(ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E21C000 | ty << 22 | rn << 5 | rd }
pub fmovr :: fn(ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E204000 | ty << 22 | rn << 5 | rd }
pub fcmp :: fn(ty: u32, rn: u32, rm: u32) -> u32 { return 0x1E202000 | ty << 22 | rm << 16 | rn << 5 }
pub fcvt_ds :: fn(rd: u32, rn: u32) -> u32 { return 0x1E624000 | rn << 5 | rd }    // double -> single
pub fcvt_sd :: fn(rd: u32, rn: u32) -> u32 { return 0x1E22C000 | rn << 5 | rd }    // single -> double
// integer (sf: 64-bit source/destination) <-> float (ty)
pub scvtf :: fn(sf: u32, ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E220000 | sf << 31 | ty << 22 | rn << 5 | rd }
pub ucvtf :: fn(sf: u32, ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E230000 | sf << 31 | ty << 22 | rn << 5 | rd }
pub fcvtzs :: fn(sf: u32, ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E380000 | sf << 31 | ty << 22 | rn << 5 | rd }
pub fcvtzu :: fn(sf: u32, ty: u32, rd: u32, rn: u32) -> u32 { return 0x1E390000 | sf << 31 | ty << 22 | rn << 5 | rd }
// general <-> float register moves: x <-> d (ty 1), w <-> s (ty 0)
pub fmov_to_fp :: fn(ty: u32, rd: u32, rn: u32) -> u32 {
    if ty == 1 { return 0x9E670000 | rn << 5 | rd }
    return 0x1E270000 | rn << 5 | rd
}
pub fmov_to_gp :: fn(ty: u32, rd: u32, rn: u32) -> u32 {
    if ty == 1 { return 0x9E660000 | rn << 5 | rd }
    return 0x1E260000 | rn << 5 | rd
}

// ---- immediates --------------------------------------------------------------------------

// Can x be an add/sub immediate (12 bits, optionally shifted by 12)?
pub arith_imm :: fn(x: u64) -> bool {
    return x < 4096 || x & 0xFFF == 0 && x < 0x100_0000
}
