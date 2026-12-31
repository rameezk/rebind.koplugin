local _ = require("gettext")

local Organize = require("rebind/organize")

local PickerState = {}
PickerState.__index = PickerState

function PickerState.new(fields, provider_name)
    local self = setmetatable({
        fields = fields,
        provider_name = provider_name or _("Provider"),
        chosen = {},
        extra = {},
    }, PickerState)
    self:_open_selection()
    self.opened = { chosen = {} }
    for key, choice in pairs(self.chosen) do
        self.opened.chosen[key] = choice
    end
    return self
end

function PickerState:_open_selection()
    for _, f in ipairs(self.fields) do
        if self.extra[f.key] == nil then
            if f.default_choice and self:_differs(f) then
                self.chosen[f.key] = f.default_choice(f)
            elseif self:_differs(f) then
                self.chosen[f.key] = "new"
            else
                self.chosen[f.key] = "current"
            end
        end
    end
end

function PickerState:_differs(field)
    if field.is_empty(field.new_value) then
        return false
    end
    if field.same then
        return not field.same(field.new_value, field.current_value)
    end
    return field.display(field.new_value) ~= field.display(field.current_value)
end

function PickerState:manual()
    for _i, f in ipairs(self.fields) do
        if not f.is_empty(f.new_value) then
            return false
        end
    end
    return true
end

function PickerState:has_bulk()
    return not self:manual() and #self:_counted_fields() > 0
end

function PickerState:_listed(field)
    return self:manual() or self:_differs(field) or self.extra[field.key] ~= nil or field.original_value ~= nil
end

