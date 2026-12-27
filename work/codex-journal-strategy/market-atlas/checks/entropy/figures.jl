# Make the offline figures in Julia. Browser controls only select among precomputed panels.
include("ensemble.jl")
const INK = "#14334b"
const TEAL = "#007565"
const RED = "#a64320"
const BLUE = "#245ab0"
const MUTED = "#50677a"
const RULE = "#cbdadb"
const JGRID = collect(-1.5:0.05:1.5)

# Use the same axes, fonts and colors for every displayed value.
function label(io,x,y,text;size=15,color=INK,anchor="middle",weight=400)
    println(io,"""<text x="$x" y="$y" fill="$color" font-size="$size" text-anchor="$anchor" font-weight="$weight">$text</text>""")
end
line(io,x,y,u,v,c=RULE,w=1) = println(io,"""<path d="M$x $y L$u $v" fill="none" stroke="$c" stroke-width="$w"/>""")
fmt(x) = replace(@sprintf("%.3f",x),"-"=>"−")
signed(x) = replace(@sprintf("%+.3f",x),"-"=>"−")
pct(x) = @sprintf("%.1f%%",100x)

# Display a founder's alignment distribution, using the exact number of policies at each alignment.
function founder_panel(table,j)
    e = ensemble(j)
    w = table.count.*exp.(j.*table.A.-e.logZ)
    @assert sum(w)≈1 && abs(sum(w.*table.A)-e.A)<1e-12
    p = cell(j,0,1).p
    side = j<0 ? RED : j>0 ? BLUE : TEAL
    io = IOBuffer()
    x(a) = 442+43a
    y(q) = 189-1100q
    @assert maximum(w)<0.15
    println(io,"""<div class="grid"><div>Policy entropy<b>$(fmt(e.S)) nats</b></div><div>Effective policy count<b>$(@sprintf("%.3f",e.effective/1e6)) million</b></div><div>Mean alignment<b>$(fmt(e.A))</b></div></div>""")
    println(io,"""<svg viewBox="0 0 868 248" role="img" aria-label="Distribution of alignment across all policies, mean $(fmt(e.A))">""")
    label(io,55,18,"Probability of drawing a policy with a given alignment";anchor="start",weight=600)

    # Probability is summed over all policies in each half-unit interval's exact alignment class.
    for k in (0,5,10)
        line(io,43,y(k/100),843,y(k/100))
        label(io,39,y(k/100)+5,"$k%";anchor="end",size=13,color=MUTED)
    end

    # Exact classes are shown with equally spaced bars.
    for (a,q) in zip(table.A,w)
        height = 1100q
        println(io,"""<rect x="$(x(a)-8.6)" y="$(y(q))" width="17.2" height="$height" rx="2" fill="$side"><title>Alignment $a · $(pct(q))</title></rect>""")
    end
    line(io,x(0),33,x(0),190,INK,1.4)

    # Use the same alignment labels when a user changes the coupling.
    for k in -9:3:9
        label(io,x(k),208,replace(string(k),"-"=>"−");color=MUTED)
    end
    label(io,55,236,"Against neighbors";anchor="start",color=RED,weight=600)
    label(io,442,236,"Alignment A";weight=600)
    label(io,830,236,"With neighbors";anchor="end",color=BLUE,weight=600)
    println(io,"</svg>")
    hit = p[1]^2+p[3]^2
    println(io,"""<p>For a moderate positive signal, the probabilities of stepping down, holding and stepping up are <b>$(pct(p[1]))</b>, <b>$(pct(p[2]))</b> and <b>$(pct(p[3]))</b>. If that signal stays fixed, <b>$(pct(hit))</b> reach an endpoint. Of those, <b>$(pct(p[3]^2/hit))</b> reach Buy.</p>""")
    return String(take!(io))
end

