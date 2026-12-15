module ContiguousSpans

struct Span
    physical::Int
    destination::Int
    count::Int
end

function rebuild!(spans, physical, destination)
    empty!(spans)
    n = length(physical)
    n == length(destination) || throw(DimensionMismatch("column permutations"))
    n == 0 && return spans
    first = 1
    @inbounds for j in 2:n
        if physical[j] != physical[j-1] + 1 || destination[j] != destination[j-1] + 1
            push!(spans, Span(physical[first], destination[first], j-first))
            first = j
        end
    end
    push!(spans, Span(physical[first], destination[first], n-first+1))
    return spans
end

function rotate!(spans, pivot, physical, destination)
    remaining = pivot
    for i in eachindex(spans)
        span = spans[i]
        if remaining > span.count
            remaining -= span.count
            continue
        end
        left = remaining - 1
        right = span.count - remaining
        physical == span.physical + left && destination == span.destination + left || return false
        if left > 0
            spans[i] = Span(span.physical, span.destination, left)
            if right > 0
                insert!(spans, i+1, Span(physical+1, destination+1, right))
            end
        elseif right > 0
            spans[i] = Span(physical+1, destination+1, right)
        else
            deleteat!(spans,i)
        end
        if !isempty(spans)
            tail = last(spans)
            if physical == tail.physical + tail.count && destination == tail.destination + tail.count
                spans[end] = Span(tail.physical,tail.destination,tail.count+1)
                return true
            end
        end
        push!(spans,Span(physical,destination,1))
        return true
    end
    return false
end

function matches(spans, physical, destination)
    j = 0
    for span in spans
        span.count > 0 || return false
        for offset in 0:span.count-1
            j += 1
            j <= length(physical) == length(destination) || return false
            physical[j] == span.physical+offset && destination[j] == span.destination+offset || return false
        end
    end
    return j == length(physical) == length(destination)
end

end
