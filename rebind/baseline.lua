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

local decoders = {
    jpeg = function(bytes)
        return (require("ffi/jpeg").openDocumentFromMem(bytes, true))
    end,
    webp = function(bytes)
        local Blitbuffer = require("ffi/blitbuffer")
        local webp = require("ffi/webp").fromData(bytes)
        local ran, image = pcall(function()
            local frame = webp:getFrameImage(1, true)
            local flat = Blitbuffer.new(webp.width, webp.height, Blitbuffer.TYPE_BBRGB24)
            flat:fill(Blitbuffer.COLOR_WHITE)
            flat:alphablitFrom(frame)
            return flat
        end)
        webp:close()
        if not ran then
            error(image, 0)
        end
        return image
    end,
}

Baseline.koreader = {
    reencode = function(bytes, format)
        local ffi = require("ffi")
        local Jpeg = require("ffi/jpeg")
        local path = require("datastorage"):getDataDir() .. "/cache/rebind-baseline.jpg"
        local image = decoders[format](bytes)
        local pixels = ffi.cast("const unsigned char *", image.data)
        local ran, written, reason = pcall(Jpeg.encodeToFile, path, pixels, image:getWidth(), image:getHeight(), 3,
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

local function too_many_scans(image)
    if image.format ~= "jpeg" then
        return false
    end
    local _, scans = image.bytes:gsub("\255\218", "")
    return scans > MAX_SCANS
end

local function reencode(image, codec)
    if too_many_scans(image) then
        return nil, "it has too many scans to decode safely"
    end
    local ran, out, reason = pcall(codec.reencode, image.bytes, image.format)
    if not ran then
        return nil, tostring(out)
    end
    return out, reason
end

function Baseline.convert(image, codec)
    if not image.progressive and image.format ~= "webp" then
        return image.bytes
    end
    local bytes, reason = reencode(image, codec or Baseline.koreader)
    if bytes then
        return bytes
    end
    reason = tostring(reason)
    logger.warn("Rebind: could not convert a cover to a baseline JPEG:", image.url, reason)
    return nil, reason
end

return Baseline
