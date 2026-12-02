# The problem sets. `SETS[name]()` returns the instances of a set as `name => build`, where
# `build(backend)` returns the model on that backend (`nothing` for the host). Included by
# session.jl after CNLPLib is loaded.
#
# Every instance is a model of a compiled cnlp library (https://cnlplib.madsuite.org), read
# through CNLPLib.jl: on the host through the library's host tier, on a GPU through its device
# tier. Nothing is compiled or decoded when a run starts. The libraries come from the cnlp
# registry, at the channel CNLP_CHANNEL (default `nightly`): cutest (ExaCUTEst.jl), emp
# (ExaModelsPower.jl), cops (COPSBenchmark.jl) and mittelmann (ExaMittelmann.jl).
const CNLP_CHANNEL = get(ENV, "CNLP_CHANNEL", "nightly")
cnlp_lib(name) = CNLPLib.lib(isempty(CNLP_CHANNEL) ? name : "$name@$CNLP_CHANNEL")
cnlp_build(lib, model, args...) = backend -> CNLPModel(cnlp_lib(lib), model, args...; backend)

# The symbol a library exports a model under: its name in lowercase with every other character
# replaced by `_`, and `_` in front of a leading digit (`ba_l1`, `qcqp500_1c`, `_10foldtr`).
function cnlp_prefix(name)
    s = replace(lowercase(name), r"[^a-z0-9_]" => "_")
    return Symbol(isdigit(first(s)) ? "_" * s : s)
end

# The libraries (and the pglib-opf data set) the chosen sets read, installed or loaded once,
# by the coordinating process before any worker starts, so workers never install at once.
const SET_LIBRARIES = Dict("acopf" => ["emp"], "cops" => ["cops"], "mittelmann" => ["mittelmann"],
                           "cutest" => ["cutest"], "smoke" => ["emp", "cops"])
function prepare_libraries(sets)
    for set in sets, lib in get(SET_LIBRARIES, set, String[])
        cnlp_lib(lib)
    end
    if any(in(("acopf", "smoke")), sets)
        try
            CNLPLib.data_file("pglib_opf_case14_ieee")
        catch
            CNLPLib.install("pglib")
        end
    end
    return nothing
end

# The 66 typical-operating-point cases of pglib-opf, each in the polar and in the rectangular form.
const ACOPF_CASES = [
    "case3_lmbd", "case5_pjm", "case14_ieee", "case24_ieee_rts", "case30_as", "case30_ieee",
    "case39_epri", "case57_ieee", "case60_c", "case73_ieee_rts", "case89_pegase", "case118_ieee",
    "case162_ieee_dtc", "case179_goc", "case197_snem", "case200_activ", "case240_pserc",
    "case300_ieee", "case500_goc", "case588_sdet", "case793_goc", "case1354_pegase",
    "case1803_snem", "case1888_rte", "case1951_rte", "case2000_goc", "case2312_goc",
    "case2383wp_k", "case2736sp_k", "case2737sop_k", "case2742_goc", "case2746wop_k",
    "case2746wp_k", "case2848_rte", "case2853_sdet", "case2868_rte", "case2869_pegase",
    "case3012wp_k", "case3022_goc", "case3120sp_k", "case3375wp_k", "case3970_goc",
    "case4020_goc", "case4601_goc", "case4619_goc", "case4661_sdet", "case4837_goc",
    "case4917_goc", "case5658_epigrids", "case6468_rte", "case6470_rte", "case6495_rte",
    "case6515_rte", "case7336_epigrids", "case8387_pegase", "case9241_pegase", "case9591_goc",
    "case10000_goc", "case10192_epigrids", "case10480_goc", "case13659_pegase", "case19402_goc",
    "case20758_epigrids", "case24464_goc", "case30000_goc", "case78484_epigrids",
]
# AC OPF in the polar and rectangular forms: the emp library's acp and acr models, built from
# the pglib-opf case file of the installed data set.
const ACOPF_FORMS = ("polar" => :acp, "rect" => :acr)
acopf_case(name, (label, model)) = "$(name)_$(label)" => cnlp_build("emp", model, "pglib_opf_$name")
acopf_cases(names) = [acopf_case(name, form) for name in names for form in ACOPF_FORMS]

