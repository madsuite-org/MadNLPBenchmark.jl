# What every process of a benchmark run loads: the packages, the benchmark module, the sets
# and the configurations. `DEVICE` (`:cpu` or `:cuda`) and `SET_NAMES` are defined by run.jl
# before this file is included, on this process and on every worker.

using SHA
import FileWatching
import Krylov   # GMRES refinement (KrylovIterator) on the host, which cuMadNLP loads on a GPU
using MadNLP, HSL, NLPModels, NLPModelsIpopt
# the instances: models of compiled cnlp libraries (sets.jl); CUDA before CNLPLib's device tier
# the CUDA package by its name in the checkout (CuMadNLP since MadNLP v0.12.1), as cuMadNLP here
if DEVICE == :cuda
    @eval using CUDA
    if isdir(joinpath(@__DIR__, "madnlp", "CuMadNLP"))
        @eval import CuMadNLP
        @eval const cuMadNLP = CuMadNLP
    else
        @eval import cuMadNLP
    end
end
using CNLPLib

include(joinpath(@__DIR__, "sets.jl"))
include(joinpath(@__DIR__, "configs.jl"))
using MadNLPBenchmark

# Every solve is sequential, MA57 included: the workers fill the machine.
MadNLPBenchmark.LinearAlgebra.BLAS.set_num_threads(1)

# set => (case => build), filled on first use
const CASES = Dict{String, Dict{String, Function}}()

# Solve one case of a set with the named configurations on this process, telling `events`
# (a channel on the coordinating process) how far it has got. Workers that share a GPU also
# share `token`: only its holder runs a timed solve, while the others build and compile.
function solve_here(set, case, config_names, options, warmup, events, token)
    guard = function (solve)
        put!(events, :waiting)
        token === nothing || take!(token)
        put!(events, :solve)
        try
            return solve()
        finally
            token === nothing || put!(token, 1)
            put!(events, :released)
        end
    end
    builds = get!(() -> Dict(SETS[set]()), CASES, set)
    chosen = [c for c in configs(DEVICE) if first(c) in config_names]
    logs = mkpath(joinpath(LOG_DIR, set))
    solve_case(
        case, builds[case], chosen; options, warmup, report = event -> put!(events, event), prepare = compile_model, guard,
        log = config -> joinpath(logs, "$(case)__$config.txt"),
        backend = DEVICE == :cuda ? CUDABackend() : nothing,
        reclaim = DEVICE == :cuda ? CUDA.reclaim : (() -> nothing),
    )
    put!(events, :done)
    return nothing
end

# Evaluate every callback once at the starting point before the timed solve: the first call
# into a library starts its runtime, and on a GPU loads its device code.
function compile_model(m)
    x, y = m.meta.x0, similar(m.meta.x0, m.meta.ncon)
    fill!(y, 1)
    NLPModels.obj(m, x); NLPModels.grad(m, x)
    if m.meta.ncon > 0
        NLPModels.cons(m, x); NLPModels.jac_coord(m, x)
    end
    NLPModels.hess_coord(m, x, y)
    return nothing
end

# Ipopt_jll encodes the version of Ipopt as 100 times each of its parts.
function ipopt_version()
    v = pkgversion(NLPModelsIpopt.Ipopt.Ipopt_jll)
    return join((v.major, v.minor, v.patch) .÷ 100, ".")
end

# The version of the HSL library, or "none" with the registry's HSL_jll, which carries no solver.
function hsl_version()
    HSL.LIBHSL_isfunctional() || return "none"
    v = pkgversion(HSL.HSL_jll)
    return "$(v.major).$(v.minor).$(v.patch)"
end

worker_threads() = Dict{String, Any}(
    "julia_threads" => Threads.nthreads(), "blas_threads" => MadNLPBenchmark.LinearAlgebra.BLAS.get_num_threads(),
    "ipopt_version" => ipopt_version(),
    "hsl_version" => hsl_version(),
)

# Compile the solve path of this process on tiny problems, so that the first real instance a
# new worker gets is not solved twice for it.
function warm_up(config_names, options)
    chosen = [c for c in configs(DEVICE) if first(c) in config_names]
    backend = DEVICE == :cuda ? CUDABackend() : nothing
    for form in ACOPF_FORMS
        solve_case("warm-up", last(acopf_case("case14_ieee", form)), chosen; backend, options, warmup = false, prepare = compile_model, log = config -> "/dev/null")
    end
    "cutest" in SET_NAMES &&
        solve_case("warm-up", cnlp_build("cutest", :hs15), chosen; backend, options, warmup = false, prepare = compile_model, log = config -> "/dev/null")
    return nothing
end
