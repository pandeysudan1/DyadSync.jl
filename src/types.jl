"""
    ast/types.jl – Core AST node types for Dyad's synchronous fragment.

Every construct is a concrete subtype of `SyncNode`.
The type hierarchy mirrors Modelica Clocked / Lustre semantics:

    SyncNode
    ├── SyncVar         – typed, clocked variable reference
    ├── SyncEq          – simple equation  lhs = rhs
    ├── SyncWhen        – when-block (discrete activation)
    ├── SyncSample      – sample(u, c)  continuous→discrete
    ├── SyncHold        – hold(u, c)    discrete→continuous
    ├── SyncMerge       – merge(c, x, y)  clock-merge operator
    ├── SyncPrevious    – previous(x)   unit-delay
    └── SyncStateMachine – hierarchical state machine block
"""

# ─── Base ─────────────────────────────────────────────────────────────────────
abstract type SyncNode end

# ─── Variable ─────────────────────────────────────────────────────────────────
"""
    SyncVar(name, type, clock)

A synchronous variable. `clock` is `nothing` until clock inference runs.
"""
struct SyncVar <: SyncNode
    name  :: Symbol
    type  :: Type          # e.g. Float64, Bool, Int32
    clock :: Union{Nothing, ClockExpr}

    SyncVar(name, type) = new(name, type, nothing)
    SyncVar(name, type, clock) = new(name, type, clock)
end

# ─── Expression nodes ─────────────────────────────────────────────────────────
abstract type SyncExpr <: SyncNode end

struct SyncLiteral <: SyncExpr
    value :: Any
end

struct SyncRef <: SyncExpr
    var :: SyncVar
end

struct SyncBinOp <: SyncExpr
    op  :: Symbol
    lhs :: SyncExpr
    rhs :: SyncExpr
end

struct SyncUnaryOp <: SyncExpr
    op  :: Symbol
    arg :: SyncExpr
end

struct SyncCallExpr <: SyncExpr
    fn   :: Symbol
    args :: Vector{SyncExpr}
end

# ─── Equation ─────────────────────────────────────────────────────────────────
"""
    SyncEq(lhs, rhs)

Simple assignment equation inside a clocked context.
"""
struct SyncEq <: SyncNode
    lhs  :: SyncVar
    rhs  :: SyncExpr
    meta :: Dict{Symbol, Any}   # source location, clock annotation, etc.

    SyncEq(lhs, rhs) = new(lhs, rhs, Dict{Symbol, Any}())
end

# ─── When block ───────────────────────────────────────────────────────────────
"""
    SyncWhen(clock, body)

Activates `body` equations on positive edges of `clock`.
Semantics: Lustre/Modelica-style `when` / `clocked when`.
"""
struct SyncWhen <: SyncNode
    clock :: ClockExpr
    body  :: Vector{SyncNode}   # equations active on this clock
end

# ─── Sample / Hold ────────────────────────────────────────────────────────────
"""
    SyncSample(signal, clock)

Samples a continuous-time signal at ticks of `clock`.
Bridges ODE/DAE continuous partition → synchronous partition.
"""
struct SyncSample <: SyncNode
    signal :: SyncExpr
    clock  :: ClockExpr
end

"""
    SyncHold(signal, clock)

Reconstructs a continuous-time signal from the last known discrete value.
Bridges synchronous partition → continuous ODE/DAE partition.
"""
struct SyncHold <: SyncNode
    signal :: SyncExpr
    clock  :: ClockExpr
end

# ─── Previous (unit delay) ────────────────────────────────────────────────────
"""
    SyncPrevious(x, start)

`previous(x)` in Lustre / `pre(x)` in Modelica semantics.
Returns the value of `x` at the previous clock tick; `start` at first tick.
"""
struct SyncPrevious <: SyncExpr
    signal :: SyncExpr
    start  :: SyncExpr    # initial value
end

# ─── Merge ────────────────────────────────────────────────────────────────────
"""
    SyncMerge(clock, trueExpr, falseExpr)

`merge(c, x, y)` — selects `x` when `c` is active, else `y`.
Requires complementary clocks.
"""
struct SyncMerge <: SyncNode
    clock     :: ClockExpr
    true_expr :: SyncExpr
    false_expr:: SyncExpr
end

# ─── State Machine ────────────────────────────────────────────────────────────
"""
    SyncState(name, invariants, outgoing)

A single state in a hierarchical synchronous state machine.
"""
struct SyncTransition
    guard  :: SyncExpr          # Boolean condition
    target :: Symbol            # name of target state
    reset  :: Bool              # reset state variables on entry?
    priority :: Int
end

struct SyncState
    name       :: Symbol
    equations  :: Vector{SyncNode}
    outgoing   :: Vector{SyncTransition}
end

"""
    SyncStateMachine(clock, initial, states)

Hierarchical state machine, clocked at `clock`.
Semantics: Modelica State Graph / Stateflow / SCADE.
"""
struct SyncStateMachine <: SyncNode
    clock   :: ClockExpr
    initial :: Symbol
    states  :: Dict{Symbol, SyncState}
end

# ─── Top-level block ──────────────────────────────────────────────────────────
"""
    SyncBlock(name, vars, equations, clocks)

Top-level synchronous component — corresponds to a Dyad `synchronous block`.
"""
struct SyncBlock <: SyncNode
    name      :: Symbol
    vars      :: Vector{SyncVar}
    equations :: Vector{SyncNode}
    clocks    :: Vector{ClockExpr}   # declared clocks
end

# Make SyncBlock the canonical SyncNode alias at top-level
const SyncModel = SyncBlock

# ─── Compiler error types ─────────────────────────────────────────────────────
struct ClockError <: Exception
    issues :: Vector{String}
end
Base.showerror(io::IO, e::ClockError) =
    print(io, "ClockError:\n", join("  • " .* e.issues, "\n"))

struct CausalityError <: Exception
    cycle :: Vector{Symbol}    # variable names forming the cycle
end
Base.showerror(io::IO, e::CausalityError) =
    print(io, "CausalityError: algebraic loop detected: ", join(e.cycle, " → "))
