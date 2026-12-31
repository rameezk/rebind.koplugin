local FakeCodec = {}

function FakeCodec.new(output, reason)
    local codec = { calls = {} }
    codec.reencode = function(bytes)
        codec.calls[#codec.calls + 1] = bytes
        return output, reason
    end
    return codec
end

return FakeCodec
