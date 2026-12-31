local _ = require("gettext")

local Cover = require("rebind/cover")
local Isbn = require("rebind/isbn")

local Fields = {}

local PREVIEW_LIMIT = 300

function Fields.preview_text(text)
    if type(text) ~= "string" or text == "" then
        return text
    end
    local flat = text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if #flat <= PREVIEW_LIMIT then
        return flat
    end
    local cut = PREVIEW_LIMIT
    while cut > 0 do
        local b = flat:byte(cut + 1)
        if not b or b < 0x80 or b > 0xBF then
            break
        end
        cut = cut - 1
    end
    return flat:sub(1, cut) .. "…"
end

function Fields.join_authors(authors)
    if type(authors) ~= "table" then
        return ""
    end
    return table.concat(authors, ", ")
end

function Fields.split_authors(text)
    local out = {}
    if type(text) ~= "string" then
        return out
    end
    for part in (text .. ","):gmatch("([^,]*),") do
        local name = part:gsub("^%s+", ""):gsub("%s+$", "")
        if name ~= "" then
            out[#out + 1] = name
        end
    end
    return out
end

Fields.join_list = Fields.join_authors
Fields.split_list = Fields.split_authors

function Fields.format_index(v)
    if v == nil or v == "" then
        return ""
    end
    local n = tonumber(v)
    if n then
        if n == math.floor(n) then
            return tostring(math.floor(n))
        end
        return tostring(n)
    end
    return tostring(v)
end

function Fields.series_text(name, index)
    if not name or name == "" then
        return ""
    end
    local idx = Fields.format_index(index)
    if idx ~= "" then
        return name .. " #" .. idx
    end
    return name
end

local function trim(text)
    if type(text) ~= "string" then
        return ""
    end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function text_field(key, label, editor, current_value, new_value, apply)
    return {
        key = key,
        label = label,
        editor = editor,
        current_value = current_value or "",
        new_value = new_value or "",
        is_empty = function(raw)
            return trim(raw) == ""
        end,
        display = function(raw)
            return raw
        end,
        to_input = function(raw)
            return raw or ""
        end,
        from_input = function(input)
            return trim(input)
        end,
        apply = apply,
    }
end

local function translates_as_one_string(field)
    field.translatable = true
    field.to_translate = function(raw)
        return { type(raw) == "string" and raw or "" }
    end
    field.from_translated = function(_, texts)
        return trim(texts[1])
    end
    return field
end

local function title_field(current, proposed)
    local field = text_field("title", _("Title"), "text", current.title, proposed.title,
        function(changes, raw)
            changes.title = trim(raw)
        end)
    return field
end

local function description_field(current, proposed)
    local field = text_field("description", _("Description"), "longtext",
        current.description, proposed.description,
        function(changes, raw)
            changes.description = trim(raw)
        end)
    field.display = Fields.preview_text
    field.same = function(a, b)
        return trim(a) == trim(b)
    end
    return translates_as_one_string(field)
end

local function author_field(current, proposed)
    return {
        key = "author",
        label = _("Author(s)"),
        editor = "authors",
        current_value = type(current.authors) == "table" and current.authors or {},
        new_value = type(proposed.authors) == "table" and proposed.authors or {},
        is_empty = function(raw)
            return type(raw) ~= "table" or #raw == 0
        end,
        display = Fields.join_authors,
        to_input = Fields.join_authors,
        from_input = Fields.split_authors,
        apply = function(changes, raw)
            changes.authors = type(raw) == "table" and raw or {}
        end,
    }
end

local function genres_field(current, proposed)
    return {
        key = "genre",
        label = _("Genre(s)"),
        editor = "genres",
        current_value = type(current.genres) == "table" and current.genres or {},
        new_value = type(proposed.genres) == "table" and proposed.genres or {},
        is_empty = function(raw)
            return type(raw) ~= "table" or #raw == 0
        end,
        display = Fields.join_list,
        to_input = Fields.join_list,
        from_input = Fields.split_list,
        translatable = true,
        to_translate = function(raw)
            return type(raw) == "table" and raw or {}
        end,
        from_translated = function(_, texts)
            local out = {}
            for _, text in ipairs(texts) do
                local name = trim(text)
                if name ~= "" then
                    out[#out + 1] = name
                end
            end
            return out
        end,
        apply = function(changes, raw)
            changes.genres = type(raw) == "table" and raw or {}
        end,
    }
end

local function language_field(current, proposed)
    return text_field("language", _("Language"), "text", current.language, proposed.language,
        function(changes, raw)
            changes.language = trim(raw)
        end)
end

local function publisher_field(current, proposed)
    return text_field("publisher", _("Publisher"), "text", current.publisher, proposed.publisher,
        function(changes, raw)
            changes.publisher = trim(raw)
        end)
end

local function proposed_isbn(proposed)
    return Isbn.to_13(proposed.isbn) or Isbn.to_13(proposed.lookup_isbn) or proposed.isbn
end

local function isbn_field(current, proposed)
    local field = text_field("isbn", _("ISBN"), "text",
        current.isbn_13 or current.isbn_10, proposed_isbn(proposed),
        function(changes, raw)
            local text = trim(raw)
            changes.isbn = text == "" and "" or Isbn.to_13(text)
        end)
    field.same = function(a, b)
        return (Isbn.to_13(a) or trim(a)) == (Isbn.to_13(b) or trim(b))
    end
    field.from_input = function(input)
        local text = trim(input)
        return Isbn.to_13(text) or text
    end
    field.validate = function(input)
        local text = trim(input)
        if text ~= "" and not Isbn.to_13(text) then
            return _("Enter a valid ISBN, or leave it empty to clear.")
        end
        return nil
    end
    return field
end

local function series_field(current, proposed)
    return {
        key = "series",
        label = _("Series"),
        editor = "series",
        current_value = { name = current.series, index = current.series_index },
        new_value = { name = proposed.series, index = proposed.series_index },
        is_empty = function(raw)
            return type(raw) ~= "table" or trim(raw.name) == ""
        end,
        display = function(raw)
            if type(raw) ~= "table" then
                return ""
            end
            return Fields.series_text(raw.name, raw.index)
        end,
        to_input = function(raw)
            if type(raw) ~= "table" then
                return { name = "", index = "" }
            end
            return { name = raw.name or "", index = Fields.format_index(raw.index) }
        end,
        from_input = function(input)
            input = type(input) == "table" and input or {}
            local name = trim(input.name)
            if name == "" then
                return { name = "", index = nil }
            end
            local index = trim(input.index)
            return { name = name, index = index ~= "" and index or nil }
        end,
        apply = function(changes, raw)
            if type(raw) ~= "table" or trim(raw.name) == "" then
                changes.series = ""
                changes.series_index = nil
                return
            end
            changes.series = trim(raw.name)
            changes.series_index = raw.index
        end,
    }
end

local function first_published_field(current, proposed)
    local field = text_field("first_published", _("First published"), "text",
        current.first_published, proposed.first_published,
        function(changes, raw)
            changes.first_published = trim(raw)
        end)
    field.validate = function(input)
        local text = trim(input)
        if text ~= "" and not text:match("^%d%d%d%d$") then
            return _("Enter a 4-digit year, or leave it empty to clear.")
        end
        return nil
    end
    return field
end

local function cover_size_text(image)
    return string.format("%d×%d", image.width, image.height)
end

local function is_image(raw)
    return type(raw) == "table" and raw.bytes ~= nil
end

local function current_cover_value(current)
    if current.has_cover ~= true then
        return {}
    end
    if not is_image(current.cover_image) then
        return { unreadable = true }
    end
    local copy = { url = current.cover_source }
    for key, value in pairs(current.cover_image) do
        copy[key] = value
    end
    return copy
end

local function same_cover(a, b)
    if not (is_image(a) and is_image(b)) then
        return false
    end
    return a.bytes == b.bytes or (a.url ~= nil and a.url == b.url)
end

local function original_cover_value(current)
    local recorded = current.original_cover
    if recorded == nil then
        return nil
    end
    if recorded == "none" then
        return { original = true }
    end
    if is_image(current.original_cover_image) then
        local copy = { original = true }
        for key, value in pairs(current.original_cover_image) do
            copy[key] = value
        end
        return copy
    end
    return { original = true, unreadable = true }
end

local function cover_field(current, proposed)
    local image = proposed.cover_image
    local offered = is_image(image) and Cover.offered(current, image.url)
    local original = original_cover_value(current)
    if not offered and not original then
        return nil
    end
    return {
        key = "cover",
        label = _("Cover"),
        hint = _("Hold to view"),
        kind = "image",
        current_value = current_cover_value(current),
        new_value = offered and image or {},
        original_value = original,
        is_empty = function(raw)
            return not (is_image(raw) or raw.unreadable)
        end,
        same = same_cover,
        display = function(raw)
            if is_image(raw) then
                return cover_size_text(raw)
            end
            return raw.unreadable and _("cover") or _("no cover")
        end,
        default_choice = function(field)
            return field.is_empty(field.current_value) and "new" or "current"
        end,
        apply = function(changes, raw)
            if raw.original then
                changes.restore_cover = true
            elseif is_image(raw) then
                changes.cover = raw
            end
        end,
    }
end

function Fields.build(current, proposed)
    current = current or {}
    proposed = proposed or {}
    local fields = {
        title_field(current, proposed),
        author_field(current, proposed),
        series_field(current, proposed),
        first_published_field(current, proposed),
        genres_field(current, proposed),
        language_field(current, proposed),
        publisher_field(current, proposed),
        isbn_field(current, proposed),
        description_field(current, proposed),
    }
    local cover = cover_field(current, proposed)
    if cover then
        table.insert(fields, 1, cover)
    end
    return fields
end

return Fields
