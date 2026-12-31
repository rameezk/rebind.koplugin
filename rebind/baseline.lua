local logger = require("logger")

local Baseline = {}

local QUALITY = 90
local MAX_SCANS = 100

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

local function reencode(bytes, codec)
    local _, scans = bytes:gsub("\255\218", "")
    if scans > MAX_SCANS then
        return nil, "it has too many scans to decode safely"
    end
    local ran, out, reason = pcall(codec.reencode, bytes)
    if not ran then
        return nil, tostring(out)
    end
    return out, reason
end

function Baseline.convert(image, codec)
    if not image.progressive then
        return image.bytes
    end
    local bytes, reason = reencode(image.bytes, codec or Baseline.koreader)
    if bytes then
        return bytes
    end
    reason = tostring(reason)
    logger.warn("Rebind: could not convert a cover to a baseline JPEG:", image.url, reason)
    return nil, reason
end

return Baseline
