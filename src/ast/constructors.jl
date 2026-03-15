# DSL constructors for synchronous AST assembly.

var(name, T, clk=nothing) = isnothing(clk) ? SyncVar(name, T) : SyncVar(name, T, clk)
lit(x) = SyncLiteral(x)
ref(v::SyncVar) = SyncRef(v)
binop(op::Symbol, lhs::SyncExpr, rhs::SyncExpr) = SyncBinOp(op, lhs, rhs)
unop(op::Symbol, arg::SyncExpr) = SyncUnaryOp(op, arg)
call_expr(fn::Symbol, args::SyncExpr...) = SyncCallExpr(fn, collect(args))

prev(signal::SyncExpr, start::SyncExpr) = SyncPrevious(signal, start)

function eq(lhs::SyncVar, rhs::SyncExpr)
    SyncEq(lhs, rhs)
end

function when(clock::ClockExpr, nodes::SyncNode...)
    SyncWhen(clock, collect(nodes))
end

transition(guard::SyncExpr, target::Symbol; reset::Bool=false, priority::Int=1) =
    SyncTransition(guard, target, reset, priority)

state(name::Symbol, equations::Vector{SyncNode}, outgoing::SyncTransition...) =
    SyncState(name, equations, collect(outgoing))

function statemachine(clock::ClockExpr, initial::Symbol, states::SyncState...)
    dict = Dict{Symbol, SyncState}()
    for st in states
        dict[st.name] = st
    end
    SyncStateMachine(clock, initial, dict)
end

sync_block(name::Symbol, vars::Vector{SyncVar}, equations::Vector{SyncNode}, clocks::Vector{ClockExpr}) =
    SyncBlock(name, vars, equations, clocks)
