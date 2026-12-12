# the definition of spec section 3.2, with exact fractions -
function binbyfraction(total, largest, B, rounding)
    x = B * total // largest
    lower = floor(Int64, x)
    if (x - lower != 1 // 2)
        return round(Int64, x)
    elseif (rounding isa RoundHalfDown)
        return lower
    elseif (rounding isa RoundHalfTowardZero)
        return x > 0 ? lower : lower + 1
    else
        return x > 0 ? lower + 1 : lower
    end
end

@testset "the bin against its definition" begin
    for rounding in (RoundHalfTowardZero(), RoundHalfDown(), RoundHalfAwayFromZero()), S in 1:3, B in 1:7, m in 1:12
        for total in (-S * m):(S * m)
            @test neighborhoodbin(total, S * m, B, rounding) == binbyfraction(total, S * m, B, rounding)
        end
    end
end

@testset "the three cases of spec section 3.3, ties, and no followed trader" begin
    away = RoundHalfAwayFromZero()
    @test [neighborhoodbin(c, 4, 4, away) for c in -4:4] == collect(-4:4)            # S m = B: the bin is the sum
    @test [neighborhoodbin(c, 1, 2, away) for c in -1:1] == [-2, 0, 2]               # S m < B: bins -1 and 1 are never reached
    @test sort(unique([neighborhoodbin(c, 60, 2, away) for c in -60:60])) == collect(-2:2)   # S m > B: 121 sums, 5 bins
    @test neighborhoodbin(2, 8, 2, away) == 1                                         # one of four at the Buy end: the value 0.5
    @test neighborhoodbin(2, 8, 2, RoundHalfTowardZero()) == 0
    @test neighborhoodbin(-2, 8, 2, RoundHalfDown()) == -1
    @test neighborhoodbin(0, 0, 2, away) == 0
    @test_throws ArgumentError neighborhoodbin(9, 8, 2, away)
    @test_throws ArgumentError neighborhoodbin(0, -1, 2, away)
    @test_throws ArgumentError neighborhoodbin(0, 8, 0, away)
end

@testset "nine bins with intentions read: the formulas of the package before this plan" begin
    for followed in 1:16, total in (-followed):followed
        zero = total >= 0 ? cld(8 * total - followed, 2 * followed) : fld(8 * total + followed, 2 * followed)
        @test neighborhoodbin(total, followed, 4, RoundHalfTowardZero()) == zero
        @test neighborhoodbin(total, followed, 4, RoundHalfDown()) == cld(8 * total - followed, 2 * followed)
    end
end
