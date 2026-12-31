-- Whether a "safe" mod is above this one in the mod list. Noita runs the mods
-- from the top down, so such a mod could have replaced any of our files, and be
-- running its own code with our access to the computer. "Unsafe" mods have that
-- access anyway, so they may be above us.
--
-- This is only good for advising users with harmless mods. A malicious mod above
-- us can replace this code too, so "false" does not mean that all is well, and
-- nothing we show should suggest that it does.
--
-- It has to be here, before pollnet removes io, and not in a file of its own, as
-- dofile would also run whatever other mods appended to that file.
local function has_safe_mod_above()
    for _, mod_id in ipairs(ModGetActiveModIDs()) do
        if mod_id == "streamer_wands" then return false end
        -- Noita does not let ModTextFileGetContent read mod.xml.
        local file = io.open("mods/" .. mod_id .. "/mod.xml")
        -- Mods from the Steam Workshop are elsewhere. Noita does not allow unsafe
        -- mods there, so they count as safe.
        if not file then return true end
        local xml = file:read("*a")
        file:close()
        -- Noita's template for mod.xml has the attribute in a comment.
        xml = xml:gsub("<!%-%-.-%-%->", "")
        if not xml:find('request_no_api_restrictions%s*=%s*"1"') then return true end
    end
    return false
end
-- It is only advice, so if it fails, carry on without it.
local checked, safe_mod_above = pcall(has_safe_mod_above)

-- pollnet MUST BE THE FIRST DOFILE as after the first dofile completes, arbitrary
-- code from other mods may run in our state. pollnet self-sanitises the state.
dofile_once("mods/streamer_wands/files/lib/pollnet.lua")

dofile_once("mods/streamer_wands/files/scripts/materials.lua")
function is_valid_entity(entity_id)
    return entity_id ~= nil and entity_id ~= 0
end

function OnWorldPostUpdate()
    function get_world_state()
        local world = EntityGetWithTag("world_state") or nil
        if world ~= nil then
            return EntityGetFirstComponentIncludingDisabled(world[1], "WorldStateComponent")
        end
    end

    function get_shift_materials()
        local world_comp = get_world_state()
        local mats = ComponentGetValue2(world_comp, "changed_materials")
        local mats_table = {}
        for i, mat in ipairs(mats) do
            local mat_name = GameTextGetTranslatedOrNot("$mat_" .. mat)
            local mat_name_apoth = GameTextGetTranslatedOrNot("$material_" .. mat)
            if mat_name_apoth ~= "" then
                mat_name = mat_name_apoth
            end
            if mat_name == "" then
                if materials[mat] then
                    mat_name = GameTextGetTranslatedOrNot(materials[mat])
                else
                    mat_name = mat
                end
            end
            table.insert(mats_table, mat .. "%@%" .. mat_name)
        end
        return table.concat(mats_table, "<,>")
    end

    local world_state = GameGetWorldStateEntity()
    if (_ws_main and is_valid_entity(world_state)) then
        _ws_main()
    end
    local shiftMaterials = get_shift_materials()
    local shiftNumber = tonumber(GlobalsGetValue("fungal_shift_iteration", "0"))
    GlobalsSetValue("shift#" .. shiftNumber, shiftMaterials)
end

function OnPlayerSpawned(player_entity)
    if checked and safe_mod_above then
        GamePrint("Streamer Wands: for your security, move this mod to the top of your mod list.")
    end
    dofile("mods/streamer_wands/files/ws/ws.lua")
end

function OnWorldInitialized()
    if GlobalsGetValue("start_time", "") == "" then
        local year, month, day, hour, minute, second = GameGetDateAndTimeUTC()
        GlobalsSetValue("start_time", table.concat({ year, month - 1, day, hour, minute, second }, ","))
    end
end

function OnWorldPreUpdate()
    if ModSettingGet("streamer_wands.seed") then return end
    if StatsGetValue("dead") ~= "1" then return end
    local gui = GuiCreate()
    GuiStartFrame(gui)
    width, height = GuiGetScreenDimensions(gui)
    GuiText(gui, 5, height - 15, "Seed: " .. StatsGetValue("world_seed"))
end

function OnPausePreUpdate()
    if (_ws_main) then
        _ws_main()
    end
end

function OnModInit()
    if not ModSettingGet("streamer_wands.seed") then
        local path = 'data/translations/common.csv'
        local text = _G['ModTextFileGetContent'](path)
        local item = text:match('menu_no,.-\n')
        print("hey idiot", item)
        local entries = {}
        item:gsub('([^,]*),', function(x)
            if x == '' then x = entries[2] end
            table.insert(entries, x)
        end)

        local function no_seed(x)
            local idx = 1
            return x:gsub('(, -[^:]-: )$0(,)', function(y, z)
                idx = idx + 1
                if (idx == 1) then
                    entries[idx] = ',' .. entries[idx]
                end
                return y .. entries[idx] .. z
            end)
        end
        local updated = text
            :gsub('menupause_worldseed,.-\n',
                no_seed)
            :gsub('log_worldseed,.-\n', no_seed)
        _G['ModTextFileSetContent'](path, updated)
    end
end
