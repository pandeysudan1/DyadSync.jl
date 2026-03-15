# Clock consistency checking pass.

function check_clocks(model::SyncNode, env::Dict{Symbol, ClockExpr})
    model isa SyncBlock || return String[]
    blk = model
    issues = String[]

    for n in blk.equations
        if n isa SyncEq
            lhs_clock = get(env, n.lhs.name, nothing)
            rhs_clock = _expr_clock(n.rhs, env)
            if !isnothing(lhs_clock) && !isnothing(rhs_clock)
                if !(lhs_clock == rhs_clock || clocks_compatible(lhs_clock, rhs_clock))
                    push!(issues, "Clock mismatch in $(n.lhs.name)")
                end
            end
        elseif n isa SyncWhen
            for body in n.body
                if body isa SyncEq
                    lhs_clock = get(env, body.lhs.name, nothing)
                    if !isnothing(lhs_clock) && !(lhs_clock == n.clock || clocks_compatible(lhs_clock, n.clock))
                        push!(issues, "When-block clock mismatch in $(body.lhs.name)")
                    end
                end
            end
        end
    end

    return issues
end
