# Files.jl — load price data, and save and load Model A runs.

"""
    load_price_data(path::String) -> DataFrame

Load price bars from a CSV file.

### Arguments
- `path`: the path to the CSV file, with the columns `Open`, `High`, `Low`, and
  `Close` and a date or time column.

### Returns
- The price bars.
"""
function load_price_data(path::String)::DataFrame
    return CSV.read(path, DataFrame);
end

"""
    save_simulation(path::String, result::MySimulationResult)

Save a Model A run to a JLD2 file.

### Arguments
- `path`: the path of the file to write.
- `result`: the output of the Model A `simulate`.
"""
function save_simulation(path::String, result::MySimulationResult)

    data = Dict{String,Any}();
    data["frames"] = result.frames;
    data["prices"] = result.prices;
    data["net_imbalance"] = result.net_imbalance;
    data["edge_states"] = result.edge_states;
    save(path, data);
    return nothing;
end

"""
    load_simulation(path::String) -> MySimulationResult

Load a Model A run that `save_simulation` wrote.
"""
function load_simulation(path::String)::MySimulationResult
    d = load(path);
    return MySimulationResult(d["frames"], d["prices"], d["net_imbalance"], d["edge_states"]);
end
