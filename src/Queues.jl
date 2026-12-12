# ------------------------------------------------------------------------------------------------ #
# Queues.jl
#
# A first-in-first-out (FIFO) queue: the item added first is the first item removed, like a
# checkout line. The market keeps its pending orders in a `MyQueue`. The queue stores its items
# in an ordinary `Vector` held in a private `items` field. Besides the methods of this file, only
# the order functions of the market in Market.jl reach the field `items` directly.
#
# Public types and functions:
#
#   MyQueue{T}                 a FIFO queue that holds items of type T
#   push!(queue, value)        adds value to the back of a queue
#   popfirst!(queue)           removes and returns the front item of a queue
#   peek(queue)                returns the next item to be removed, without removing it
#   isempty(queue) / length(queue)  report whether a queue is empty, and how many items it holds
# ------------------------------------------------------------------------------------------------ #

"""
    MyQueue{T}

A first-in-first-out (FIFO) queue that holds items of type `T`. The item pushed first is the
first item removed. The queue stores its items in a `Vector{T}`, with the front of the queue
at the start of the vector and the back at the end.

Interact with a queue only through `push!`, `popfirst!`, `peek`, `isempty`, and `length`. The
`items` field is internal, private by convention, and may change without notice. The order
functions of the market in `src/Market.jl` are the one exception. The three functions that match
the orders, let the dealer fill the orders, and remove the orders of the players who leave read the
vector `items` of the buy queue or the sell queue and rewrite that vector in place, in one pass, so
that each order that stays in its queue, such as an order that cannot trade, keeps its place. The two
functions that cancel the Buy orders of a panic group and take the draws of the fill rule
`ChanceFill(chance)` only read the vector `items`.

### Fields
- `items::Vector{T}`: the stored items in arrival order. The first entry is the front of the
  queue.

### Constructors
- `MyQueue{T}()`: an empty queue that will hold items of type `T`.
- `MyQueue{T}(items::Vector{T})`: a queue that starts with the given items; the first entry is
  the front.

### Example
```julia
queue = MyQueue{Char}();   # an empty queue of characters
push!(queue, 'a');
push!(queue, 'b');
peek(queue)                # 'a', the item pushed first
popfirst!(queue)           # removes and returns 'a'
length(queue)              # 1
```
"""
struct MyQueue{T}
    items::Vector{T} # the stored items in arrival order; the first entry is the front of the queue
end

# The outer constructor MyQueue{T}() makes an empty queue of items of type T -
MyQueue{T}() where {T} = MyQueue{T}(Vector{T}())

"""
    push!(queue::MyQueue, value) -> MyQueue

Add `value` to the back of `queue`. The queue is changed in place.

### Arguments
- `queue::MyQueue`: the queue to add to.
- `value`: the item to add. Julia converts it to the queue's item type `T`, and throws an
  error if it cannot.

### Returns
- `MyQueue`: the same queue, now holding `value` at the back.

### Example
```julia
queue = MyQueue{Int64}();
push!(queue, 5);   # the queue now holds one item
```
"""
Base.push!(queue::MyQueue, value) = (push!(queue.items, value); queue) # (a; b) runs a, then b, and gives the value of b: we add value to the end of the vector, then return the queue

"""
    popfirst!(queue::MyQueue) -> T

Remove the front item of `queue` and return it. The queue is changed in place.

### Arguments
- `queue::MyQueue`: the queue to remove from.

### Returns
- `T`: the item at the front, i.e., the oldest item in the queue.

### Throws
- `ArgumentError`: the queue is empty.

### Example
```julia
queue = MyQueue{Int64}([7, 8]);
popfirst!(queue)   # 7, the oldest item
```
"""
Base.popfirst!(queue::MyQueue) = popfirst!(queue.items) # the front of the queue is the first entry of the vector

"""
    peek(queue::MyQueue) -> T

Return the front item of `queue` without removing it.

### Arguments
- `queue::MyQueue`: the queue to look at.

### Returns
- `T`: the item that `popfirst!` would remove next.

### Throws
- `BoundsError`: the queue is empty.

### Example
```julia
queue = MyQueue{Int64}([7, 8]);
peek(queue)   # 7, and the queue still holds two items
```
"""
Base.peek(queue::MyQueue) = first(queue.items) # the first entry of the vector is the front of the queue

"""
    isempty(queue::MyQueue) -> Bool

Return `true` when `queue` holds no items, and `false` otherwise.

### Arguments
- `queue::MyQueue`: the queue to check.

### Returns
- `Bool`: `true` for an empty queue.

### Example
```julia
isempty(MyQueue{Int64}())   # true
```
"""
Base.isempty(queue::MyQueue) = isempty(queue.items)

"""
    length(queue::MyQueue) -> Int

Return the number of items in `queue`.

### Arguments
- `queue::MyQueue`: the queue to count.

### Returns
- `Int`: the number of items the queue holds.

### Example
```julia
length(MyQueue{Int64}([7, 8]))   # 2
```
"""
Base.length(queue::MyQueue) = length(queue.items)
