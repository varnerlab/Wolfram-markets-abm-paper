# Check all precomputed slider positions and render the two static report panels for review.
include("figures.jl")
table = density()
live = CSV.read(joinpath(OUT,"measured.csv"),DataFrame;ntasks=1)
panels = [founder_panel(table,j) for j in JGRID]
@assert length(panels)==61 && length(unique(panels))==61
a = match(r"(?s)<svg.*?</svg>",panels[46]).match
b = paired_plot(live)

# Render the same SVG geometry as the offline display.
for (name,svg) in (("founder",a),("paired",b))
    file = joinpath(OUT,"logs",name*".svg")
    write(file,replace(svg,"<svg "=>"<svg xmlns=\"http://www.w3.org/2000/svg\" font-family=\"Arial\" "))
end