function PickerState:differing_fields()
    local out = {}
    for _i, f in ipairs(self.fields) do
        if self:_listed(f) then
            out[#out + 1] = f
        end
    end
    return out
end

function PickerState:_counted_fields()
    local out = {}
    for _i, f in ipairs(self:differing_fields()) do
        if self:manual() or self:_differs(f) or self.extra[f.key] ~= nil or self.chosen[f.key] ~= "current" then
            out[#out + 1] = f
        end
    end
    return out
end

function PickerState:differing_keys()
    local keys = {}
    for _i, f in ipairs(self:differing_fields()) do
        keys[#keys + 1] = f.key
    end
    return keys
end

function PickerState:_unlisted(want_empty)
    local out = {}
    for _i, f in ipairs(self.fields) do
        if not self:_listed(f) and f.is_empty(f.new_value) == want_empty then
            out[#out + 1] = f
        end
    end
    return out
end

function PickerState:matching_fields()
    return self:_unlisted(false)
end

function PickerState:not_found_fields()
    return self:_unlisted(true)
end

function PickerState:not_found_keys()
    local keys = {}
    for _i, f in ipairs(self:not_found_fields()) do
        keys[#keys + 1] = f.key
    end
    return keys
end

function PickerState:provider_label()
    return string.format(_("%s values"), self.provider_name)
end

function PickerState:differ_heading()
    local n = #self:_counted_fields()
    if self:manual() then
        return string.format(_("%d FIELDS"), n)
    end
    if n == 0 then
        return _("NO FIELDS DIFFER")
    elseif n == 1 then
        return _("1 FIELD DIFFERS")
    end
    return string.format(_("%d FIELDS DIFFER"), n)
end

local function labels_of(fields)
    local labels = {}
    for _i, f in ipairs(fields) do
        labels[#labels + 1] = f.label
    end
    return labels
end

function PickerState:matching_summary()
    local labels = labels_of(self:matching_fields())
    local n = #labels
    local head = n == 1 and _("1 field already matches") or string.format(_("%d fields already match"), n)
    return head .. " · " .. table.concat(labels, ", ")
end

function PickerState:not_found_summary()
    local labels = labels_of(self:not_found_fields())
    local n = #labels
    local head = n == 1 and string.format(_("1 field not found on %s"), self.provider_name)
        or string.format(_("%d fields not found on %s"), n, self.provider_name)
    return head .. " · " .. table.concat(labels, ", ")
end

local SOURCE_ORDER = {
    { choice = "new", label = function(self) return self:provider_label() end },
    { choice = "current", label = function() return _("Book values") end },
    { choice = "original", label = function() return _("Original cover") end },
    { choice = "custom", label = function() return _("Custom values") end },
    { choice = "translated", label = function() return _("Translated values") end },
    { choice = "removed", label = function() return _("Removed") end },
}

function PickerState:_source(field)
    local choice = self.chosen[field.key]
    local extra = self.extra[field.key]
    if choice == "custom" and extra and field.is_empty(extra.raw) then
        return "removed"
    end
    return choice
end

function PickerState:status_line()
    local counts = {}
    for _i, f in ipairs(self:_counted_fields()) do
        local choice = self:_source(f)
        if not (self:manual() and choice == "current") then
            counts[choice] = (counts[choice] or 0) + 1
        end
    end
    local parts = {}
    for _i, source in ipairs(SOURCE_ORDER) do
        if counts[source.choice] then
            parts[#parts + 1] = source.label(self) .. ": " .. counts[source.choice]
        end
    end
    return table.concat(parts, " · ")
end

function PickerState:_any_on_book(fields)
    for _i, f in ipairs(fields) do
        if self.chosen[f.key] == "current" then
            return true
        end
    end
    return false
end

function PickerState:bulk_label()
    local fields = self:_counted_fields()
    if self:_any_on_book(fields) then
        return string.format(_("Use %s values for all %d"), self.provider_name, #fields)
    end
    return string.format(_("Use book values for all %d"), #fields)
end

function PickerState:bulk()
    local fields = self:_counted_fields()
    local to_book = not self:_any_on_book(fields)
    for _i, f in ipairs(fields) do
        if to_book or f.is_empty(f.new_value) then
            self.chosen[f.key] = "current"
        else
            self.chosen[f.key] = "new"
        end
    end
end

function PickerState:values(key)
    local field = self:_field(key)
    local out = {}
    local function add(id, tag, raw)
        if id == "custom" and field.is_empty(raw) then
            tag = "removed"
        end
        out[#out + 1] = {
            id = id,
            tag = tag,
            text = field.display(raw),
            empty = field.is_empty(raw),
            selected = self.chosen[key] == id,
            image = field.kind == "image" and raw.bytes and raw or nil,
        }
    end
    add("current", "book", field.current_value)
    if field.original_value ~= nil then
        add("original", "original", field.original_value)
    end
    if self:_differs(field) then
        add("new", self.provider_name, field.new_value)
    end
    local extra = self.extra[key]
    if extra then
        add(extra.kind, extra.kind, extra.raw)
    end
    return out
end

function PickerState:preview(key, id, edition_label)
    for _i, option in ipairs(self:values(key)) do
        if option.id == id then
            local image = option.image
            local is_provider = id == "new"
            local has_edition = is_provider and edition_label and edition_label ~= ""
            return {
                id = id,
                source = option.tag,
                edition = has_edition and edition_label or nil,
                size = option.text,
                file_size = image and string.format("%.1f KB", #image.bytes / 1024) or nil,
                image = image,
                selected = option.selected,
            }
        end
    end
end

function PickerState:_field(key)
    for _i, f in ipairs(self.fields) do
        if f.key == key then
            return f
        end
    end
end

function PickerState:selection(key)
    return self.chosen[key]
end

function PickerState:set_fields(fields, provider_name)
    self.fields = fields
    self.provider_name = provider_name or self.provider_name
    self:_open_selection()
end

function PickerState:select(key, choice)
    self.chosen[key] = choice
end

function PickerState:_save(key, kind, raw)
    self.extra[key] = { kind = kind, raw = raw }
    self.chosen[key] = kind
end

function PickerState:save_custom(key, raw)
    self:_save(key, "custom", raw)
end

function PickerState:save_translated(key, raw)
    self:_save(key, "translated", raw)
end

function PickerState:selected_value(field)
    local sel = self.chosen[field.key]
    if sel == "custom" or sel == "translated" then
        return self.extra[field.key].raw
    elseif sel == "new" then
        return field.new_value
    elseif sel == "original" then
        return field.original_value
    end
    return field.current_value
end

local function same_written(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    for k, v in pairs(a) do
        if not same_written(v, b[k]) then
            return false
        end
    end
    for k in pairs(b) do
        if a[k] == nil then
            return false
        end
    end
    return true
end

function PickerState:_changed_fields()
    local out = {}
    for _i, f in ipairs(self.fields) do
        local wanted, kept = {}, {}
        f.apply(wanted, self:selected_value(f))
        f.apply(kept, f.current_value)
        if not same_written(wanted, kept) then
            out[#out + 1] = f
        end
    end
    return out
end

function PickerState:changes()
    local changes = {}
    for _i, f in ipairs(self:_changed_fields()) do
        f.apply(changes, self:selected_value(f))
    end
    return changes
end

function PickerState:set_save_as(save_as)
    self.save_as = save_as
end

function PickerState:metadata()
    return Organize.with_changes(self.save_as.metadata, self:changes())
end

function PickerState:destination()
    local save_as = self.save_as
    return Organize.destination(save_as.source_path, self:metadata(), {
        sort = save_as.sort,
        library = save_as.library or nil,
        rename = save_as.rename,
        filename_template = save_as.filename_template,
        folder_template = save_as.folder_template,
    })
end

function PickerState:name_clash()
    local save_as = self.save_as
    if not save_as then
        return false
    end
    return Organize.clash(save_as.source_path, self:destination(), save_as.exists)
end

function PickerState:_relocation()
    if not self.save_as then
        return nil
    end
    local source = self.save_as.source_path
    local dest = self:destination()
    local renamed = Organize.basename(dest) ~= Organize.basename(source)
    local moved = Organize.dirname(dest) ~= Organize.dirname(source)
    if renamed and moved then
        return _("Rename and move")
    elseif renamed then
        return _("Rename")
    elseif moved then
        return _("Move")
    end
    return nil
end

function PickerState:change_count()
    return #self:_changed_fields()
end

function PickerState:apply_label()
    if self:name_clash() then
        return _("Change the name or folder to apply")
    end
    local n = self:change_count()
    if n == 1 then
        return _("Apply 1 change")
    elseif n > 1 then
        return string.format(_("Apply %d changes"), n)
    end
    return self:_relocation() or _("No changes")
end

function PickerState:apply_enabled()
    if self:name_clash() then
        return false
    end
    return self:change_count() > 0 or self:_relocation() ~= nil
end

function PickerState:save_as_summary()
    local top = self.save_as.keep_backup and _("Save as · backup kept") or _("Save as · no backup")
    if self:name_clash() then
        return top, _("A file with this name already exists")
    end
    return top, self:destination()
end

function PickerState:needs_discard_prompt()
    for _i, f in ipairs(self.fields) do
        if self.chosen[f.key] ~= self.opened.chosen[f.key] or self.extra[f.key] ~= nil then
            return true
        end
    end
    return false
end

return PickerState
