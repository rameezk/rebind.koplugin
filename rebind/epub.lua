local Archiver = require("ffi/archiver")
local Baseline = require("rebind/baseline")
local Cover = require("rebind/cover")
local Isbn = require("rebind/isbn")
local SLAXML = require("rebind/vendor/slaxdom")

local DC_NS = "http://purl.org/dc/elements/1.1/"

local Epub = {}

function Epub.is_epub(path)
    return type(path) == "string" and path:lower():match("%.epub$") ~= nil
end

local function is_element(node)
    return type(node) == "table" and node.type == "element"
end

local function child_elements(el)
    local out = {}
    for _, kid in ipairs(el.kids) do
        if is_element(kid) then
            out[#out + 1] = kid
        end
    end
    return out
end

local function is_dc(el, localname)
    return is_element(el) and el.name == localname and (el.nsURI == DC_NS or el.nsPrefix == "dc")
end

local function is_meta(el)
    return is_element(el) and el.name == "meta"
end

local function attr_get(el, name)
    return el.attr and el.attr[name]
end

local function attr_set(el, name, value)
    el.attr = el.attr or {}
    el.attr[name] = value
    for _, a in ipairs(el.attr) do
        if a.name == name and not a.nsPrefix then
            a.value = value
            return
        end
    end
    table.insert(el.attr, { type = "attribute", name = name, value = value })
end

local function get_text(el)
    local parts = {}
    for _, kid in ipairs(el.kids) do
        if kid.type == "text" then
            parts[#parts + 1] = kid.value
        end
    end
    return table.concat(parts)
end

local function set_text(el, value)
    el.kids = { { type = "text", name = "#text", value = value } }
end

local function new_element(name, nsPrefix, attrs, text)
    local el = { type = "element", name = name, nsPrefix = nsPrefix, kids = {}, attr = {} }
    for _, a in ipairs(attrs or {}) do
        el.attr[a[1]] = a[2]
        table.insert(el.attr, { type = "attribute", name = a[1], value = a[2] })
    end
    if text ~= nil then
        el.kids = { { type = "text", name = "#text", value = text } }
    end
    return el
end

local function append_child(metadata, el)
    table.insert(metadata.kids, { type = "text", name = "#text", value = "\n    " })
    table.insert(metadata.kids, el)
end

local function find_metadata(pkg)
    for _, el in ipairs(child_elements(pkg)) do
        if el.name == "metadata" then
            return el
        end
    end
    return nil
end

local function detect_dc_prefix(metadata)
    for _, el in ipairs(child_elements(metadata)) do
        if el.nsURI == DC_NS and el.nsPrefix then
            return el.nsPrefix
        end
    end
    return "dc"
end

local function fmt_index(v)
    if v == nil then
        return nil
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

local function find_meta(metadata, predicate)
    for _, el in ipairs(child_elements(metadata)) do
        if is_meta(el) and predicate(el) then
            return el
        end
    end
    return nil
end

local function set_dc_text(metadata, localname, prefix, value)
    for _, el in ipairs(child_elements(metadata)) do
        if is_dc(el, localname) then
            set_text(el, value)
            return
        end
    end
    append_child(metadata, new_element(localname, prefix, nil, value))
end

local function remove_dc(metadata, localname)
    local kept = {}
    for _, kid in ipairs(metadata.kids) do
        if not is_dc(kid, localname) then
            kept[#kept + 1] = kid
        end
    end
    metadata.kids = kept
end

local function is_publication_date(el)
    return attr_get(el, "event") == "publication" or attr_get(el, "opf:event") == "publication"
end

local function publication_date_element(metadata)
    local first
    for _, el in ipairs(child_elements(metadata)) do
        if is_dc(el, "date") then
            if is_publication_date(el) then
                return el
            end
            first = first or el
        end
    end
    return first
end

local function remove_element(metadata, target)
    local kept = {}
    for _, kid in ipairs(metadata.kids) do
        if kid ~= target then
            kept[#kept + 1] = kid
        end
    end
    metadata.kids = kept
end

local function set_first_published(metadata, prefix, year)
    local el = publication_date_element(metadata)
    if year == "" then
        if el then
            remove_element(metadata, el)
        end
    elseif el then
        set_text(el, year)
    else
        append_child(metadata, new_element("date", prefix, nil, year))
    end
end

local function set_creators(metadata, prefix, authors)
    remove_dc(metadata, "creator")
    for _, author in ipairs(authors) do
        append_child(metadata, new_element("creator", prefix, nil, author))
    end
end

local function set_subjects(metadata, prefix, genres)
    remove_dc(metadata, "subject")
    for _, genre in ipairs(genres) do
        append_child(metadata, new_element("subject", prefix, nil, genre))
    end
end

local function remove_meta(metadata, predicate)
    local kept = {}
    for _, kid in ipairs(metadata.kids) do
        if not (is_meta(kid) and predicate(kid)) then
            kept[#kept + 1] = kid
        end
    end
    metadata.kids = kept
end

local function set_calibre_series(metadata, series, series_index)
    remove_meta(metadata, function(el)
        local name = attr_get(el, "name")
        return name == "calibre:series" or name == "calibre:series_index"
    end)

    append_child(metadata, new_element("meta", nil, {
        { "name", "calibre:series" },
        { "content", series },
    }))

    local idx = fmt_index(series_index)
    if idx then
        append_child(metadata, new_element("meta", nil, {
            { "name", "calibre:series_index" },
            { "content", idx },
        }))
    end
end

local function set_epub3_series(metadata, series, series_index)
    local coll_el = find_meta(metadata, function(el)
        return attr_get(el, "property") == "belongs-to-collection"
    end)
    local coll_id
    if coll_el then
        coll_id = attr_get(coll_el, "id")
        if not coll_id or coll_id == "" then
            coll_id = "rebind-series"
            attr_set(coll_el, "id", coll_id)
        end
        set_text(coll_el, series)
    else
        coll_id = "rebind-series"
        append_child(metadata, new_element("meta", nil, {
            { "property", "belongs-to-collection" },
            { "id", coll_id },
        }, series))
    end

    local refines = "#" .. coll_id
    local type_el = find_meta(metadata, function(el)
        return attr_get(el, "refines") == refines and attr_get(el, "property") == "collection-type"
    end)
    if type_el then
        set_text(type_el, "series")
    else
        append_child(metadata, new_element("meta", nil, {
            { "refines", refines },
            { "property", "collection-type" },
        }, "series"))
    end

    local idx = fmt_index(series_index)
    if idx then
        local pos_el = find_meta(metadata, function(el)
            return attr_get(el, "refines") == refines and attr_get(el, "property") == "group-position"
        end)
        if pos_el then
            set_text(pos_el, idx)
        else
            append_child(metadata, new_element("meta", nil, {
                { "refines", refines },
                { "property", "group-position" },
            }, idx))
        end
    end
end

local function clear_series(metadata)
    remove_meta(metadata, function(el)
        local name = attr_get(el, "name")
        return name == "calibre:series" or name == "calibre:series_index"
    end)

    local refines = {}
    for _, el in ipairs(child_elements(metadata)) do
        if is_meta(el) and attr_get(el, "property") == "belongs-to-collection" then
            local id = attr_get(el, "id")
            if id and id ~= "" then
                refines["#" .. id] = true
            end
        end
    end

    remove_meta(metadata, function(el)
        if attr_get(el, "property") == "belongs-to-collection" then
            return true
        end
        local r = attr_get(el, "refines")
        return r ~= nil and refines[r] == true
    end)
end

local function isbn13_valid(digits)
    local sum = 0
    for i = 1, 12 do
        sum = sum + tonumber(digits:sub(i, i)) * (i % 2 == 1 and 1 or 3)
    end
    return (10 - sum % 10) % 10 == tonumber(digits:sub(13, 13))
end

local function isbn10_valid(chars)
    local sum = 0
    for i = 1, 10 do
        local c = chars:sub(i, i)
        sum = sum + (c == "X" and 10 or tonumber(c)) * (11 - i)
    end
    return sum % 11 == 0
end

local function detect_isbn(txt)
    local s = txt:upper():gsub("[^0-9X]", "")
    if #s == 13 and s:match("^%d+$") and isbn13_valid(s) then
        return "isbn_13", s
    end
    if #s == 10 and s:match("^%d%d%d%d%d%d%d%d%d[%dX]$") and isbn10_valid(s) then
        return "isbn_10", s
    end
    return nil
end

local FRONT_DOCUMENTS, BACK_DOCUMENTS = 10, 5
local MAX_DOCUMENT_TEXT = 100000
local MAX_DOCUMENT_BYTES = 2 * 1024 * 1024
local MAX_TOTAL_TEXT = 300000
local LABEL_REACH = 30
local EBOOK_REACH = 25

local BREAKING_TAGS = { br = true, p = true, div = true, li = true, h1 = true, h2 = true, h3 = true, h4 = true, h5 = true, h6 = true }

local function strip_tags(markup)
    local pieces, pos = {}, 1
    while true do
        local open = markup:find("<", pos, true)
        local close = open and markup:find(">", open, true)
        if not close then
            pieces[#pieces + 1] = markup:sub(pos)
            break
        end
        pieces[#pieces + 1] = markup:sub(pos, open - 1)
        local name = markup:match("^/?%s*(%w+)", open + 1)
        if name and BREAKING_TAGS[name:lower()] then
            pieces[#pieces + 1] = "\n"
        end
        pos = close + 1
    end
    return table.concat(pieces)
end

local function visible_text(markup)
    local text = strip_tags(markup:sub(1, MAX_DOCUMENT_TEXT * 2))
    local named = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " " }
    text = text:gsub("&#[xX](%x+);", function(hex)
        local code = tonumber(hex, 16)
        return code < 128 and string.char(code) or " "
    end)
    text = text:gsub("&#(%d+);", function(dec)
        local code = tonumber(dec)
        return code < 128 and string.char(code) or " "
    end)
    text = text:gsub("&(%a+);", function(name)
        return named[name] or " "
    end)
    text = text:gsub("\194\160", " "):gsub("\226\128[\144-\149]", "-")
    return (text:sub(1, MAX_DOCUMENT_TEXT))
end

local function number_after_label(rest)
    rest = rest:gsub("^%-%s?1[03]%f[%D]", ""):gsub("^%s1[03]%s*:", ":")
    local gap, tail = rest:match("^([^%d\n]*)(.*)$")
    if #gap > LABEL_REACH or tail == "" then
        return nil
    end
    local digits, used = "", 0
    local pos = 1
    local ten, ten_used, ten_pos
    while true do
        local token = tail:match("^[%dXx]+", pos)
        if not token then
            break
        end
        digits = digits .. token:upper()
        pos = pos + #token
        used = pos - 1
        if #digits == 13 and digits:match("^%d+$") and isbn13_valid(digits) then
            return digits, #gap + used
        end
        if #digits == 10 and digits:match("^%d%d%d%d%d%d%d%d%d[%dX]$") and isbn10_valid(digits) then
            ten, ten_used, ten_pos = digits, used, pos
        end
        if #digits >= 13 then
            break
        end
        local sep = tail:match("^[%- ]", pos)
        if not sep then
            break
        end
        pos = pos + 1
    end
    if ten and not tail:find("^%-%d", ten_pos) then
        return ten, #gap + ten_used
    end
    return nil
end

local function ebook_labelled(text, label_start, number_end)
    local window_start = math.max(1, label_start - EBOOK_REACH)
    local before = text:sub(window_start, label_start - 1)
    local newline = before:reverse():find("\n", 1, true)
    if newline then
        before = before:sub(#before - newline + 2)
    end
    local after = text:sub(number_end + 1, number_end + EBOOK_REACH)
    after = after:match("^[^\n]*") or after
    local next_label = after:lower():find("isbn", 1, true)
    if next_label then
        after = after:sub(1, next_label - 1)
        if not after:find("[%)%]]%s*$") then
            after = after:gsub("[%a%-]+%s*$", "")
        end
    end
    before = before:match(".*%)%s*(.*)$") or before
    before, after = before:lower(), after:lower()
    for _, word in ipairs({ "ebook", "e%-book", "epub", "electronic" }) do
        if before:find(word) or after:find(word) then
            return true
        end
    end
    return false
end

local function found_in_text(text, ebook, other, seen)
    local lowered = text:lower()
    local from = 1
    while true do
        local label_start, label_end = lowered:find("isbn", from, true)
        if not label_start then
            break
        end
        from = label_end + 1
        local isbn, consumed = number_after_label(text:sub(label_end + 1, label_end + 1 + 80))
        if isbn then
            local number_end = label_end + consumed
            from = number_end + 1
            if not seen[isbn] then
                seen[isbn] = true
                local list = ebook_labelled(text, label_start, number_end) and ebook or other
                list[#list + 1] = isbn
            end
        end
    end
end

local function extract_isbns(metadata)
    local isbn_13, isbn_10
    for _, el in ipairs(child_elements(metadata)) do
        if is_dc(el, "identifier") then
            local kind, value = detect_isbn(get_text(el))
            if kind == "isbn_13" and not isbn_13 then
                isbn_13 = value
            elseif kind == "isbn_10" and not isbn_10 then
                isbn_10 = value
            end
        end
    end
    return isbn_13, isbn_10
end

local OPF_NS = "http://www.idpf.org/2007/opf"

local function attr_remove(el, name)
    if el.attr then
        el.attr[name] = nil
        for i = #el.attr, 1, -1 do
            if el.attr[i].name == name then
                table.remove(el.attr, i)
            end
        end
    end
end

local function is_isbn_identifier(el)
    local text = get_text(el)
    if text:lower():match("^%s*urn:isbn:") then
        return true
    end
    local scheme = attr_get(el, "scheme")
    if scheme and scheme:upper() == "ISBN" then
        return true
    end
    return Isbn.to_13(text) ~= nil
end

local function declares_opf_prefix(el)
    for _, a in ipairs(el.attr or {}) do
        if a.nsPrefix == "xmlns" and a.name == "opf" then
            return true
        end
    end
    return false
end

local function opf_prefix_declared(pkg, metadata)
    return declares_opf_prefix(pkg) or declares_opf_prefix(metadata)
end

local function set_isbn(pkg, metadata, prefix, isbn)
    local unique = attr_get(pkg, "unique-identifier")
    local ours = {}
    for _, el in ipairs(child_elements(metadata)) do
        local is_unique = unique ~= nil and attr_get(el, "id") == unique
        if is_dc(el, "identifier") and not is_unique and is_isbn_identifier(el) then
            ours[#ours + 1] = el
        end
    end
    local keep = ours[1]
    local function drop(el)
        local id = attr_get(el, "id")
        remove_element(metadata, el)
        if id and id ~= "" then
            remove_meta(metadata, function(meta)
                return attr_get(meta, "refines") == "#" .. id
            end)
        end
    end
    for i = 2, #ours do
        drop(ours[i])
    end
    if isbn == "" then
        if keep then
            drop(keep)
        end
        return
    end
    local epub2 = (attr_get(pkg, "version") or ""):match("^2") ~= nil
    local value = "urn:isbn:" .. isbn
    if keep then
        set_text(keep, value)
        if not epub2 then
            attr_remove(keep, "scheme")
        end
    else
        keep = new_element("identifier", prefix, nil, value)
        append_child(metadata, keep)
    end
    if epub2 and attr_get(keep, "scheme") == nil then
        keep.attr.scheme = "ISBN"
        table.insert(keep.attr, { type = "attribute", name = "scheme", nsPrefix = "opf", value = "ISBN" })
        if not opf_prefix_declared(pkg, metadata) then
            table.insert(keep.attr, 1, { type = "attribute", name = "opf", nsPrefix = "xmlns", value = OPF_NS })
        end
    end
end

local function read_series(metadata)
    local series_el = find_meta(metadata, function(el)
        return attr_get(el, "name") == "calibre:series"
    end)
    if series_el then
        local idx_el = find_meta(metadata, function(el)
            return attr_get(el, "name") == "calibre:series_index"
        end)
        return attr_get(series_el, "content"), idx_el and attr_get(idx_el, "content")
    end

    local coll_el = find_meta(metadata, function(el)
        return attr_get(el, "property") == "belongs-to-collection"
    end)
    if coll_el then
        local coll_id = attr_get(coll_el, "id")
        local pos
        if coll_id then
            local refines = "#" .. coll_id
            local pos_el = find_meta(metadata, function(el)
                return attr_get(el, "refines") == refines and attr_get(el, "property") == "group-position"
            end)
            pos = pos_el and get_text(pos_el)
        end
        return get_text(coll_el), pos
    end

    return nil, nil
end

local function first_dc_text(metadata, localname)
    for _, el in ipairs(child_elements(metadata)) do
        if is_dc(el, localname) then
            return get_text(el)
        end
    end
    return nil
end

local function read_first_published(metadata)
    local el = publication_date_element(metadata)
    return el and get_text(el):match("^%s*(%d%d%d%d)") or nil
end

local function find_child(pkg, name)
    for _, el in ipairs(child_elements(pkg)) do
        if el.name == name then
            return el
        end
    end
    return nil
end

local function has_token(value, token)
    for word in tostring(value or ""):gmatch("%S+") do
        if word == token then
            return true
        end
    end
    return false
end

local function manifest_item_by_id(manifest, id)
    for _, el in ipairs(child_elements(manifest)) do
        if el.name == "item" and attr_get(el, "id") == id then
            return el
        end
    end
    return nil
end

local function current_cover_item(pkg, metadata)
    local manifest = find_child(pkg, "manifest")
    if not manifest then
        return nil
    end
    for _, el in ipairs(child_elements(manifest)) do
        if el.name == "item" and has_token(attr_get(el, "properties"), "cover-image") then
            return el
        end
    end
    local marker = find_meta(metadata, function(el)
        return attr_get(el, "name") == "cover"
    end)
    local id = marker and attr_get(marker, "content")
    return id and manifest_item_by_id(manifest, id) or nil
end

local COVER_ID = "rebind-cover"
local SOURCE_META = "rebind:cover-source"
local ORIGINAL_META = "rebind:original-cover"

local function meta_content(metadata, name)
    local el = find_meta(metadata, function(e)
        return attr_get(e, "name") == name
    end)
    return el and attr_get(el, "content") or nil
end

local function dirname_of(path)
    return path:match("^(.*)/[^/]*$")
end

local function unescape(href)
    return (href:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

local function segments(path)
    local out = {}
    for part in path:gmatch("[^/]+") do
        if part == ".." then
            if #out == 0 then
                return out, true
            end
            out[#out] = nil
        elseif part ~= "." then
            out[#out + 1] = part
        end
    end
    return out, false
end

local function resolve(dir, href)
    local target = unescape((href:gsub("#.*$", "")))
    if target:find("%z") then
        return nil
    end
    if dir and dir ~= "" then
        target = dir .. "/" .. target
    end
    local parts, escaped = segments(target)
    if escaped then
        return nil
    end
    return table.concat(parts, "/")
end

local function relative(from_dir, to)
    local from, dest = segments(from_dir or ""), segments(to)
    local shared = 0
    while shared < #from and shared < #dest - 1 and from[shared + 1] == dest[shared + 1] do
        shared = shared + 1
    end
    local out = {}
    for _ = shared + 1, #from do
        out[#out + 1] = ".."
    end
    for i = shared + 1, #dest do
        out[#out + 1] = dest[i]
    end
    return table.concat(out, "/")
end

local function remove_attr(el, name)
    el.attr[name] = nil
    for i = #el.attr, 1, -1 do
        if el.attr[i].name == name and not el.attr[i].nsPrefix then
            table.remove(el.attr, i)
        end
    end
end

local function drop_property(el, property)
    local kept = {}
    for word in tostring(attr_get(el, "properties") or ""):gmatch("%S+") do
        if word ~= property then
            kept[#kept + 1] = word
        end
    end
    if #kept == 0 then
        remove_attr(el, "properties")
    else
        attr_set(el, "properties", table.concat(kept, " "))
    end
end

local function cover_page_paths(pkg, manifest, dir)
    local paths = {}
    local by_id = {}
    for _, item in ipairs(child_elements(manifest)) do
        local id = attr_get(item, "id")
        if id and not by_id[id] then
            by_id[id] = item
        end
    end
    local function add(href)
        local path = href and resolve(dir, href)
        if path then
            paths[#paths + 1] = path
        end
    end
    local guide = find_child(pkg, "guide")
    if guide then
        for _, ref in ipairs(child_elements(guide)) do
            if attr_get(ref, "type") == "cover" then
                add(attr_get(ref, "href"))
            end
        end
    end
    local spine = find_child(pkg, "spine")
    for index, itemref in ipairs(spine and child_elements(spine) or {}) do
        local idref = attr_get(itemref, "idref")
        local item = idref and by_id[idref]
        local href = item and attr_get(item, "href")
        if href and (index == 1 or idref:lower():find("cover", 1, true) or href:lower():find("cover", 1, true)) then
            add(href)
        end
    end
    return paths
end

local function own_cover_href(href)
    return href == "rebind-cover.jpg" or href == "rebind-cover.png"
end

local function package_dir(opf_path)
    local opf_dir, escaped = segments(dirname_of(opf_path or "") or "")
    if escaped or (opf_path or ""):sub(1, 1) == "/" then
        return nil, "The OPF file is not stored inside the EPUB."
    end
    return #opf_dir > 0 and table.concat(opf_dir, "/") or "", nil
end

local function own_cover_items(manifest)
    local own = {}
    for _, item in ipairs(child_elements(manifest)) do
        if attr_get(item, "id") == COVER_ID then
            if not own_cover_href(attr_get(item, "href") or "") then
                return nil, "The book's manifest already uses the id Rebind gives its cover."
            end
            own[#own + 1] = item
        end
    end
    return own
end

local function added_cover(pkg, metadata, opf_path)
    local item = current_cover_item(pkg, metadata)
    if not item or attr_get(item, "id") ~= COVER_ID or not own_cover_href(attr_get(item, "href") or "") then
        return nil
    end
    local dir = package_dir(opf_path)
    local path = dir and resolve(dir, attr_get(item, "href"))
    return path and { path = path, url = meta_content(metadata, SOURCE_META) }
end

local function set_cover(pkg, metadata, cover, opf_path)
    local manifest = find_child(pkg, "manifest")
    if not manifest then
        return nil, "No <manifest> element in OPF."
    end
    local dir, dir_err = package_dir(opf_path)
    if not dir then
        return nil, dir_err
    end
    dir = dir ~= "" and dir or nil
    local plan = { drop = {}, pages = {} }
    local recorded = meta_content(metadata, ORIGINAL_META)
    local previous = current_cover_item(pkg, metadata)

    local href = COVER_ID .. "." .. cover.extension
    plan.to = dir and (dir .. "/" .. href) or href

    local own, own_err = own_cover_items(manifest)
    if not own then
        return nil, own_err
    end
    for _, item in ipairs(child_elements(manifest)) do
        if attr_get(item, "id") ~= COVER_ID and resolve(dir, attr_get(item, "href") or "") == plan.to then
            return nil, "The book already has a file named " .. plan.to .. "."
        end
    end
    for _, item in ipairs(own) do
        remove_element(manifest, item)
        plan.drop[resolve(dir, attr_get(item, "href"))] = true
    end
    plan.drop[plan.to] = true

    local original = recorded or "none"
    if previous then
        plan.from = resolve(dir, attr_get(previous, "href") or "")
        if attr_get(previous, "id") ~= COVER_ID then
            drop_property(previous, "cover-image")
            if not attr_get(previous, "id") then
                attr_set(previous, "id", "rebind-original-cover")
            end
            original = recorded or attr_get(previous, "id")
        end
        if plan.from then
            for _, page in ipairs(cover_page_paths(pkg, manifest, dir)) do
                plan.pages[page] = true
            end
        end
    end

    local attrs = {
        { "id", COVER_ID },
        { "href", href },
        { "media-type", cover.media_type },
    }
    if tostring(attr_get(pkg, "version") or ""):sub(1, 1) == "3" then
        attrs[#attrs + 1] = { "properties", "cover-image" }
    end
    append_child(manifest, new_element("item", nil, attrs))

    remove_meta(metadata, function(el)
        local name = attr_get(el, "name")
        return name == "cover" or name == SOURCE_META or name == ORIGINAL_META
    end)
    append_child(metadata, new_element("meta", nil, { { "name", "cover" }, { "content", COVER_ID } }))
    append_child(metadata, new_element("meta", nil, { { "name", SOURCE_META }, { "content", cover.url or "" } }))
    append_child(metadata, new_element("meta", nil, { { "name", ORIGINAL_META }, { "content", original } }))

    return plan.to, plan
end

local function add_property(el, property)
    local existing = attr_get(el, "properties")
    if has_token(existing, property) then
        return
    end
    attr_set(el, "properties", existing and existing ~= "" and (existing .. " " .. property) or property)
end

local function restore_cover(pkg, metadata, opf_path)
    local manifest = find_child(pkg, "manifest")
    if not manifest then
        return nil, "No <manifest> element in OPF."
    end
    local dir, dir_err = package_dir(opf_path)
    if not dir then
        return nil, dir_err
    end
    dir = dir ~= "" and dir or nil
    local recorded = meta_content(metadata, ORIGINAL_META)
    if not recorded then
        return nil, "The book has no original cover to restore."
    end
    local original
    if recorded ~= "none" then
        original = manifest_item_by_id(manifest, recorded)
        if not original or recorded == COVER_ID or not tostring(attr_get(original, "media-type") or ""):find("^image/") then
            return nil, "The kept original cover is missing from the book."
        end
    end
    local own, own_err = own_cover_items(manifest)
    if not own then
        return nil, own_err
    end
    if original then
        local original_path = resolve(dir, attr_get(original, "href") or "")
        for _, item in ipairs(own) do
            if resolve(dir, attr_get(item, "href")) == original_path then
                return nil, "The kept original cover is missing from the book."
            end
        end
    end

    local plan = { drop = {}, pages = {} }
    for _, item in ipairs(own) do
        plan.from = plan.from or resolve(dir, attr_get(item, "href"))
        remove_element(manifest, item)
        plan.drop[resolve(dir, attr_get(item, "href"))] = true
    end
    if not original then
        plan.from = nil
    end

    remove_meta(metadata, function(el)
        local name = attr_get(el, "name")
        return name == "cover" or name == SOURCE_META or name == ORIGINAL_META
    end)
    if original then
        plan.to = resolve(dir, attr_get(original, "href") or "")
        if tostring(attr_get(pkg, "version") or ""):sub(1, 1) == "3" then
            add_property(original, "cover-image")
        end
        append_child(metadata, new_element("meta", nil, { { "name", "cover" }, { "content", recorded } }))
        if plan.from and plan.to then
            for _, page in ipairs(cover_page_paths(pkg, manifest, dir)) do
                plan.pages[page] = true
            end
        end
    end
    return true, plan
end

local MAX_PAGE_BYTES = 1048576
local MAX_TAG_BYTES = 4096

local function repoint_tag(tag, page_dir, from, new_ref)
    local name = tag:match("^<(%a+)")
    name = name and name:lower()
    if name ~= "img" and name ~= "image" then
        return tag
    end
    for _, quote in ipairs({ '"', "'" }) do
        local pattern = "(%s)([%w:]+)(%s*=%s*)(" .. quote .. ")([^" .. quote .. "]*)" .. quote
        tag = tag:gsub(pattern, function(space, attr, eq, open, value)
            local lower = attr:lower()
            if lower == "src" or lower == "href" or lower == "xlink:href" then
                local target = resolve(page_dir, value)
                if target and target == from then
                    return space .. attr .. eq .. open .. new_ref .. open
                end
            end
            return nil
        end)
    end
    return tag
end

local function escape_href(path)
    return (path:gsub("[^%w%-%._~/]", function(char)
        return string.format("%%%02X", char:byte())
    end))
end

local function repoint_page(content, page_path, from, to)
    if not from or #content > MAX_PAGE_BYTES then
        return content
    end
    local page_dir = dirname_of(page_path)
    local new_ref = escape_href(relative(page_dir, to))
    local out, pos, close = {}, 1, nil
    while true do
        local open = content:find("<", pos, true)
        if not open then
            break
        end
        if not close or close < open then
            close = content:find(">", open, true)
        end
        if not close then
            break
        end
        out[#out + 1] = content:sub(pos, open - 1)
        if close - open > MAX_TAG_BYTES then
            out[#out + 1] = "<"
            pos = open + 1
        else
            out[#out + 1] = repoint_tag(content:sub(open, close), page_dir, from, new_ref)
            pos = close + 1
        end
    end
    out[#out + 1] = content:sub(pos)
    return table.concat(out)
end

local function opf_path_from_container(container)
    return container:match('full%-path%s*=%s*"([^"]+)"')
        or container:match("full%-path%s*=%s*'([^']+)'")
end

local function parse_metadata(opf_xml)
    local ok, doc = pcall(function()
        return SLAXML:dom(opf_xml)
    end)
    if not ok or not doc or not doc.root then
        return nil, nil, "Could not parse OPF."
    end
    local metadata = find_metadata(doc.root)
    if not metadata then
        return nil, nil, "No <metadata> element in OPF."
    end
    return doc, metadata
end

local function open_reader(path)
    local reader = Archiver.Reader:new()
    if not reader:open(path) then
        return nil
    end
    return reader
end

local function extract_named(path, names, max_size)
    local reader = open_reader(path)
    if not reader then
        return nil, "Could not open EPUB."
    end
    local out = {}
    for entry in reader:iterate() do
        local too_big = max_size and entry.size and entry.size > max_size
        if names[entry.path] and out[entry.path] == nil and not too_big then
            local content = reader:extractToMemory(entry.path)
            if not (max_size and content and #content > max_size) then
                out[entry.path] = content
            end
        end
    end
    reader:close()
    return out
end

local function spine_documents(root, opf_path)
    local manifest, spine = find_child(root, "manifest"), find_child(root, "spine")
    local paths = {}
    if not (manifest and spine) then
        return paths
    end
    local hrefs = {}
    for _, item in ipairs(child_elements(manifest)) do
        if item.name == "item" then
            hrefs[attr_get(item, "id") or ""] = attr_get(item, "href")
        end
    end
    local dir = dirname_of(opf_path)
    for _, itemref in ipairs(child_elements(spine)) do
        local href = hrefs[attr_get(itemref, "idref") or ""]
        local resolved = href and resolve(dir, href)
        if resolved then
            paths[#paths + 1] = resolved
        end
    end
    return paths
end

local function found_isbns(path, root, opf_path)
    local spine = spine_documents(root, opf_path)
    local wanted, chosen = {}, {}
    for index, doc_path in ipairs(spine) do
        if index <= FRONT_DOCUMENTS or index > #spine - BACK_DOCUMENTS then
            chosen[#chosen + 1] = doc_path
            wanted[doc_path] = true
        end
    end
    local texts = next(wanted) and extract_named(path, wanted, MAX_DOCUMENT_BYTES) or {}
    local ebook, other, seen = {}, {}, {}
    local budget = MAX_TOTAL_TEXT
    for _, doc_path in ipairs(chosen) do
        local markup = texts[doc_path]
        if markup and budget > 0 then
            local text = visible_text(markup):sub(1, budget)
            budget = budget - #text
            found_in_text(text, ebook, other, seen)
        end
    end
    for _, isbn in ipairs(other) do
        ebook[#ebook + 1] = isbn
    end
    return ebook
end

function Epub.read_metadata(path, opts)
    local got, err = extract_named(path, { ["META-INF/container.xml"] = true })
    if not got then
        return nil, err
    end
    local container = got["META-INF/container.xml"]
    if not container then
        return nil, "Missing META-INF/container.xml."
    end
    local opf_path = opf_path_from_container(container)
    if not opf_path then
        return nil, "Could not locate the OPF file."
    end
    local got_opf = extract_named(path, { [opf_path] = true })
    local opf_xml = got_opf and got_opf[opf_path]
    if not opf_xml then
        return nil, "Could not read the OPF file."
    end

    local doc, metadata, err = parse_metadata(opf_xml)
    if not metadata then
        return nil, err
    end

    local series, series_index = read_series(metadata)
    local title = first_dc_text(metadata, "title")
    local description = first_dc_text(metadata, "description")
    local language = first_dc_text(metadata, "language")
    local publisher = first_dc_text(metadata, "publisher")
    local authors = {}
    for _, el in ipairs(child_elements(metadata)) do
        if is_dc(el, "creator") then
            authors[#authors + 1] = get_text(el)
        end
    end
    local genres = {}
    for _, el in ipairs(child_elements(metadata)) do
        if is_dc(el, "subject") then
            genres[#genres + 1] = get_text(el)
        end
    end
    local isbn_13, isbn_10 = extract_isbns(metadata)
    local found
    if not (isbn_13 or isbn_10) then
        found = found_isbns(path, doc.root, opf_path)
    end

    local cover_item = current_cover_item(doc.root, metadata)
    local original_cover = meta_content(metadata, ORIGINAL_META)
    local cover_image, original_cover_image
    if opts and opts.cover_image then
        local function path_of(item)
            return item and resolve(dirname_of(opf_path), attr_get(item, "href") or "")
        end
        local manifest = find_child(doc.root, "manifest")
        local original_item = original_cover and original_cover ~= "none" and manifest
            and manifest_item_by_id(manifest, original_cover) or nil
        local cover_path, original_path = path_of(cover_item), path_of(original_item)
        if cover_path or original_path then
            local wanted = {}
            if cover_path then
                wanted[cover_path] = true
            end
            if original_path then
                wanted[original_path] = true
            end
            local images = extract_named(path, wanted) or {}
            cover_image = cover_path and Cover.describe(images[cover_path]) or nil
            original_cover_image = original_path and Cover.describe(images[original_path]) or nil
        end
    end

    return {
        first_published = read_first_published(metadata),
        title = title,
        authors = authors,
        description = description,
        genres = genres,
        series = series,
        series_index = series_index,
        language = language,
        publisher = publisher,
        isbn_13 = isbn_13,
        isbn_10 = isbn_10,
        found_isbns = found,
        has_cover = cover_item ~= nil,
        cover_image = cover_image,
        original_cover_image = original_cover_image,
        cover_source = meta_content(metadata, SOURCE_META),
        original_cover = original_cover,
    }
end

local function edit_opf(opf_xml, changes, opf_path)
    local doc, metadata, err = parse_metadata(opf_xml)
    if not metadata then
        return nil, err
    end
    local prefix = detect_dc_prefix(metadata)

    local function apply_dc_text(localname, value)
        if value == nil then
            return
        end
        if value == "" then
            remove_dc(metadata, localname)
        else
            set_dc_text(metadata, localname, prefix, value)
        end
    end

    apply_dc_text("title", changes.title)
    if changes.authors ~= nil then
        set_creators(metadata, prefix, changes.authors)
    end
    if changes.genres ~= nil then
        set_subjects(metadata, prefix, changes.genres)
    end
    apply_dc_text("description", changes.description)
    apply_dc_text("language", changes.language)
    apply_dc_text("publisher", changes.publisher)
    if changes.isbn ~= nil then
        set_isbn(doc.root, metadata, prefix, changes.isbn)
    end
    if changes.first_published ~= nil then
        set_first_published(metadata, prefix, changes.first_published)
    end
    if changes.series ~= nil then
        if changes.series == "" then
            clear_series(metadata)
        else
            set_calibre_series(metadata, changes.series, changes.series_index)
            set_epub3_series(metadata, changes.series, changes.series_index)
        end
    end

    local cover_entry, plan
    if changes.cover then
        cover_entry, plan = set_cover(doc.root, metadata, changes.cover, opf_path)
        if not cover_entry then
            return nil, plan
        end
    elseif changes.restore_cover then
        local restored
        restored, plan = restore_cover(doc.root, metadata, opf_path)
        if not restored then
            return nil, plan
        end
    else
        plan = { drop = {}, pages = {}, earlier_cover = added_cover(doc.root, metadata, opf_path) }
    end

    local ok, out = pcall(function()
        return SLAXML:xml(doc)
    end)
    if not ok or not out then
        return nil, "Could not serialize the edited OPF."
    end
    return out, cover_entry, plan
end

local function as_baseline(bytes, url, codec)
    local image = Cover.describe(bytes)
    if not image then
        return bytes
    end
    image.url = url
    return Baseline.convert(image, codec) or bytes
end

local function copy_file(src, dst)
    local fi = io.open(src, "rb")
    if not fi then
        return false
    end
    local data = fi:read("*a")
    fi:close()
    local fo = io.open(dst, "wb")
    if not fo then
        return false
    end
    fo:write(data)
    fo:close()
    return true
end

local function validate_epub(path, opf_path)
    local reader = open_reader(path)
    if not reader then
        return false
    end
    local first_path, mimetype, opf_xml
    for entry in reader:iterate() do
        if not first_path then
            first_path = entry.path
        end
        if entry.path == "mimetype" then
            mimetype = reader:extractToMemory(entry.path)
        elseif entry.path == opf_path then
            opf_xml = reader:extractToMemory(entry.path)
        end
    end
    reader:close()
    if first_path ~= "mimetype" then
        return false
    end
    if not mimetype or not mimetype:find("application/epub%+zip") then
        return false
    end
    if not opf_xml then
        return false
    end
    return (pcall(function()
        return SLAXML:dom(opf_xml)
    end))
end

function Epub.rewrite(path, changes, keep_backup, codec)
    local got, err = extract_named(path, { ["META-INF/container.xml"] = true })
    if not got then
        return false, err
    end
    local container = got["META-INF/container.xml"]
    if not container then
        return false, "Missing META-INF/container.xml."
    end
    local opf_path = opf_path_from_container(container)
    if not opf_path then
        return false, "Could not locate the OPF file."
    end

    local got_opf = extract_named(path, { [opf_path] = true })
    local opf_xml = got_opf and got_opf[opf_path]
    if not opf_xml then
        return false, "OPF entry was not found while repacking."
    end
    local edited, cover_entry, plan = edit_opf(opf_xml, changes, opf_path)
    if not edited then
        return false, cover_entry
    end
    local earlier_cover = plan.earlier_cover

    local reader = open_reader(path)
    if not reader then
        return false, "Could not open EPUB."
    end

    local tmp = path .. ".rebind.tmp"
    os.remove(tmp)
    local writer = Archiver.Writer:new{}
    if not writer:open(tmp, "epub") then
        reader:close()
        return false, "Could not create temporary EPUB."
    end

    writer:setZipCompression("store")
    writer:addFileFromMemory("mimetype", "application/epub+zip")
    writer:setZipCompression("deflate")

    local wrote_opf = false
    for entry in reader:iterate() do
        if entry.path ~= "mimetype" and not plan.drop[entry.path] then
            local content = reader:extractToMemory(entry.path)
            if content then
                if entry.path == opf_path then
                    content = edited
                    wrote_opf = true
                elseif plan.pages[entry.path] then
                    content = repoint_page(content, entry.path, plan.from, plan.to)
                elseif earlier_cover and entry.path == earlier_cover.path then
                    content = as_baseline(content, earlier_cover.url, codec)
                    plan.drop[entry.path] = true
                end
                writer:addFileFromMemory(entry.path, content)
            end
        end
    end
    if cover_entry then
        writer:addFileFromMemory(cover_entry, changes.cover.bytes)
    end
    writer:close()
    reader:close()

    if not wrote_opf then
        os.remove(tmp)
        return false, "OPF entry was not found while repacking."
    end

    if not validate_epub(tmp, opf_path) then
        os.remove(tmp)
        return false, "The rewritten EPUB failed validation; the original was left untouched."
    end

    local backup = path .. ".rebind.bak"
    os.remove(backup)
    if not copy_file(path, backup) then
        os.remove(tmp)
        return false, "Could not create a backup; aborting to protect the original."
    end

    local ok_rename, rename_err = os.rename(tmp, path)
    if not ok_rename then
        os.remove(tmp)
        return false, "Could not replace the original: " .. tostring(rename_err)
    end

    if keep_backup == false then
        os.remove(backup)
        return true, nil
    end
    return true, backup
end

Epub._edit_opf = edit_opf

return Epub
