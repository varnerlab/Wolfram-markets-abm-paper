@testset "queue" begin
    queue = MyQueue{Int64}()
    @test isempty(queue)
    @test length(queue) == 0
    push!(queue, 10)
    push!(queue, 20)
    push!(queue, 30)
    @test !isempty(queue)
    @test length(queue) == 3
    @test peek(queue) == 10
    @test length(queue) == 3
    @test popfirst!(queue) == 10
    @test popfirst!(queue) == 20
    @test length(queue) == 1
    @test peek(queue) == 30
    @test popfirst!(queue) == 30
    @test isempty(queue)
    @test_throws ArgumentError popfirst!(queue)
end
