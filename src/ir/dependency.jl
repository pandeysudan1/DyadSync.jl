# Data-flow dependency graph construction.

struct DependencyGraph
    nodes::Vector{Symbol}
    edges::Dict{Symbol, Vector{Symbol}}   # from => [to]
end

function _collect_refs(expr::SyncExpr; ignore_previous::Bool=true)
    refs = Symbol[]
    if expr isa SyncLiteral
        return refs
    elseif expr isa SyncRef
        push!(refs, expr.var.name)
        return refs
    elseif expr isa SyncBinOp
        append!(refs, _collect_refs(expr.lhs; ignore_previous=ignore_previous))
        append!(refs, _collect_refs(expr.rhs; ignore_previous=ignore_previous))
        return refs
    elseif expr isa SyncUnaryOp
        append!(refs, _collect_refs(expr.arg; ignore_previous=ignore_previous))
        return refs
    elseif expr isa SyncCallExpr
        for a in expr.args
            append!(refs, _collect_refs(a; ignore_previous=ignore_previous))
        end
        return refs
    elseif expr isa SyncPrevious
        if ignore_previous
            return refs
        end
        append!(refs, _collect_refs(expr.signal; ignore_previous=ignore_previous))
        return refs
    end
    return refs
end

function build_dependency_graph(model::SyncNode, env::Dict{Symbol, ClockExpr})
    model isa SyncBlock || return DependencyGraph(Symbol[], Dict{Symbol, Vector{Symbol}}())
    blk = model

    nodes = Symbol[]
    for v in blk.vars
        push!(nodes, v.name)
    end

    edges = Dict{Symbol, Vector{Symbol}}()
    for n in nodes
        edges[n] = Symbol[]
    end

    function add_edge(from::Symbol, to::Symbol)
        from == to && return
        if !haskey(edges, from)
            edges[from] = Symbol[]
        end
        if !(to in edges[from])
            push!(edges[from], to)
        end
        if !(to in nodes)
            push!(nodes, to)
        end
    end

    for n in blk.equations
        if n isa SyncEq
            lhs = n.lhs.name
            for dep in _collect_refs(n.rhs; ignore_previous=true)
                add_edge(dep, lhs)
            end
        elseif n isa SyncWhen
            for body in n.body
                if body isa SyncEq
                    lhs = body.lhs.name
                    for dep in _collect_refs(body.rhs; ignore_previous=true)
                        add_edge(dep, lhs)
                    end
                end
            end
        end
    end

    return DependencyGraph(nodes, edges)
end
