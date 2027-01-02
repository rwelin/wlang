// check/supplied.w: the functions of std whose bodies the compiler
// supplies (spec std.src.supplied; in std each declaration carries
// `#tag raw.supplied` and a placeholder body).
//
// One table, (module, name) → what the compiler does instead: an IR
// intrinsic (lowered at the call) or an operation on code values (compile
// time only; syn.Op).  new_func resolves a module-scope function of std
// once into Func.intrin and Func.code; the checker types the generic ones
// without instantiating them (generic_call), lowering dispatches on the
// fields (lower/lexpr.w call_m, lower.w the body hook), and ct answers the
// code operations that need the checker (ct.host_op).
//
//     std/raw.offset  ─┐              ┌─ Func.intrin = .offset ─> lower: an intrin instruction at the call
//     std/ast.node    ─┼─ SUPPLIED ───┤
//     std/lint.callee ─┘  (new_func)  └─ Func.code = .node, .callee ─> lower: the body is one Intrin.code;
//                                        interp: .node on the code store, .callee ─> Host.op (ct.host_op)

Supplied :: struct {
    module: string
    name:   string
    intrin: ir.Intrin       // none_: an operation on code values
    code:   syn.Op
}

SUPPLIED :: [73]Supplied.{
    // std/raw (spec §18.5): intrinsics
    .{ module = "std/raw", name = "offset", intrin = .offset },
    .{ module = "std/raw", name = "diff", intrin = .diff },
    .{ module = "std/raw", name = "load", intrin = .load },
    .{ module = "std/raw", name = "store", intrin = .store },
    .{ module = "std/raw", name = "copy", intrin = .copy },
    .{ module = "std/raw", name = "fill", intrin = .fill },
    .{ module = "std/raw", name = "header_gen", intrin = .header_gen },
    .{ module = "std/raw", name = "header_flags", intrin = .header_flags },
    .{ module = "std/raw", name = "header_size", intrin = .header_size },
    .{ module = "std/raw", name = "bump_gen", intrin = .bump_gen },
    .{ module = "std/raw", name = "make_ptr", intrin = .make_ptr },
    .{ module = "std/raw", name = "make_slice", intrin = .make_slice },
    .{ module = "std/raw", name = "make_string", intrin = .make_string },
    .{ module = "std/raw", name = "block_of", intrin = .block_of },
    .{ module = "std/raw", name = "slice_block", intrin = .slice_block },
    .{ module = "std/raw", name = "string_block", intrin = .string_block },
    // on the linux targets only; elsewhere its body runs (std.raw.syscall)
    .{ module = "std/raw", name = "syscall", intrin = .syscall },
    // std/rt: the platform primitives of the runtime (compiled targets)
    .{ module = "std/rt", name = "tp", intrin = .tp },
    .{ module = "std/rt", name = "set_tp", intrin = .set_tp },
    .{ module = "std/rt", name = "fp", intrin = .fp },
    .{ module = "std/rt", name = "ctx_save", intrin = .ctx_save },
    .{ module = "std/rt", name = "ctx_restore", intrin = .ctx_restore },
    .{ module = "std/rt", name = "info", intrin = .info },
    // std/rt/value: the value table (std.src.internal)
    .{ module = "std/rt/value", name = "words", intrin = .value_words },
    .{ module = "std/rt/value", name = "names", intrin = .value_names },
    .{ module = "std/rt/value", name = "formatter", intrin = .value_fmt },
    .{ module = "std/rt/value", name = "block", intrin = .block_of },
    .{ module = "std/rt/value", name = "trace_block", intrin = .trace_block },
    .{ module = "std/rt/value", name = "trace_site", intrin = .trace_site },
    // std/prof (§18.12)
    .{ module = "std/prof", name = "now", intrin = .prof_now },
    .{ module = "std/prof", name = "record", intrin = .prof_record },
    // std/ast (§18.10, §24.3); cat and parse are internal
    .{ module = "std/ast", name = "node", code = .node },
    .{ module = "std/ast", name = "make", code = .make },
    .{ module = "std/ast", name = "valid", code = .valid },
    .{ module = "std/ast", name = "category", code = .category },
    .{ module = "std/ast", name = "equal", code = .equal },
    .{ module = "std/ast", name = "children", code = .children },
    .{ module = "std/ast", name = "count", code = .count },
    .{ module = "std/ast", name = "at", code = .at },
    .{ module = "std/ast", name = "list", code = .list },
    .{ module = "std/ast", name = "push", code = .push },
    .{ module = "std/ast", name = "concat", code = .concat },
    .{ module = "std/ast", name = "is_name", code = .is_name },
    .{ module = "std/ast", name = "ident", code = .ident },
    .{ module = "std/ast", name = "fresh", code = .fresh },
    .{ module = "std/ast", name = "value", code = .value },
    .{ module = "std/ast", name = "source", code = .source },
    .{ module = "std/ast", name = "format", code = .format },
    .{ module = "std/ast", name = "cat", code = .cat },
    .{ module = "std/ast", name = "parse", code = .parse },
    .{ module = "std/ast", name = "with_pos", code = .with_pos },
    .{ module = "std/ast", name = "decl_of", code = .decl_of },
    .{ module = "std/ast", name = "doc", code = .doc },
    .{ module = "std/ast", name = "type_tag", code = .type_tag },
    .{ module = "std/ast", name = "field_tag", code = .field_tag },
    .{ module = "std/ast", name = "member_tag", code = .member_tag },
    .{ module = "std/ast", name = "variant_tag", code = .variant_tag },
    // std/lint (§18.11); items … path, target_of, position, emit and heap
    // are internal
    .{ module = "std/lint", name = "items", code = .items },
    .{ module = "std/lint", name = "item", code = .item },
    .{ module = "std/lint", name = "path", code = .path },
    .{ module = "std/lint", name = "expansion", code = .expansion },
    .{ module = "std/lint", name = "expr_type", code = .expr_type },
    .{ module = "std/lint", name = "denoted", code = .denoted },
    .{ module = "std/lint", name = "target_of", code = .target_of },
    .{ module = "std/lint", name = "callee", code = .callee },
    .{ module = "std/lint", name = "is_builtin_call", code = .is_builtin_call },
    .{ module = "std/lint", name = "module_of", code = .module_of },
    .{ module = "std/lint", name = "is_pure", code = .is_pure },
    .{ module = "std/lint", name = "position", code = .position },
    .{ module = "std/lint", name = "emit", code = .emit },
    .{ module = "std/lint", name = "heap", code = .heap },
    .{ module = "std/lint", name = "tag", code = .tag },
    .{ module = "std/lint", name = "value", code = .lint_value },
}

// Sets f.intrin and f.code of the module-scope function f of std if the
// compiler supplies its body.
supply :: fn(c: *Checker, f: *Func) {
    mp := c.prog.modules.items[f.module].path
    nm := name_str(c, c.syms.items[f.sym].name)
    for e in SUPPLIED {
        if e.name == nm && e.module == mp {
            f.intrin = e.intrin
            f.code = e.code
            return
        }
    }
}

// Is f's body supplied by the compiler?
is_supplied :: fn(f: Func) -> bool { return f.intrin != .none_ || f.code != .none_ }

// The name of code operation op (for --lint-trace).
code_name :: fn(op: syn.Op) -> string {
    for e in SUPPLIED {
        if e.code == op { return e.name }
    }
    return "?"
}
