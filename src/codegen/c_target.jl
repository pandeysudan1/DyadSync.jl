# C target code generation.

function emit_c(ir::SyncIR)
    name = String(ir.name)
    src = """
typedef struct $(name)State {
    int _dummy;
} $(name)State;

void $(name)_init($(name)State* s) {
    s->_dummy = 0;
}

void $(name)_tick_p($(name)State* s) {
    (void)s;
}
"""
    return CompiledSync(src)
end
