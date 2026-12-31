local logger = require("logger")

local Baseline = {}

local QUALITY = 90

local function read_and_remove(path)
    local file = io.open(path, "rb")
    local bytes = file and file:read("*a")
    if file then
        file:close()
    end
    os.remove(path)
    return bytes
end

Baseline.koreader = {
    reencode = function(bytes)
        local ffi = require("ffi")
        local Jpeg = require("ffi/jpeg")
        local path = require("datastorage"):getDataDir() .. "/cache/rebind-baseline.jpg"
        local image, width, height = Jpeg.openDocumentFromMem(bytes, true)
        local pixels = ffi.cast("const unsigned char *", image.data)
        local ran, written, reason = pcall(Jpeg.encodeToFile, path, pixels, width, height, 3,
            QUALITY, image.stride, ffi.C.TJSAMP_444)
        image:free()
        local out = read_and_remove(path)
        if not ran then
            return nil, written
        end
        if not written then
            return nil, reason
        end
        if not out or out:sub(-2) ~= "\255\217" then
            return nil, "the converted file was not written completely"
        end
        return out
    end,
}

function Baseline.convert(image, codec)
    if not image.progressive then
        return image.bytes
    end
    local ran, bytes, reason = pcall((codec or Baseline.koreader).reencode, image.bytes)
    if ran and bytes then
        return bytes
    end
    if not ran then
        reason = bytes
    end
    reason = tostring(reason)
    logger.warn("Rebind: could not convert a cover to a baseline JPEG:", image.url, reason)
    return nil, reason
end

return Baseline