# A point represents one complete pair of simulated markets. Color encodes only the sign of the difference.
function paired_plot(t)
    c = filter(:arm=>==("contrarian"),t)
    f = filter(:arm=>==("following"),t)
    @assert c.seed==f.seed && nrow(c)==32
    delta = f.abs10.-c.abs10
    lim = ceil(maximum(abs,delta)*20)/20 # round the half-width up to a multiple of 0.05
    x(d) = 483+275d/lim
    io = IOBuffer()
    println(io,"""<svg viewBox="0 0 870 314" role="img" aria-label="Following minus contrarian change in ten-minute absolute growth autocorrelation, eight starts per network">""")
    label(io,208,20,"Higher for contrarian";anchor="start",weight=600,color=RED)
    label(io,758,20,"Higher for following";anchor="end",weight=600,color=BLUE)
    label(io,826,20,"Mean";weight=600)

    # Align all networks on the same zero line.
    for k in range(-lim,lim;length=5)
        line(io,x(k),34,x(k),264,iszero(k) ? INK : RULE,iszero(k) ? 1.6 : 1)
        label(io,x(k),282,iszero(k) ? "0" : signed(k);size=14,color=MUTED)
    end

    # Stack nearby markers in alternating rows without changing a measured horizontal position.
    for (i,(graph,name)) in enumerate(zip(["grid","smallworld","preferential","random"],
            ["Grid","Small world","Preferential attachment","Random"]))
        m = findall(==(graph),c.graph)
        yy = i*57+7
        @assert length(m)==8
        label(io,2,yy+5,name;anchor="start",weight=600)
        line(io,208,yy,758,yy)
        label(io,826,yy+5,signed(mean(delta[m]));weight=600)
        points = Tuple{Float64,Float64}[]

        # Place each point at the closest free height above or below its guide.
        for u in sort(m;by=k->delta[k])
            dx = x(delta[u])
            dy = first(v for v in (0,-11,11,-22,22,-33,33,-44) if all(z->hypot(z[1]-dx,z[2]-v)>10.5,points))
            @assert abs(dy)<=22
            push!(points,(dx,dy))
            fill = delta[u]>0 ? BLUE : RED
            println(io,"""<circle cx="$dx" cy="$(yy+dy)" r="5.4" fill="$fill" stroke="white" stroke-width="0.8"><title>Start $(c.case_index[u]) · $(signed(delta[u]))</title></circle>""")
        end
    end
    label(io,483,308,"Difference in autocorrelation at ten minutes";weight=600)
    println(io,"</svg>")
    return String(take!(io))
end


# Show the paired change and its uncertainty around the zero-effect line on the same vertical scale.
function response_plot(curves)
    io = IOBuffer()
    println(io,"""<svg viewBox="0 0 870 287" role="img" aria-label="Changes in signed and absolute growth autocorrelation with pointwise 95 percent paired intervals">""")
    high = ceil(20maximum(curves.hi))/20
    low = floor(20minimum(curves.lo))/20
    y(v) = 42+178*(high-v)/(high-low)
    @assert high>0>low

    # The only difference between plots is whether the growth rate enters with its sign or magnitude.
    for (i,kind) in enumerate(["signed","absolute"])
        left = 57+434*(i-1)
        x(k) = left+352*(k-1)/49
        t = filter(:kind=>==(kind),curves)
        @assert t.k==1:50 && all(t.lo.<=t.hi)
        name = i==1 ? "Signed growth rates" : "Absolute growth rates"
        label(io,left,20,name;anchor="start",size=17,weight=650)

        # Label the common vertical scale in autocorrelation units.
        for q in low:0.05:high
            line(io,left,y(q),x(50),y(q),RULE)
            s = abs(q)<1e-9 ? "0" : replace(@sprintf("%.2f",q),"-"=>"−")
            label(io,left-9,y(q)+4,s;size=13,anchor="end",color=MUTED)
        end
        points(idx,v) = join(["$(round(x(k);digits=2)),$(round(y(v[k]);digits=2))" for k in idx]," ")
        polygon = points(1:50,t.lo)*" "*points(50:-1:1,t.hi)
        println(io,"""<polygon fill="#a7dace" opacity=".78" points="$polygon"/>""")
        line(io,left,y(0),x(50),y(0),INK,1.5)
        println(io,"""<polyline points="$(points(1:50,t.change))" fill="none" stroke="$TEAL" stroke-width="2.4"/>""")

        # Emphasize the lag chosen in advance for the fixed-policy comparison.
        for k in (1,10,20,30,40,50)
            label(io,x(k),242,k;size=14,color=MUTED)
        end
        println(io,"""<circle cx="$(x(10))" cy="$(y(t.change[10]))" r="4.8" fill="$TEAL" stroke="white"/>""")
        label(io,x(25),271,"Lag in minutes";weight=600)
    end
    println(io,"</svg>")
    return String(take!(io))
end
