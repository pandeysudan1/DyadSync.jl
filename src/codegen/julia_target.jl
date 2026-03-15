# Julia target code generation.

struct CompiledSync
    source::String
end

function emit_julia(ir::SyncIR)
    name = String(ir.name)
    src = """
mutable struct $(name)State
end

function tick_p!(state::$(name)State)
    nothing
end

function step!(state::$(name)State)
    tick_p!(state)
end
"""
    return CompiledSync(src)
end
