# Synchronous IR (SIR) lowering.

struct SyncIR
    name::Symbol
    vars::Vector{SyncVar}
    equations::Vector{SyncNode}
    order::Vector{Symbol}
end

function lower_to_sir(model::SyncNode, env::Dict{Symbol, ClockExpr}, order::Vector{Symbol})
    model isa SyncBlock || return SyncIR(:Anonymous, SyncVar[], SyncNode[], order)
    blk = model
    return SyncIR(blk.name, blk.vars, blk.equations, order)
end
