module AdaptiveSpans

const WIDTH = 16
const ON = WIDTH * 4096
const OFF = WIDTH * 2048

mutable struct Window
    const lengths::Vector{Int}
    index::Int
    count::Int
    total::Int
    enabled::Bool
end
Window() = Window(zeros(Int,WIDTH),1,0,0,false)

# Reset between solves. A refactorization invalidates the span metadata,
# but is not a boundary in the sequence of paired calls.
function reset!(w::Window)
    fill!(w.lengths,0)
    w.index, w.count, w.total, w.enabled = 1, 0, 0, false
    return nothing
end

@inline function observe!(w::Window, prefix::Int)
    i = w.index
    w.total += prefix - w.lengths[i]
    w.lengths[i] = prefix
    w.index = i == WIDTH ? 1 : i + 1
    w.count = min(w.count + 1, WIDTH)
    w.enabled = w.count == WIDTH && w.total >= (w.enabled ? OFF : ON)
    return w.enabled
end

end
