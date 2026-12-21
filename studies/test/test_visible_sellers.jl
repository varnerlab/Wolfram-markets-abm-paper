# Keep the figure driver and its dependencies local to these observation tests.
module VisibleSellerTests

using Test
include(joinpath(@__DIR__, "..", "figures", "visible-sellers.jl"))

# Move the same visible sell signal from a popular seat to one with no followers.
@testset "Directed links to public sell colors" begin

    # Three traders follow seat one and one trader follows seat two on exchange A.
    a = (; reading=ReadColors(), number_of_colors=5, graph=(; followed=[[2], [1], [1], [1]]),
        lastcolors=[-2, -1, 0, 2], colors=[2, -2, -2, -2])
    b = (; reading=ReadColors(), number_of_colors=7, graph=(; followed=[[2], [3], [1]]),
        lastcolors=[-2, -3, 0], colors=[-3, -3, -3])
    counts = (followercounts(a), followercounts(b))
    @test counts == ([3, 1, 0, 0], [1, 1, 1])
    @test visiblecounts((a, b), counts) == (2, 4)

    # The seller count stays fixed, but the first exchange contributes no exposed links.
    a.lastcolors[1] = 0
    a.lastcolors[3] = -2
    @test visiblecounts((a, b), counts) == (2, 1)

    # Replacements show neutral even when internal color buffers still contain sell endpoints.
    a.lastcolors[3] = 0
    b.lastcolors[2] = 0
    @test visiblecounts((a, b), counts) == (0, 0)

    # An omitted exchange or incorrect reading would distort the public counts.
    @test_throws AssertionError visiblecounts((a, b), (counts[1],))
    @test_throws AssertionError followercounts(merge(a, (; reading=ReadIntentions())))
end

end