# COPS: the 68 instances of COPS 3.0 (the `.par1`-`.par3` files of its AMPL models: three
# sizes of each of 20 problems, five tetra meshes and three triangle meshes), in the size
# arguments of COPSBenchmark (polygon takes 2nv, chain 4nh + 4).
const COPS_CASES = [
    (:bearing, (50, 50)), (:bearing, (50, 75)), (:bearing, (50, 100)),
    (:camshape, (800,)), (:camshape, (1000,)), (:camshape, (1200,)),
    (:catmix, (100,)), (:catmix, (200,)), (:catmix, (400,)),
    (:chain, (804,)), (:chain, (1604,)), (:chain, (3204,)),
    (:channel, (200,)), (:channel, (400,)), (:channel, (800,)),
    (:dirichlet, (10,)), (:dirichlet, (20,)), (:dirichlet, (40,)),
    (:elec, (50,)), (:elec, (100,)), (:elec, (200,)),
    (:gasoil, (100,)), (:gasoil, (200,)), (:gasoil, (400,)),
    (:glider, (100,)), (:glider, (200,)), (:glider, (400,)),
    (:henon, (10,)), (:henon, (20,)), (:henon, (40,)),
    (:lane_emden, (10,)), (:lane_emden, (20,)), (:lane_emden, (40,)),
    (:marine, (100,)), (:marine, (200,)), (:marine, (400,)),
    (:methanol, (100,)), (:methanol, (200,)), (:methanol, (400,)),
    (:minsurf, (50, 50)), (:minsurf, (50, 75)), (:minsurf, (50, 100)),
    (:pinene, (100,)), (:pinene, (200,)), (:pinene, (400,)),
    (:polygon, (100,)), (:polygon, (200,)), (:polygon, (400,)),
    (:robot, (200,)), (:robot, (400,)), (:robot, (800,)),
    (:rocket, (400,)), (:rocket, (800,)), (:rocket, (1600,)),
    (:steering, (200,)), (:steering, (400,)), (:steering, (800,)),
    (:torsion, (50, 50)), (:torsion, (50, 75)), (:torsion, (50, 100)),
    (:tetra_duct15, ()), (:tetra_duct20, ()), (:tetra_foam5, ()), (:tetra_gear, ()), (:tetra_hook, ()),
    (:triangle_deer, ()), (:triangle_pacman, ()), (:triangle_turtle, ()),
]
# A COPS model with a size takes it as the library model's arguments; the PDE and mesh
# instances (`dirichlet_10`, `tetra_duct15`) are fixed models of the library under their names.
const COPS_FIXED = (:dirichlet, :henon, :lane_emden, :tetra_duct15, :tetra_duct20, :tetra_foam5,
                    :tetra_gear, :tetra_hook, :triangle_deer, :triangle_pacman, :triangle_turtle)
function cops_case((model, args))
    name = string(model) * (isempty(args) ? "" : "_" * join(args, "x"))
    return name => (model in COPS_FIXED ? cnlp_build("cops", Symbol(name)) : cnlp_build("cops", model, args...))
end

# Instances of one COPS model share a compiled model type, and so do the meshes of one kind.
instance_group(set, case) = set == "cops" ? replace(case, r"_[0-9x]+$|(?<=tetra|triangle)_.*$" => "") : case

const SETS = Dict{String, Function}(
    "acopf" => () -> acopf_cases(ACOPF_CASES),
    "cops" => () -> cops_case.(COPS_CASES),
    # the instances scored in Hans Mittelmann's AMPL-NLP benchmark table
    "mittelmann" => () -> [
        name => cnlp_build("mittelmann", cnlp_prefix(name))
            for name in readlines(joinpath(@__DIR__, "sets", "mittelmann.txt"))
    ],
    # the CUTEst problems with at least as many free variables as equality constraints
    "cutest" => () -> [
        name => cnlp_build("cutest", cnlp_prefix(name))
            for name in readlines(joinpath(@__DIR__, "sets", "cutest.txt"))
    ],
    # a few small instances, for a functional check of a configuration and for CI
    "smoke" => () -> vcat(
        acopf_cases(["case14_ieee", "case118_ieee", "case1354_pegase"]),
        cops_case.([(:catmix, (100,)), (:robot, (400,)), (:rocket, (3200,)), (:marine, (400,)), (:gasoil, (800,)), (:steering, (3200,))]),
    ),
)
