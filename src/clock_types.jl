"""
    clock/clock_types.jl – Clock algebra for Dyad synchronous semantics.

Clock lattice (from fastest to slowest):
  BaseClock (continuous base) > RationalClock (periodic) > EventClock (aperiodic) > SubClock

Clock expressions support:
  - Rational subsampling:  c / n  (every n ticks of c)
  - Supersampling:         c * n  (n ticks per tick of c)  [requires interpolation]
  - Boolean filtering:     subClock(c, condition)
  - Solver clock:          SolverClock (links to ODE/DAE integrator)

Reference: Modelica Specification §16.3–16.7
"""

# ─── Abstract base ────────────────────────────────────────────────────────────
abstract type ClockExpr end

# ─── Base (implicit) clock ────────────────────────────────────────────────────
"""
    BaseClock()

The implicit continuous-time base clock. All RationalClocks are derived
from this by integer factor relationships.
"""
struct BaseClock <: ClockExpr end

# ─── Periodic rational clock ─────────────────────────────────────────────────
"""
    RationalClock(numerator, denominator)

A periodic clock with period `numerator / denominator` seconds.
Constructed from the base clock by the rational factor `num/den`.

# Examples
```julia
c10Hz  = RationalClock(1, 10)   # fires 10 times/second
c100Hz = RationalClock(1, 100)
```
"""
struct RationalClock <: ClockExpr
    numerator   :: Int
    denominator :: Int

    function RationalClock(n::Int, d::Int)
        d > 0 || error("Clock denominator must be positive")
        g = gcd(n, d)
        new(n ÷ g, d ÷ g)
    end
end

clock_period(c::RationalClock) = c.numerator // c.denominator
clock_rate(c::RationalClock)   = c.denominator // c.numerator   # ticks per second (Rational)

# ─── Event clock ─────────────────────────────────────────────────────────────
"""
    EventClock(condition, base)

An aperiodic clock that fires when a Boolean `condition` becomes true.
`condition` is evaluated on `base` clock ticks.
"""
struct EventClock <: ClockExpr
    condition :: Any         # SyncExpr evaluated on base
    base      :: ClockExpr
end

# ─── Sub-clock (rational subsampling) ────────────────────────────────────────
"""
    SubClock(parent, factor, offset)

Fires every `factor`-th tick of `parent`, optionally shifted by `offset` ticks.
Corresponds to `subSample(x, factor)` in Modelica Clocked.
"""
struct SubClock <: ClockExpr
    parent :: ClockExpr
    factor :: Int
    offset :: Int

    SubClock(parent, factor, offset=0) = new(parent, factor, offset)
end

# ─── Super-clock (rational supersampling) ────────────────────────────────────
"""
    SuperClock(parent, factor)

Fires `factor` times per tick of `parent`.
Corresponds to `superSample(x, factor)` in Modelica Clocked.
Requires interpolation for signal values between parent ticks.
"""
struct SuperClock <: ClockExpr
    parent :: ClockExpr
    factor :: Int
end

# ─── Solver clock (continuous–discrete bridge) ───────────────────────────────
"""
    SolverClock(parent, solver, step)

A clock that is driven by an ODE/DAE integrator.
Fires at each accepted integrator step within the interval of `parent`.
Used by `SyncSample` / `SyncHold` to bridge partitions.
"""
struct SolverClock <: ClockExpr
    parent :: ClockExpr
    solver :: Symbol    # e.g. :Tsit5, :Rodas4
    step   :: Float64   # maximum step size
end

# ─── Clock algebra ────────────────────────────────────────────────────────────

"""
    clocks_compatible(c1, c2) → Bool

Two clocks are compatible if they share a common base and their rates are
rationally related.
"""
function clocks_compatible(c1::RationalClock, c2::RationalClock)
    # Both are periodic and derivable from BaseClock — always compatible
    return true
end
clocks_compatible(::BaseClock, ::BaseClock) = true
clocks_compatible(::ClockExpr, ::ClockExpr) = false  # default: incompatible

"""
    clock_lcm(c1, c2) → RationalClock

Least common multiple of two rational clocks (the slowest clock that
subsumes both). Used to determine the hyper-period of multi-rate systems.
"""
function clock_lcm(c1::RationalClock, c2::RationalClock)
    # period LCM = lcm of periods
    p1 = c1.numerator // c1.denominator
    p2 = c2.numerator // c2.denominator
    lcm_period = lcm(numerator(p1) * denominator(p2),
                     numerator(p2) * denominator(p1)) //
                 (denominator(p1) * denominator(p2))
    RationalClock(numerator(lcm_period), denominator(lcm_period))
end

"""
    clock_gcd(c1, c2) → RationalClock

Greatest common divisor of two rational clocks (fastest shared sub-clock).
"""
function clock_gcd(c1::RationalClock, c2::RationalClock)
    p1 = c1.numerator // c1.denominator
    p2 = c2.numerator // c2.denominator
    gcd_period = gcd(numerator(p1) * denominator(p2),
                     numerator(p2) * denominator(p1)) //
                 (denominator(p1) * denominator(p2))
    RationalClock(numerator(gcd_period), denominator(gcd_period))
end

# ─── Display ──────────────────────────────────────────────────────────────────
Base.show(io::IO, ::BaseClock) = print(io, "BaseClock(∞)")
Base.show(io::IO, c::RationalClock) =
    print(io, "RationalClock($(c.numerator)/$(c.denominator) s)")
Base.show(io::IO, c::SubClock) =
    print(io, "SubClock($(c.parent), ÷$(c.factor), +$(c.offset))")
Base.show(io::IO, c::SuperClock) =
    print(io, "SuperClock($(c.parent), ×$(c.factor))")
Base.show(io::IO, c::EventClock) =
    print(io, "EventClock($(c.condition) on $(c.base))")
Base.show(io::IO, c::SolverClock) =
    print(io, "SolverClock($(c.solver), h=$(c.step))")
