# Wolfram.jl — apply the lookup tables of the traders to the grid.

"""
    solve(rule::MyTwoDimensionalTotalisticWolframRuleModel, grid::Array{Int64,2};
        steps::Int64 = 1) -> Dict{Int64, Array{Int64,2}}

Apply one rule to every interior trader for `steps` time steps.

### Arguments
- `rule`: the rule that every interior trader uses.
- `grid`: the starting intentions (Buy = 0, Hold = 1, Sell = 2).
- `steps = 1`: the number of time steps.

### Returns
- A dictionary from the step index to the grid at that step. Step 0 is the
  starting grid. The first and last rows and columns never change. They hold
  the technical traders along the edge.
"""
function solve(rule::MyTwoDimensionalTotalisticWolframRuleModel, grid::Array{Int64,2};
    steps::Int64 = 1)::Dict{Int64, Array{Int64,2}}

    # Initialize -
    frames = Dict{Int64, Array{Int64,2}}();
    frames[0] = grid;
    Q = rule.neighborhoodstatesmap;
    decision = rule.rule;
    w = rule.weights;
    radius = rule.radius;
    nrows, ncols = size(grid);
    tmp = Vector{Float64}(undef, radius);

    # main loop: every interior trader reads the same four neighbors of the current grid -
    for step in 1:steps
        current = frames[step - 1];
        next = copy(current);
        for r in 2:nrows-1
            for c in 2:ncols-1
                tmp[1] = current[r, c - 1]; # left
                tmp[2] = current[r, c + 1]; # right
                tmp[3] = current[r - 1, c]; # up
                tmp[4] = current[r + 1, c]; # down
                μ = dot(w, tmp);
                next[r, c] = decision[Q[round(μ, digits = 2)]];
            end
        end
        frames[step] = next;
    end

    return frames;
end

"""
    solve(agents::Vector{MySimpleTwoDimensionalAgentModel}, world::MyTwoDimensionalFixedBoundaryGridWorld;
        initial::Array{Int64,2}, steps::Int64 = 1,
        exclude::Set{Tuple{Int64,Int64}} = Set{Tuple{Int64,Int64}}()) -> Dict{Int64, Array{Int64,2}}

Apply the rule of each trader for `steps` time steps. Traders may hold
different rules.

### Arguments
- `agents`: the traders. Each trader holds its own rule and its neighbors.
- `world`: the grid world, which holds the seat of each trader.
- `initial`: the starting intentions (Buy = 0, Hold = 1, Sell = 2).
- `steps = 1`: the number of time steps.
- `exclude`: seats that are never updated.

### Returns
- A dictionary from the step index to the grid at that step. Step 0 is the
  starting grid. Traders in the first and last rows and columns are skipped,
  so the intentions of the technical traders along the edge are preserved.
"""
function solve(agents::Vector{MySimpleTwoDimensionalAgentModel}, world::MyTwoDimensionalFixedBoundaryGridWorld;
    initial::Array{Int64,2}, steps::Int64 = 1,
    exclude::Set{Tuple{Int64,Int64}} = Set{Tuple{Int64,Int64}}())::Dict{Int64, Array{Int64,2}}

    # Initialize -
    frames = Dict{Int64, Array{Int64,2}}();
    frames[0] = copy(initial);
    nrows = world.height;
    ncols = world.width;

    # main loop: every trader reads the current grid and writes the next grid -
    for step in 1:steps
        current = frames[step - 1];
        next = copy(current);

        for agent in agents
            pos = world.states[agent.index];
            r = pos[1];
            c = pos[2];

            # Skip the edge of the grid and the excluded seats -
            if r == 1 || r == nrows || c == 1 || c == ncols
                continue;
            end
            if pos ∈ exclude
                continue;
            end

            rule = agent.rule;
            w = rule.weights;
            Q = rule.neighborhoodstatesmap;
            decision = rule.rule;
            radius = rule.radius;

            # Read the intentions of the neighbors. A missing neighbor (-1) counts as Hold -
            tmp = Vector{Float64}(undef, radius);
            for i in 1:radius
                j = agent.connections[i];
                if j == -1
                    tmp[i] = 1.0;
                else
                    neighbor = world.states[j];
                    tmp[i] = Float64(current[neighbor[1], neighbor[2]]);
                end
            end

            μ = dot(w, tmp);
            next[r, c] = decision[Q[round(μ, digits = 2)]];
        end

        frames[step] = next;
    end

    return frames;
end
