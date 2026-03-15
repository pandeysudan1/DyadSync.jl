using Test
using DyadSync

@testset "DyadSync.jl" begin

    # ── Clock algebra ─────────────────────────────────────────────────────────
    @testset "Clock types" begin
        c10  = RationalClock(1, 10)
        c100 = RationalClock(1, 100)
        c5   = RationalClock(1, 5)
        base = BaseClock()

        @test clocks_compatible(c10, c100)
        @test clock_rate(c10) == 10 // 1
        @test clock_rate(c100) == 100 // 1

        lcm_c = clock_lcm(c10, c5)
        @test lcm_c.denominator == 5   # period = 1/5 s (slower of the two)

        sub = SubClock(c100, 10)       # every 10th tick of 100Hz = 10Hz
        super = SuperClock(c10, 10)    # 10 ticks per tick of 10Hz = 100Hz
        @test sub.factor == 10
        @test super.factor == 10
    end

    # ── AST construction ──────────────────────────────────────────────────────
    @testset "AST builder DSL" begin
        c = RationalClock(1, 10)
        x = var(:x, Float64, c)
        y = var(:y, Float64, c)

        e1 = eq(x, lit(0.0))
        e2 = eq(y, binop(:+, ref(x), prev(ref(x), lit(0.0))))

        @test e1 isa SyncEq
        @test e2.rhs isa SyncBinOp
        @test e2.rhs.rhs isa SyncPrevious

        blk = sync_block(:Test, [x, y], SyncNode[e1, e2], ClockExpr[c])
        @test blk isa SyncBlock
        @test length(blk.equations) == 2
    end

    # ── Clock inference ───────────────────────────────────────────────────────
    @testset "Clock inference" begin
        c = RationalClock(1, 10)
        x = var(:x, Float64, c)
        y = var(:y, Float64)    # no clock declared

        # y = x  → should infer clock(y) = c
        e = eq(y, ref(x))
        blk = sync_block(:InferTest, [x, y], SyncNode[e], ClockExpr[c])

        env = infer_clocks!(blk)
        @test env[:x] == c
        @test env[:y] == c
    end

    # ── Clock checking ────────────────────────────────────────────────────────
    @testset "Clock consistency check" begin
        c1 = RationalClock(1, 10)
        c2 = RationalClock(1, 100)

        x = var(:x, Float64, c1)
        y = var(:y, Float64, c1)

        # Correct: same clock
        e = eq(y, ref(x))
        blk = sync_block(:ClkOK, [x, y], SyncNode[e], ClockExpr[c1])
        env = infer_clocks!(blk)
        issues = check_clocks(blk, env)
        @test isempty(issues)
    end

    # ── Dependency graph + causal order ───────────────────────────────────────
    @testset "Dependency graph and causal order" begin
        c = RationalClock(1, 10)
        a = var(:a, Float64, c)
        b = var(:b, Float64, c)
        c_var = var(:c_var, Float64, c)

        # Chain: a → b → c_var
        ea = eq(a, lit(1.0))
        eb = eq(b, ref(a))
        ec = eq(c_var, binop(:+, ref(b), lit(2.0)))

        blk = sync_block(:DepTest, [a, b, c_var],
                         SyncNode[ea, eb, ec], ClockExpr[c])

        env   = infer_clocks!(blk)
        dfg   = build_dependency_graph(blk, env)
        order = causal_order(dfg)

        @test findfirst(==(:a), order) < findfirst(==(:b), order)
        @test findfirst(==(:b), order) < findfirst(==(:c_var), order)
    end

    # ── Algebraic loop detection ──────────────────────────────────────────────
    @testset "Algebraic loop detection" begin
        c = RationalClock(1, 10)
        x = var(:x, Float64, c)
        y = var(:y, Float64, c)

        # x = y, y = x → algebraic loop
        ex = eq(x, ref(y))
        ey = eq(y, ref(x))
        blk = sync_block(:LoopTest, [x, y], SyncNode[ex, ey], ClockExpr[c])

        env = infer_clocks!(blk)
        dfg = build_dependency_graph(blk, env)
        @test_throws CausalityError causal_order(dfg)
    end

    # ── Previous breaks the loop ──────────────────────────────────────────────
    @testset "previous() breaks algebraic loop" begin
        c = RationalClock(1, 10)
        x = var(:x, Float64, c)
        y = var(:y, Float64, c)

        # x = previous(y), y = x  → OK (delay breaks cycle)
        ex = eq(x, prev(ref(y), lit(0.0)))
        ey = eq(y, ref(x))
        blk = sync_block(:PrevTest, [x, y], SyncNode[ex, ey], ClockExpr[c])

        env   = infer_clocks!(blk)
        dfg   = build_dependency_graph(blk, env)
        order = causal_order(dfg)   # should not throw
        @test :x ∈ order && :y ∈ order
    end

    # ── When block ────────────────────────────────────────────────────────────
    @testset "SyncWhen block" begin
        c_fast = RationalClock(1, 100)
        c_slow = RationalClock(1, 10)
        x = var(:x, Float64, c_fast)
        z = var(:z, Float64, c_slow)

        w = when(c_slow, eq(z, lit(42.0)))
        blk = sync_block(:WhenTest, [x, z], SyncNode[w], ClockExpr[c_fast, c_slow])
        env = infer_clocks!(blk)

        @test env[:z] == c_slow
    end

    # ── Julia code generation ─────────────────────────────────────────────────
    @testset "Julia code generation" begin
        c = RationalClock(1, 10)
        x = var(:x, Float64, c)
        y = var(:y, Float64, c)

        e1 = eq(x, lit(1.0))
        e2 = eq(y, binop(:+, ref(x), lit(2.0)))
        blk = sync_block(:CodeGenTest, [x, y], SyncNode[e1, e2], ClockExpr[c])

        env   = infer_clocks!(blk)
        dfg   = build_dependency_graph(blk, env)
        order = causal_order(dfg)
        sir   = lower_to_sir(blk, env, order)
        cs    = emit_julia(sir)

        @test cs isa CompiledSync
        @test occursin("CodeGenTestState", cs.source)
        @test occursin("function tick_p", cs.source)
        @test occursin("function step!", cs.source)
    end

    # ── C code generation ─────────────────────────────────────────────────────
    @testset "C code generation" begin
        c = RationalClock(1, 10)
        x = var(:x, Float64, c)
        blk = sync_block(:CTarget, [x], SyncNode[eq(x, lit(0.0))], ClockExpr[c])

        env   = infer_clocks!(blk)
        dfg   = build_dependency_graph(blk, env)
        order = causal_order(dfg)
        sir   = lower_to_sir(blk, env, order)
        cs    = emit_c(sir)

        @test occursin("CTargetState", cs.source)
        @test occursin("void CTarget_init", cs.source)
        @test occursin("void CTarget_tick_p", cs.source)
    end

end
