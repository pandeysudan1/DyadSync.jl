# DyadSync.jl

**A Julia compiler library for the synchronous dataflow fragment of the Dyad modeling language.**

Built in the spirit of the JuliaHub / Dyad compiler project, targeting synchronous programming semantics drawn from **Modelica Clocked**, **Lustre**, **SCADE**, and **Zélus**.

---

## Architecture

```
DyadSync.jl
├── src/
│   ├── ast/        Synchronous AST node types & DSL builder helpers
│   ├── clock/      Clock algebra, inference, and consistency checking
│   ├── ir/         Synchronous IR (SIR) + data-flow dependency graph
│   ├── analysis/   Causal ordering, algebraic loop detection, determinism
│   └── codegen/    Julia and C real-time code generation backends
├── test/
└── Project.toml
```

### Compiler Pipeline

```
SyncBlock (AST)
    │
    ├─ Clock Inference          (src/clock/inference.jl)
    ├─ Clock Consistency Check  (src/clock/checking.jl)
    ├─ Dependency Graph         (src/ir/dependency.jl)
    ├─ Causal Ordering          (src/analysis/causality.jl)
    ├─ Determinism Check        (src/analysis/determinism.jl)
    ├─ SIR Lowering             (src/ir/sir.jl)
    │
    └─ Code Generation
           ├─ Julia target      (src/codegen/julia_target.jl)
           └─ C target          (src/codegen/c_target.jl)
```

### Independent Package Usage

`DyadSync.jl` is a standalone package. Other local packages (for example
`HydroSyncBridge`) should depend on it via `Project.toml` and a local
`Pkg.develop(path=...)` entry, instead of source-file `include(...)` coupling.

```julia
using Pkg
Pkg.activate("c:/Storage/files/HydroSyncBridge")
Pkg.develop(path="c:/Storage/files/DyadSync.jl")
Pkg.instantiate()
```

---

## Quick Start

```julia
using DyadSync

# 1. Define clocks
c_fast = RationalClock(1, 100)   # 100 Hz
c_slow = RationalClock(1, 10)    # 10 Hz

# 2. Declare variables
u     = var(:u,     Float64, c_fast)   # sampled plant output
y_ref = var(:y_ref, Float64, c_slow)   # slow setpoint
e     = var(:e,     Float64, c_fast)   # error signal
u_k   = var(:u_k,  Float64, c_fast)   # control output
u_km1 = var(:u_km1, Float64, c_fast)  # previous control output

# 3. Write equations using the DSL
eqs = SyncNode[
    eq(e,    binop(:-, ref(y_ref), ref(u))),
    eq(u_km1, prev(ref(u_k), lit(0.0))),
    eq(u_k,  binop(:+, ref(u_km1), binop(:*, lit(0.1), ref(e)))),
]

# 4. Build the block
controller = sync_block(:PIController,
    [u, y_ref, e, u_k, u_km1],
    eqs,
    ClockExpr[c_fast, c_slow])

# 5. Compile  (single call runs the full pipeline)
result = compile_sync(controller; target=:julia)
println(result.source)
```

### State Machine Example

```julia
c = RationalClock(1, 10)
active = var(:active, Bool, c)

sm = statemachine(c, :Idle,
    state(:Idle,   SyncNode[eq(active, lit(false))],
          transition(lit(true), :Running; priority=1)),
    state(:Running, SyncNode[eq(active, lit(true))],
          transition(lit(false), :Idle; priority=1))
)

blk = sync_block(:OnOff, [active], SyncNode[sm], ClockExpr[c])
result = compile_sync(blk; target=:c)
```

---

## Key Concepts

### Clock Types

| Type | Description |
|------|-------------|
| `BaseClock()` | Implicit continuous-time base |
| `RationalClock(n, d)` | Periodic clock, period = n/d seconds |
| `SubClock(parent, k)` | Every k-th tick of parent |
| `SuperClock(parent, k)` | k ticks per tick of parent |
| `EventClock(cond, base)` | Aperiodic, fires when `cond` is true |
| `SolverClock(parent, solver, h)` | ODE-integrator driven |

### Core Operators

| Operator | Semantics |
|----------|-----------|
| `prev(x, x0)` | Unit delay — value of x at previous tick |
| `sample(u, c)` | Sample continuous → discrete at clock c |
| `hold(u, c)` | Zero-order hold discrete → continuous |
| `merge(c, x, y)` | Select x on c-ticks, y otherwise |
| `when(c, eqs...)` | Activate equations on clock c |

---

## Design Correspondence

| DyadSync | Modelica Clocked | Lustre/SCADE |
|----------|-----------------|--------------|
| `RationalClock` | `Clock(interval)` | base/sub-clock |
| `SubClock` | `subSample(x, k)` | `(x when every k)` |
| `SyncPrevious` | `previous(x)` | `pre(x)` |
| `SyncSample` | `sample(u, clk)` | `current(x)` |
| `SyncHold` | `hold(u)` | `→` to continuous |
| `SyncStateMachine` | Modelica State Graph | Lustre automata |
| `SyncWhen` | `when Clock(...)` | clocked `when` |

---

## Running Tests

```julia
using Pkg
Pkg.activate(".")
Pkg.test()
```

---

## Roadmap

- [ ] Full expression lowering in Julia codegen (currently stubs)  
- [ ] MTK/ModelingToolkit.jl bridge for ODE/DAE ↔ synchronous partition  
- [ ] Hyper-period scheduling (multi-rate LCM task graph)  
- [ ] WCET annotation support for C target  
- [ ] SMT-based transition guard overlap verification  
- [ ] Heptagon / Zélus import front-end  
- [ ] Integration with Dyad compiler AST (JuliaHub upstream)
