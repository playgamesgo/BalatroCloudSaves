-- helper to format bytes into human-readable string
local function format_bytes(n)
    if not n then return '0 B' end
    local kb = 1024
    if n < kb then return tostring(n) .. ' B' end
    local mb = kb * 1024
    if n < mb then return string.format('%.1f KB', n / kb) end
    local gb = mb * 1024
    if n < gb then return string.format('%.2f MB', n / mb) end
    return string.format('%.2f GB', n / gb)
end

G.FUNCS.perform_upload = function(url)
    if not url or url == '' then
        print("Upload failed: empty URL")
        return
    end

    print("Uploading save files to:", url)

    local profile_id = tostring(G.SETTINGS.profile or 1)
    local profile_dir = profile_id

    if not (love and love.filesystem and love.filesystem.getInfo) then
        print('Upload failed: love.filesystem not available')
        return
    end

    local info = love.filesystem.getInfo(profile_dir)
    if not info or not info.type then
        print('Upload failed: profile directory not found for', profile_dir)
        return
    end

    local items = love.filesystem.getDirectoryItems(profile_dir) or {}
    if #items == 0 then
        print('Upload failed: no files found in profile', profile_dir)
        return
    end

    -- get https
    local ok, https = pcall(require, 'SMODS.https')
    if not ok or not https then
        local ok2, https2 = pcall(require, 'https')
        if ok2 and https2 then https = https2 end
    end
    if not https or not https.asyncRequest then
        print('Upload failed: https async API not available')
        return
    end

    G.CLOUD_BUSY = G.CLOUD_BUSY or {}
    G.CLOUD_BUSY.upload = true

    -- status tracking
    G.cloud_save_status = 'Preparing upload...'
    G.cloud_save_status_expiry = nil
    G.cloud_save_upload_total_bytes = 0
    G.cloud_save_upload_done_bytes = 0
    G.cloud_save_upload_total_files = #items
    G.cloud_save_upload_done_files = 0

    -- compute total bytes
    local file_sizes = {}
    for _, filename in ipairs(items) do
        local path = profile_dir .. '/' .. filename
        local okr, data = pcall(love.filesystem.read, path)
        local sz = 0
        if okr and data then sz = #data end
        file_sizes[filename] = sz
        G.cloud_save_upload_total_bytes = G.cloud_save_upload_total_bytes + sz
    end

    local base = tostring(url or '')
    if base:sub(-1) == '/' then base = base:sub(1, -2) end
    local upload_url = base .. '/' .. profile_id

    local total = #items
    local done = 0
    local errors = {}

    for _, filename in ipairs(items) do
        local path = profile_dir .. '/' .. filename
        local okr, data = pcall(love.filesystem.read, path)
        local fsize = 0
        if okr and data then fsize = #data end

        if not okr or not data then
            table.insert(errors, filename .. ': read failed')
            done = done + 1
            G.cloud_save_upload_done_files = G.cloud_save_upload_done_files + 1
            if done >= total then
                G.CLOUD_BUSY.upload = nil
                if #errors == 0 then
                    G.cloud_save_status = 'Upload completed'
                else
                    G.cloud_save_status = 'Upload failed'
                end
                G.cloud_save_status_expiry = (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time() + 5
            else
                -- update status with file progress
                local uploaded = G.cloud_save_upload_done_bytes
                local totalb = G.cloud_save_upload_total_bytes
                if totalb > 0 then
                    local pct = math.floor((uploaded / totalb) * 100)
                    G.cloud_save_status = string.format('Uploading: %d%% (%s/%s) - %d/%d files', pct, format_bytes(uploaded), format_bytes(totalb), G.cloud_save_upload_done_files, G.cloud_save_upload_total_files)
                else
                    G.cloud_save_status = string.format('Uploading: %d/%d files', G.cloud_save_upload_done_files, G.cloud_save_upload_total_files)
                end
            end
        else
            -- send raw bytes as body, header X-Filename = filename
            https.asyncRequest(upload_url, { method = 'POST', data = data, headers = { ['Content-Type'] = 'application/octet-stream', ['X-Filename'] = filename } }, function(code)
                done = done + 1
                G.cloud_save_upload_done_files = G.cloud_save_upload_done_files + 1
                if code == 200 or code == 201 then
                    -- account for bytes uploaded
                    G.cloud_save_upload_done_bytes = G.cloud_save_upload_done_bytes + fsize
                else
                    table.insert(errors, filename .. ': ' .. tostring(code))
                end

                if done >= total then
                    G.CLOUD_BUSY.upload = nil
                    if #errors == 0 then
                        G.cloud_save_status = 'Upload completed'
                    else
                        G.cloud_save_status = 'Upload failed'
                    end
                    G.cloud_save_status_expiry = ((love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()) + 5
                else
                    -- update status with file/byte progress
                    local uploaded = G.cloud_save_upload_done_bytes
                    local totalb = G.cloud_save_upload_total_bytes
                    if totalb > 0 then
                        local pct = math.floor((uploaded / totalb) * 100)
                        G.cloud_save_status = string.format('Uploading: %d%% (%s/%s) - %d/%d files', pct, format_bytes(uploaded), format_bytes(totalb), G.cloud_save_upload_done_files, G.cloud_save_upload_total_files)
                    else
                        G.cloud_save_status = string.format('Uploading: %d/%d files', G.cloud_save_upload_done_files, G.cloud_save_upload_total_files)
                    end
                end
            end)
        end
    end
end

G.FUNCS.perform_load = function(url)
    if not url or url == '' then
        print("Load failed: empty URL")
        return
    end

    print("Loading save files from:", url)

    local profile_id = tostring(G.SETTINGS.profile or 1)
    local profile_dir = profile_id

    -- get https
    local ok, https = pcall(require, 'SMODS.https')
    if not ok or not https then
        local ok2, https2 = pcall(require, 'https')
        if ok2 and https2 then https = https2 end
    end
    if not https or not https.asyncRequest then
        print('Load failed: https async API not available')
        return
    end

    G.CLOUD_BUSY = G.CLOUD_BUSY or {}
    G.CLOUD_BUSY.load = true

    -- status tracking
    G.cloud_save_status = 'Listing remote files...'
    G.cloud_save_status_expiry = nil
    G.cloud_save_download_total_files = 0
    G.cloud_save_download_done_files = 0
    G.cloud_save_download_total_bytes = 0 -- unknown initially
    G.cloud_save_download_done_bytes = 0

    local base = tostring(url or '')
    if base:sub(-1) == '/' then base = base:sub(1, -2) end
    local list_url = base .. '/' .. profile_id

    -- Request file list via PATCH
    https.asyncRequest(list_url, { method = 'PATCH' }, function(code, body)
        if not (code == 200) or not body then
            G.CLOUD_BUSY.load = nil
            G.cloud_save_status = 'Failed to list remote save files'
            G.cloud_save_status_expiry = ((love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()) + 5
            print('Failed to list remote save files:', code, tostring(body))
            return
        end

        -- Parse JSON array of filenames (quick parser for ["a","b"]) - simple but effective for current backend
        local files = {}
        for fname in string.gmatch(body, '"([^"\n]+)"') do
            table.insert(files, fname)
        end

        if #files == 0 then
            G.CLOUD_BUSY.load = nil
            G.cloud_save_status = 'No files on server for this save'
            G.cloud_save_status_expiry = ((love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()) + 5
            print('No files reported by server for save', profile_id)
            return
        end

        G.cloud_save_download_total_files = #files
        G.cloud_save_download_done_files = 0
        G.cloud_save_download_done_bytes = 0

        local total = #files
        local done = 0
        local errors = {}

        for _, filename in ipairs(files) do
            local download_url = base .. '/' .. profile_id .. '/' .. filename
            https.asyncRequest(download_url, { method = 'GET' }, function(dcode, dbody)
                done = done + 1
                if dcode == 200 and dbody then
                    local written = false
                    if love and love.filesystem and love.filesystem.write then
                        local okw, err = pcall(love.filesystem.write, profile_dir .. '/' .. filename, dbody)
                        if not okw then
                            table.insert(errors, filename .. ': write failed: ' .. tostring(err))
                        else
                            written = true
                            print('Downloaded and wrote', filename)
                        end
                    else
                        table.insert(errors, filename .. ': no love.filesystem')
                    end

                    if written then
                        local chunk_size = #dbody
                        G.cloud_save_download_done_bytes = G.cloud_save_download_done_bytes + chunk_size
                    end
                else
                    table.insert(errors, filename .. ': download failed: ' .. tostring(dcode))
                end

                G.cloud_save_download_done_files = G.cloud_save_download_done_files + 1

                -- update status: we can show file progress and downloaded bytes
                local files_done = G.cloud_save_download_done_files
                local files_total = G.cloud_save_download_total_files
                local bytes_done = G.cloud_save_download_done_bytes
                local bytes_total = G.cloud_save_download_total_bytes
                if bytes_total and bytes_total > 0 then
                    local pct = math.floor((bytes_done / bytes_total) * 100)
                    G.cloud_save_status = string.format('Downloading: %d%% (%s/%s) - %d/%d files', pct, format_bytes(bytes_done), format_bytes(bytes_total), files_done, files_total)
                else
                    G.cloud_save_status = string.format('Downloading: %d/%d files (%s downloaded)', files_done, files_total, format_bytes(bytes_done))
                end

                if done >= total then
                    G.CLOUD_BUSY.load = nil
                    if #errors == 0 then
                        G.cloud_save_status = 'Download completed'
                        -- Soft-restart: reuse game's profile-load flow instead of hard quitting
                        local slot_num = tonumber(profile_id) or (G.SETTINGS.profile or 1)
                        G.focused_profile = slot_num
                        if G.FUNCS and G.FUNCS.load_profile then
                            pcall(G.FUNCS.load_profile, false)
                        elseif G.load_profile then
                            pcall(function() G:load_profile(slot_num) end)
                        end
                    else
                        G.cloud_save_status = 'Download completed with errors'
                    end
                    G.cloud_save_status_expiry = ((love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()) + 5
                end
            end)
        end
    end)
end

G.FUNCS.perform_delete = function(url)
    if not url or url == '' then
        print("Delete failed: empty URL")
        return
    end

    print("Deleting save at:", url)

    G.CLOUD_BUSY = G.CLOUD_BUSY or {}
    G.CLOUD_BUSY.delete = true

    local ok, https = pcall(require, 'SMODS.https')
    if not ok or not https then
        local ok2, https2 = pcall(require, 'https')
        if ok2 and https2 then https = https2 end
    end

    if not https or not https.asyncRequest then
        print('Delete failed: https async API not available')
        G.CLOUD_BUSY.delete = nil
        return
    end

    -- status
    G.cloud_save_status = 'Deleting remote save...'
    G.cloud_save_status_expiry = nil

    -- Build delete URL: DELETE <base>/<saveName>
    local base = tostring(url or '')
    if base:sub(-1) == '/' then base = base:sub(1, -2) end
    local profile_id = tostring(G.SETTINGS.profile or 1)
    local delete_url = base .. '/' .. profile_id

    https.asyncRequest(delete_url, { method = 'DELETE' }, function(code)
        G.CLOUD_BUSY.delete = nil
        if code == 200 or code == 204 then
            G.cloud_save_status = 'Delete completed'
        else
            G.cloud_save_status = 'Delete failed'
        end
        G.cloud_save_status_expiry = ((love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()) + 5
    end)
end


-- Validate a cloud URL. Adjust rules as needed (currently requires http(s) or file scheme and non-empty).
G.FUNCS.is_valid_cloud_url = function(url)
    local s = tostring(url or G.cloud_save_url or ''):match("^%s*(.-)%s*$") or ''
    if s == '' then return false end
    if s:match('^https?://') or s:match('^file://') then return true end
    return false
end

G.FUNCS.cloud_upload = function()
    local real = tostring(G.cloud_save_url or '')
    if not G.FUNCS.is_valid_cloud_url(real) then return end
    G.FUNCS.perform_upload(real)
end

G.FUNCS.cloud_load = function()
    local real = tostring(G.cloud_save_url or '')
    if not G.FUNCS.is_valid_cloud_url(real) then return end
    G.FUNCS.perform_load(real)
end

G.FUNCS.cloud_delete = function()
    local real = tostring(G.cloud_save_url or '')
    if not G.FUNCS.is_valid_cloud_url(real) then return end
    G.FUNCS.perform_delete(real)
end

-- Per-frame updater assigned to each cloud button container.
G.FUNCS.cloud_button_update = function(self)
    -- ensure config exists
    if not self.config then self.config = {} end

    -- remember original colours and label once (keep simple copies)
    if not self.config._orig_colour then self.config._orig_colour = copy_table(self.config.colour) end
    if not self.config._orig_text_colour then self.config._orig_text_colour = copy_table(self.config.text_colour) end
    if not self.config._orig_label then self.config._orig_label = self.config.label end

    local id = self.config.id or ''
    local valid = G.FUNCS.is_valid_cloud_url(G.cloud_save_url)

    -- If any cloud action is in-flight, treat as busy and disable buttons
    local busy = (G.CLOUD_BUSY and (G.CLOUD_BUSY.upload or G.CLOUD_BUSY.load or G.CLOUD_BUSY.delete)) and true or false

    if valid and not busy then
        -- enable clicking and restore colours/label
        if id == 'cloud_upload' then self.config.button = 'cloud_upload' end
        if id == 'cloud_load' then self.config.button = 'cloud_load' end
        if id == 'cloud_delete' then self.config.button = 'cloud_delete' end

        if self.config._orig_colour then self.config.colour = copy_table(self.config._orig_colour) end
        if self.config._orig_label then self.config.label = self.config._orig_label end

        -- restore original text colour for immediate child text elements (guarded, always assign a table)
        local restore_col = self.config._orig_text_colour or G.C.WHITE
        for _, r in ipairs(self.children or {}) do
            for _, t in ipairs(r.children or {}) do
                if t and t.config and t.UIT == G.UIT.T then
                    t.config.colour = copy_table(restore_col)
                end
            end
        end
    else
        -- disable clicking and gray out
        self.config.button = nil
        self.config.colour = copy_table(G.C.UI.BACKGROUND_INACTIVE)
        if self.config._orig_label then self.config.label = self.config._orig_label end
        for _, r in ipairs(self.children or {}) do
            for _, t in ipairs(r.children or {}) do
                if t and t.config and t.UIT == G.UIT.T then
                    t.config.colour = copy_table(G.C.UI.TEXT_LIGHT)
                end
            end
        end
    end

    -- Update status text display
    local status_text = G.cloud_save_status or ''
    if status_text ~= '' and self.config.status_text then
        -- ensure the status text element exists
        local txt = self.config.status_text
        txt.text = status_text
        txt.colour = copy_table(G.C.WHITE)
        txt.scale = 0.5

        -- position below buttons, centered
        txt.y = (self.config.align == 'cm' and self.config.h or 0) + 10
        txt.x = (self.config.align == 'cm' and self.config.w or 0) / 2

        -- fade out after expiry
        if G.cloud_save_status_expiry and G.cloud_save_status_expiry > 0 then
            local now = (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()
            if now >= G.cloud_save_status_expiry then
                -- fade out over 0.5s
                local fade_time = 0.5
                local elapsed = now - G.cloud_save_status_expiry + fade_time
                if elapsed < fade_time then
                    local alpha = 1 - (elapsed / fade_time)
                    txt.colour[4] = alpha
                else
                    txt.colour[4] = 0
                end
            else
                txt.colour[4] = 1 -- ensure fully visible while busy
            end
        end
    end
end

-- Allow specific text inputs to accept any printable character by overriding the engine text input handler
local _orig_text_input_key = G.FUNCS.text_input_key
G.FUNCS.text_input_key = function(args)
    args = args or {}
    local hook = G.CONTROLLER.text_input_hook

    -- If the currently hooked text input requests unrestricted input, handle keys here
    if hook and hook.config and hook.config.ref_table and hook.config.ref_table.unrestricted_input then
        if args.key == '[' or args.key == ']' then return end

        local hook_config = hook.config.ref_table
        hook_config.orig_colour = hook_config.orig_colour or copy_table(hook_config.colour)

        args.key = args.key or '%'
        -- detect shift/caps state robustly: use passed caps, capslock, hook_config.all_caps, controller held_keys, or love.keyboard
        local shift_active = args.caps or G.CONTROLLER.capslock or hook_config.all_caps or (G.CONTROLLER.held_keys and (G.CONTROLLER.held_keys['lshift'] or G.CONTROLLER.held_keys['rshift'])) or ((love and love.keyboard and (love.keyboard.isDown and (love.keyboard.isDown('lshift') or love.keyboard.isDown('rshift')))) and true or false)

        local keymap = {
            space = ' ',
            backspace = 'BACKSPACE',
            delete = 'DELETE',
            ['return'] = 'RETURN',
            right = 'RIGHT',
            left = 'LEFT'
        }

        -- Map common key names returned by the system to printable characters
        local key_name_to_char = {
            semicolon = ';', colon = ':', comma = ',', period = '.', dot = '.', slash = '/', ['backslash'] = '\\', ['-'] = '-', ['='] = '=', ['minus'] = '-', ['equals'] = '=',
            quote = "'", ['apostrophe'] = "'", grave = '`', tilde = '~'
        }
        if type(args.key) == 'string' and #args.key > 1 and key_name_to_char[args.key] then
            args.key = key_name_to_char[args.key]
        end

        -- If shift/caps is pressed, map common punctuation to their shifted equivalents (so ';' -> ':' when Shift held)
        local shift_map = {
            ['`'] = '~', ['1']='!', ['2']='@', ['3']='#', ['4']='$',
            ['5']='%', ['6']='^', ['7']='&', ['8']='*', ['9']='(',
            ['0']=')', ['-']='_', ['=']='+', [';'] = ':', ["'"] = '"',
            [','] = '<', ['.'] = '>', ['/'] = '?', ['\\'] = '|' }

        -- apply shift mapping for single-character punctuation keys when shift is active
        if shift_active and type(args.key) == 'string' and #args.key == 1 and shift_map[args.key] then
            args.key = shift_map[args.key]
        end

        -- allow the caller to input any single printable character (no corpus restriction)
        args.key = keymap[args.key] or (shift_active and string.upper(args.key) or args.key)

        --Start by setting the cursor position to the correct location
        TRANSPOSE_TEXT_INPUT(0)

        local text = hook_config.text

        if string.len(text.ref_table[text.ref_value]) > 0 and args.key == 'BACKSPACE' then
            MODIFY_TEXT_INPUT{
                letter = '',
                text_table = text,
                pos = text.current_position,
                delete = true
            }
            TRANSPOSE_TEXT_INPUT(-1)
        elseif string.len(text.ref_table[text.ref_value]) > 0 and args.key == 'DELETE' then
            MODIFY_TEXT_INPUT{
                letter = '',
                text_table = text,
                pos = text.current_position+1,
                delete = true
            }
            TRANSPOSE_TEXT_INPUT(0)
        elseif args.key == 'RETURN' then
            if hook.config.ref_table.callback then hook.config.ref_table.callback() end
            hook.parent.parent.config.colour = hook_config.colour
            local temp_colour = copy_table(hook_config.orig_colour)
            hook_config.colour[1] = G.C.WHITE[1]
            hook_config.colour[2] = G.C.WHITE[2]
            hook_config.colour[3] = G.C.WHITE[3]
            ease_colour(hook_config.colour, temp_colour)
            G.CONTROLLER.text_input_hook = nil
        elseif args.key == 'LEFT' then
            TRANSPOSE_TEXT_INPUT(-1)
        elseif args.key == 'RIGHT' then
            TRANSPOSE_TEXT_INPUT(1)
        elseif (hook_config.max_length or math.huge) > string.len(text.ref_table[text.ref_value]) and (string.len(args.key) == 1) then
            -- Accept any single-character input (no corpus check)
            MODIFY_TEXT_INPUT{
                letter = args.key,
                text_table = text,
                pos = text.current_position+1
            }
            TRANSPOSE_TEXT_INPUT(1)
        end
        return
    end

    -- default behaviour for other inputs
    return _orig_text_input_key(args)
end

-- safe wrapper that uses the engine `create_text_input` but ensures a finite (large) max_length
local _engine_create_text_input = create_text_input
function create_text_input_unrestricted(args)
    args = args or {}
    -- If caller asked for infinite, cap to a large but reasonable value to avoid building millions of UI nodes
    if not args.max_length or args.max_length == math.huge then args.max_length = 1024 end
    -- ensure our text_input_key override will treat this input as unrestricted
    args.unrestricted_input = true
    return _engine_create_text_input(args)
end

function cloud_saves_ui()
    G.cloud_save_url = G.cloud_save_url or ''

    local url_input = create_text_input_unrestricted({
        w = 8,
        max_length = 1024, -- large, effectively unlimited for user purposes but finite for engine
        prompt_text = 'Cloud URL',
        ref_table = G,
        ref_value = 'cloud_save_url',
        extended_corpus = true,
        callback = function()
            -- sync the value into the mod config immediately when user confirms the input
            if SMODS and SMODS.current_mod and type(SMODS.current_mod.config) == 'table' then
                SMODS.current_mod.config.cloud_save_url = tostring(G.cloud_save_url or '')
            end
            if SMODS and SMODS.save_mod_config then
                SMODS.save_mod_config(SMODS.current_mod)
            end
        end,
    })

    local upload_button = UIBox_button {
        id = 'cloud_upload',
        button = nil,
        colour = G.C.PALE_GREEN,
        minw = 3.2,
        label = { 'Upload Save' },
        scale = 0.45,
        func = 'cloud_button_update',
        text_colour = G.C.UI.TEXT_LIGHT,
    }

    local load_button = UIBox_button {
        id = 'cloud_load',
        button = nil,
        colour = G.C.BLUE,
        minw = 3.2,
        label = { 'Load Save' },
        scale = 0.45,
        func = 'cloud_button_update',
        text_colour = G.C.UI.TEXT_LIGHT,
    }

    local delete_button = UIBox_button {
        id = 'cloud_delete',
        button = nil,
        colour = G.C.RED,
        minw = 2.0,
        label = { 'Delete' },
        scale = 0.35,
        func = 'cloud_button_update',
        text_colour = G.C.UI.TEXT_LIGHT,
    }

    return {
        n = G.UIT.ROOT,
        config = { align = "cm", colour = G.C.CLEAR },
        nodes = {
            { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
                { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = { url_input } }
            } },
            { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
                { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = { upload_button } },
                { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = { load_button } },
                { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = { delete_button } },
            } },
            -- status text row: bound to G.cloud_save_status
            { n = G.UIT.R, config = { align = "cm", padding = 0.02 }, nodes = {
                { n = G.UIT.C, config = { align = "cm", padding = 0.02 }, nodes = {
                    { n = G.UIT.T, config = { ref_table = G, ref_value = 'cloud_save_status', scale = 0.45, colour = G.C.WHITE, shadow = false } }
                } }
            } },
        }
    }
end

-- Load initial config from SMODS.current_mod.config if present
if SMODS and SMODS.current_mod and type(SMODS.current_mod.config) == 'table' then
    local cfg = SMODS.current_mod.config
    if cfg.cloud_save_url ~= nil then
        G.cloud_save_url = tostring(cfg.cloud_save_url)
    end
end

-- helper to sync current cloud URL back into the mod config
local function sync_mod_config()
    if SMODS and SMODS.current_mod and type(SMODS.current_mod.config) == 'table' then
        SMODS.current_mod.config.cloud_save_url = tostring(G.cloud_save_url or '')
    end
end

-- Try to persist the mod config using engine helper if present, otherwise call
-- the mod-level save handler we register above.
local function persist_mod_config()
    if SMODS and SMODS.save_mod_config and SMODS.current_mod then
        pcall(SMODS.save_mod_config, SMODS.current_mod)
        return true
    end
    if SMODS and SMODS.current_mod and SMODS.current_mod.save_mod_config then
        pcall(SMODS.current_mod.save_mod_config, SMODS.current_mod)
        return true
    end
    return false
end

-- Fallback: if the engine doesn't provide SMODS.save_mod_config, provide a safe
-- mod-level saver that writes a tiny Lua config file into the game's save area.
-- This mirrors the format seen in %data%/config/<mod>.jkr (a Lua table returned).
local function write_mod_config_to_disk(mod)
    mod = mod or (SMODS and SMODS.current_mod)
    if not mod then return false end
    local id = tostring(mod.id or 'BalatroCloudSaves')
    local cfg = type(mod.config) == 'table' and mod.config or {}

    -- Only persist simple scalar values we care about to avoid complexity
    local url = tostring(cfg.cloud_save_url or '')

    local content = 'return {\n'
        .. '\t["cloud_save_url"] = ' .. string.format('%q', url) .. ',\n'
        .. '}\n'

    if love and love.filesystem and love.filesystem.write then
        -- ensure config directory exists; createDirectory is safe on all LÖVE versions
        if love.filesystem.createDirectory then pcall(love.filesystem.createDirectory, 'config') end
        local path = 'config/' .. id .. '.jkr'
        local ok, err = pcall(love.filesystem.write, path, content)
        if not ok then
            print('BalatroCloudSaves: failed to write config to', path, err)
            return false
        end
        return true
    else
        -- Can't persist: print to console so the user knows
        print('BalatroCloudSaves: no love.filesystem available to persist config; current URL:', url)
        return false
    end
end

-- If the engine doesn't provide a global save function, register a mod-level saver
-- so that SMODS or other code can call `current_mod.save_mod_config()` safely.
if SMODS and SMODS.current_mod then
    -- Always set the mod's save handler so engine callers like `mod.save_mod_config(mod)`
    -- will invoke our writer. We avoid delegating back to SMODS.save_mod_config here
    -- to prevent accidental recursion.
    SMODS.current_mod.save_mod_config = function(mod)
        mod = mod or SMODS.current_mod
        -- sync in-memory value first
        if mod and type(mod.config) == 'table' then
            mod.config.cloud_save_url = tostring(G.cloud_save_url or '')
        end
        write_mod_config_to_disk(mod)
    end
end

-- Also ensure we sync whenever the text input is confirmed (RETURN), the existing text input handler does this via callback,
-- but to be safe, hook the perform_* calls to update config as they use the URL
local _orig_perform_upload = G.FUNCS.perform_upload
G.FUNCS.perform_upload = function(url)
    -- keep original behaviour
    _orig_perform_upload(url)
    -- sync to mod config (in-memory)
    G.cloud_save_url = tostring(url or G.cloud_save_url or '')
    sync_mod_config()
    -- persist to disk via engine save helper when available
    persist_mod_config()
end

local _orig_perform_load = G.FUNCS.perform_load
G.FUNCS.perform_load = function(url)
    _orig_perform_load(url)
    G.cloud_save_url = tostring(url or G.cloud_save_url or '')
    sync_mod_config()
    persist_mod_config()
end

local _orig_perform_delete = G.FUNCS.perform_delete
G.FUNCS.perform_delete = function(url)
    _orig_perform_delete(url)
    G.cloud_save_url = tostring(url or G.cloud_save_url or '')
    sync_mod_config()
    persist_mod_config()
end

-- Initialize status fields if not present
G.cloud_save_status = G.cloud_save_status or ''
G.cloud_save_status_expiry = G.cloud_save_status_expiry or nil

-- Update per-frame cloud button updater to also manage status expiry
local _orig_cloud_button_update = G.FUNCS.cloud_button_update
G.FUNCS.cloud_button_update = function(self)
    -- expire status text after a timeout (5s) when set
    local now = (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.time()
    if G.cloud_save_status_expiry and now >= G.cloud_save_status_expiry then
        G.cloud_save_status = ''
        G.cloud_save_status_expiry = nil
    end

    -- call original behaviour to enable/disable buttons and text colours
    if _orig_cloud_button_update then pcall(_orig_cloud_button_update, self) end

    -- ensure the UI contains a text child we can bind to G.cloud_save_status
    -- (The UI element we add in cloud_saves_ui will bind to this variable)
end

SMODS.current_mod.config_tab = function()
    return { n = G.UIT.ROOT, config = {
        config = { r = 0.1, minw = 8, align = "tm", padding = 0.2, colour = G.C.BLACK },
    }, nodes = {
        cloud_saves_ui()
    } }
end
