# Clock inference pass for SyncBlock.

function _expr_clock(expr::SyncExpr, env::Dict{Symbol, ClockExpr})
    if expr isa SyncLiteral
        return nothing
    elseif expr isa SyncRef
        return get(env, expr.var.name, nothing)
    elseif expr isa SyncBinOp
        c1 = _expr_clock(expr.lhs, env)
        c2 = _expr_clock(expr.rhs, env)
        return isnothing(c1) ? c2 : c1
    elseif expr isa SyncUnaryOp
        return _expr_clock(expr.arg, env)
    elseif expr isa SyncCallExpr
        for a in expr.args
            c = _expr_clock(a, env)
            if !isnothing(c)
                return c
            end
        end
        return nothing
    elseif expr isa SyncPrevious
        return _expr_clock(expr.signal, env)
    else
        return nothing
    end
end

function infer_clocks!(model::SyncNode)
    model isa SyncBlock || return Dict{Symbol, ClockExpr}()
    blk = model

    env = Dict{Symbol, ClockExpr}()
    for v in blk.vars
        if !isnothing(v.clock)
            env[v.name] = v.clock
        end
    end

    changed = true
    while changed
        changed = false
        for n in blk.equations
            if n isa SyncEq
                lhs = n.lhs.name
                rhs_clock = _expr_clock(n.rhs, env)
                if haskey(env, lhs)
                    for dep in _collect_refs(n.rhs; ignore_previous=false)
                        if !haskey(env, dep)
                            env[dep] = env[lhs]
                            changed = true
                        end
                    end
                elseif !isnothing(rhs_clock)
                    env[lhs] = rhs_clock
                    changed = true
                end
            elseif n isa SyncWhen
                for body in n.body
                    if body isa SyncEq
                        lhs = body.lhs.name
                        if !haskey(env, lhs)
                            env[lhs] = n.clock
                            changed = true
                        end
                    end
                end
            end
        end
    end

    return env
end
