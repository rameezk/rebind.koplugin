local Images = {}

local function be16(n)
    return string.char(math.floor(n / 256) % 256, n % 256)
end

local function be32(n)
    return be16(math.floor(n / 65536)) .. be16(n % 65536)
end

local function pad(head, size, tail)
    local fill = size - #head - #tail
    if fill < 0 then
        fill = 0
    end
    return head .. string.rep("x", fill) .. tail
end

local function jpeg(frame, width, height, size)
    local sof = "\255" .. frame .. be16(17) .. "\8" .. be16(height) .. be16(width) .. "\3\1\34\0\2\17\1\3\17\1"
    return pad("\255\216" .. sof, size or 5000, "\255\217")
end

function Images.jpeg(width, height, size)
    return jpeg("\192", width, height, size)
end

function Images.progressive_jpeg(width, height, size)
    return jpeg("\194", width, height, size)
end

function Images.png(width, height, size)
    local ihdr = be32(13) .. "IHDR" .. be32(width) .. be32(height) .. "\8\2\0\0\0" .. "\0\0\0\0"
    return pad("\137PNG\13\10\26\10" .. ihdr, size or 5000, "")
end

local function le(n, count)
    local out = ""
    for _i = 1, count do
        out = out .. string.char(n % 256)
        n = math.floor(n / 256)
    end
    return out
end

local function webp(chunk, data, size)
    return pad("RIFF" .. le((size or 5000) - 8, 4) .. "WEBP" .. chunk .. le((size or 5000) - 20, 4) .. data, size or 5000, "")
end

function Images.webp(width, height, size)
    return webp("VP8 ", "\0\0\0\157\1\42" .. le(width, 2) .. le(height, 2), size)
end

function Images.webp_lossless(width, height, size)
    return webp("VP8L", "\47" .. le((width - 1) + (height - 1) * 16384, 4), size)
end

function Images.webp_extended(width, height, size)
    return webp("VP8X", "\0\0\0\0" .. le(width - 1, 3) .. le(height - 1, 3), size)
end

return Images
