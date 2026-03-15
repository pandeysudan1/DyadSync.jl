"""
    DyadSync.jl

A Julia compiler library for the synchronous dataflow fragment of the Dyad modeling language.

Implements:
- Clock calculus (clock inference, clock checking, multi-rate clocks)
- Synchronous AST nodes and IR
- Static analysis (causality, determinism, data-flow dependency)
- Discrete/continuous domain bridging (ODE/DAE ↔ synchronous partitions)
- Code generation (Julia EventClock callbacks, C real-time targets)

Inspired by: Modelica Clocked, Lustre, SCADE, Zélus, Heptagon.
"""
module DyadSync

using DataStructures: OrderedDict, DefaultDict
using Graphs

# ─── Structured source layout ────────────────────────────────────────────────
include("clock_types.jl")
include("types.jl")

include("ast/constructors.jl")

include("clock/inference.jl")
include("clock/checking.jl")

include("ir/dependency.jl")
include("analysis/causality.jl")
include("analysis/determinism.jl")
include("ir/sir.jl")

include("codegen/julia_target.jl")
include("codegen/c_target.jl")

# ─── Public API ──────────────────────────────────────────────────────────────
export
    # Clock types
    BaseClock, RationalClock, EventClock, SubClock, SuperClock, SolverClock, ClockExpr,
    clock_rate, clocks_compatible, clock_lcm,

    # DSL helpers
    var, lit, ref, binop, unop, call_expr,
    eq, when, prev,
    transition, state, statemachine,
    sync_block,

    # AST nodes
    SyncNode, SyncVar, SyncEq, SyncWhen, SyncSample,
    SyncHold, SyncMerge, SyncStateMachine,
    SyncLiteral, SyncRef, SyncBinOp, SyncUnaryOp, SyncCallExpr, SyncPrevious,
    SyncTransition, SyncState, SyncBlock,

    # Passes
    infer_clocks!,
    check_clocks,
    build_dependency_graph,
    causal_order,
    check_determinism,
    CausalityError,

    # IR
    SyncIR, lower_to_sir,

    # Code generation
    CompiledSync,
    emit_julia,
    emit_c,

    # Pipeline entry-point
    compile_sync

# ─── Top-level pipeline ──────────────────────────────────────────────────────

"""
    compile_sync(model; target=:julia, check=true) -> CompiledSync

Full synchronous compiler pipeline:
1. Clock inference
2. Clock consistency check
3. Data-flow dependency analysis
4. Causal ordering
5. Determinism verification
6. SIR lowering
7. Code generation

# Arguments
- `model::SyncNode`: top-level synchronous block
- `target`: `:julia` (default) or `:c`
- `check`: run static analyses (default `true`)
"""
function compile_sync(model::SyncNode; target::Symbol = :julia, check::Bool = true)
    # Pass 1 – Clock inference
    clock_env = infer_clocks!(model)

    if check
        # Pass 2 – Clock consistency
        issues = check_clocks(model, clock_env)
        isempty(issues) || throw(ClockError(issues))

        # Pass 3 – Causal / determinism
        dfg = build_dependency_graph(model, clock_env)
        order = causal_order(dfg)
        check_determinism(model, dfg, clock_env)
    else
        clock_env = infer_clocks!(model)
        dfg = build_dependency_graph(model, clock_env)
        order = causal_order(dfg)
    end

    # Pass 4 – Lower to SIR
    sir = lower_to_sir(model, clock_env, order)

    # Pass 5 – Code generation
    if target === :julia
        return emit_julia(sir)
    elseif target === :c
        return emit_c(sir)
    else
        error("Unknown target: $target. Choose :julia or :c.")
    end
end

end # module DyadSync
