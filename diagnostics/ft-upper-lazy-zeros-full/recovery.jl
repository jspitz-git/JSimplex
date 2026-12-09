@inline function recover!(retry::F, f, c) where {F}
    Main.LazyUpper.materialize!(f.work, c.upper, c.signs)
    return retry()
end

@inline function sync_with_capture!(sync::S, capture::C, f, c) where {S,C}
    try
        return sync()
    catch
        recover!(capture, f, c)
        rethrow()
    end
end
