module LazyUpper

@inline function value_at(work, reached, signs, id)
    @inbounds return reached[id] ? work[id] : ifelse(signs[id], -0.0, 0.0)
end

function prepare_reached!(work, reached_ids, seed)
    @inbounds for id in reached_ids
        work[id] = 0.0
    end
    @inbounds work[seed] = 1.0
    return nothing
end

function copy_both!(row, spike, work, upper, history, reached, signs)
    for i in eachindex(history)
        value = value_at(work, reached, signs, upper[i])
        row[i] = value
        spike[history[i]] = value
    end
    return nothing
end

function materialize!(work, reached, signs)
    @inbounds for id in eachindex(work, reached, signs)
        work[id] = value_at(work, reached, signs, id)
    end
    return nothing
end

end
