# Julia target code generation.

struct CompiledSync
    source::String
end

# ─── Expression emission (tick context: uses state.* fields) ──────────────────

emit_expr(e::SyncLiteral) = repr(e.value)
emit_expr(e::SyncRef)     = "state.$(e.var.name)"

function emit_expr(e::SyncBinOp)
    "($(emit_expr(e.lhs)) $(e.op) $(emit_expr(e.rhs)))"
end

function emit_expr(e::SyncUnaryOp)
    "($(e.op)($(emit_expr(e.arg))))"
end

function emit_expr(e::SyncCallExpr)
    args_str = join(emit_expr.(e.args), ", ")
    "$(e.fn)($(args_str))"
end

function emit_expr(e::SyncPrevious)
    e.signal isa SyncRef || return emit_expr(e.signal)
    "state._prev_$(e.signal.var.name)"
end

# ─── Init-expression emission (constructor context: no state object) ──────────
# Start values for prev() fields must be constant expressions.
# SyncRef is not valid in this context and falls back to zero(T).

emit_init_expr(e::SyncLiteral) = repr(e.value)

function emit_init_expr(e::SyncRef)
    # Variable references are not constant; fall back to type zero
    "zero($(e.var.type))"
end

function emit_init_expr(e::SyncBinOp)
    "($(emit_init_expr(e.lhs)) $(e.op) $(emit_init_expr(e.rhs)))"
end

function emit_init_expr(e::SyncUnaryOp)
    "($(e.op)($(emit_init_expr(e.arg))))"
end

function emit_init_expr(e::SyncCallExpr)
    args_str = join(emit_init_expr.(e.args), ", ")
    "$(e.fn)($(args_str))"
end

emit_init_expr(e::SyncPrevious) = emit_init_expr(e.start)

# ─── Prev-variable collection ─────────────────────────────────────────────────

function _collect_prev_expr!(::SyncExpr, result) end

function _collect_prev_expr!(e::SyncPrevious, result)
    if e.signal isa SyncRef
        vname = e.signal.var.name
        if !haskey(result, vname)
            result[vname] = e.start
        end
    end
    _collect_prev_expr!(e.start, result)
end

function _collect_prev_expr!(e::SyncBinOp, result)
    _collect_prev_expr!(e.lhs, result)
    _collect_prev_expr!(e.rhs, result)
end

function _collect_prev_expr!(e::SyncUnaryOp, result)
    _collect_prev_expr!(e.arg, result)
end

function _collect_prev_expr!(e::SyncCallExpr, result)
    foreach(a -> _collect_prev_expr!(a, result), e.args)
end

function _collect_prev_nodes!(nodes, result)
    for node in nodes
        if node isa SyncEq
            _collect_prev_expr!(node.rhs, result)
        elseif node isa SyncWhen
            _collect_prev_nodes!(node.body, result)
        end
    end
end

# ─── Equation map construction ────────────────────────────────────────────────

function _build_eq_map(equations)
    eq_map = Dict{Symbol, SyncEq}()
    for node in equations
        if node isa SyncEq
            eq_map[node.lhs.name] = node
        elseif node isa SyncWhen
            for body_node in node.body
                body_node isa SyncEq && (eq_map[body_node.lhs.name] = body_node)
            end
        end
    end
    return eq_map
end

# ─── Main emitter ─────────────────────────────────────────────────────────────

function emit_julia(ir::SyncIR)
    name = String(ir.name)

    # Collect all variables referenced via prev()
    prev_vars = Dict{Symbol, SyncExpr}()
    _collect_prev_nodes!(ir.equations, prev_vars)

    # Variable type lookup
    var_type = Dict{Symbol, Type}(v.name => v.type for v in ir.vars)

    # Sorted prev var names for deterministic output
    prev_names = sort(collect(keys(prev_vars)))

    # ── State struct ──────────────────────────────────────────────────────────
    struct_fields = String[]
    for v in ir.vars
        push!(struct_fields, "    $(v.name) :: $(v.type)")
    end
    for vname in prev_names
        T = get(var_type, vname, Float64)
        push!(struct_fields, "    _prev_$(vname) :: $(T)")
    end

    # Inner constructor: zero-init vars, start values for prev fields
    ctor_args = String[]
    for v in ir.vars
        push!(ctor_args, "zero($(v.type))")
    end
    for vname in prev_names
        push!(ctor_args, emit_init_expr(prev_vars[vname]))
    end
    ctor_line = "    $(name)State() = new($(join(ctor_args, ", ")))"

    struct_src = "mutable struct $(name)State\n" *
                 join(struct_fields, "\n") *
                 (isempty(struct_fields) ? "" : "\n") *
                 ctor_line * "\nend"

    # ── tick_p! function ──────────────────────────────────────────────────────
    eq_map = _build_eq_map(ir.equations)

    tick_lines = String[]
    for sym in ir.order
        haskey(eq_map, sym) || continue
        rhs_str = emit_expr(eq_map[sym].rhs)
        push!(tick_lines, "    state.$(sym) = $(rhs_str)")
    end

    # Delayed prev updates at end of tick (must happen after all equations)
    for vname in prev_names
        push!(tick_lines, "    state._prev_$(vname) = state.$(vname)")
    end

    tick_body = isempty(tick_lines) ? "    nothing" : join(tick_lines, "\n")
    tick_src = "function tick_p!(state::$(name)State)\n$(tick_body)\nend"

    # ── step! function ────────────────────────────────────────────────────────
    step_src = "function step!(state::$(name)State)\n    tick_p!(state)\nend"

    src = struct_src * "\n\n" * tick_src * "\n\n" * step_src * "\n"
    return CompiledSync(src)
end
