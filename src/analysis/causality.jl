# Causal ordering and algebraic loop detection.

function causal_order(dfg::DependencyGraph)
    indeg = Dict{Symbol, Int}(n => 0 for n in dfg.nodes)
    for (_, tos) in dfg.edges
        for t in tos
            indeg[t] = get(indeg, t, 0) + 1
        end
    end

    queue = Symbol[n for n in dfg.nodes if get(indeg, n, 0) == 0]
    order = Symbol[]

    while !isempty(queue)
        n = popfirst!(queue)
        push!(order, n)
        for to in get(dfg.edges, n, Symbol[])
            indeg[to] -= 1
            if indeg[to] == 0
                push!(queue, to)
            end
        end
    end

    if length(order) != length(unique(dfg.nodes))
        cycle_nodes = [n for n in keys(indeg) if indeg[n] > 0]
        throw(CausalityError(cycle_nodes))
    end

    return order
end
