local UEHelpers = require("UEHelpers")
local Config = require("config")

local ModActive = true

local State = {
    InfiniteAmmo = false,
    NoOverheat = false,
    GodMode = false,
    DamageBoost = false,
    NoRecoil = false,
    PowerUpLock = false,
    HordeMode = false,
    HudVisible = Config.Settings.DefaultHudVisible ~= false,
    TimeScaleIdx = 1,
    FireRateIdx = 1,
    LastMessage = "BI1945Trainer v2.0 Ready",
}

local RegisteredHooks = {}
local LoopHandle = nil
local SavedWeaponFloats = {}
local SavedGlobalInts = {}
local WeaponMaxAmmoCache = {}
local WeaponSchemaCache = {}
local GameStateSchemaCache = {}
local ObservedSlotMaxHealth = {}
local DamageHookLogCount = 0
local HudWidget = nil
local HudTextBlocks = {}
local HudHasDonorFont = false
local HudCreateFailedLogged = false
local RefreshHudWidget = nil
local TickCounter = 0

local function Log(msg)
    print(string.format("[BI1945Trainer] %s\n", tostring(msg)))
end

local function BoolTag(v)
    return v and "ON" or "OFF"
end

-- ============================================================================
-- Path & IPC Helpers (UE4SS_Trainer/runtime/state.json & cmd.txt)
-- ============================================================================
local CachedTrainerRoot = nil

local function GetTrainerRootDir()
    if CachedTrainerRoot then
        return CachedTrainerRoot
    end
    local okDir, dirs = pcall(IterateGameDirectories)
    if okDir and dirs and dirs.Game and dirs.Game.Binaries and dirs.Game.Binaries.Win64 then
        local win64 = dirs.Game.Binaries.Win64.__absolute_path
        if win64 then
            CachedTrainerRoot = win64 .. "\\..\\..\\..\\UE4SS_Trainer"
            return CachedTrainerRoot
        end
    end
    return nil
end

local function GetRuntimeFileCandidates(filename)
    local list = {}
    local root = GetTrainerRootDir()
    if root then
        table.insert(list, root .. "\\runtime\\" .. filename)
    end
    table.insert(list, "../../../UE4SS_Trainer/runtime/" .. filename)
    table.insert(list, "UE4SS_Trainer/runtime/" .. filename)
    return list
end

local function JsonEscape(str)
    local s = tostring(str or "")
    s = s:gsub("\\", "\\\\")
    s = s:gsub('"', '\\"')
    s = s:gsub("\r", "\\r")
    s = s:gsub("\n", "\\n")
    s = s:gsub("\t", "\\t")
    s = s:gsub("[%c]", "")
    return s
end

-- ============================================================================
-- Dynamic Schema Discovery (Cross-Map Compatible)
-- ============================================================================
local function WalkCustomClassHierarchy(cls, maxDepth, visitor)
    local current = cls
    local depth = 0
    while current and current:IsValid() and depth < (maxDepth or 8) do
        local clsFull = current:GetFullName()
        if depth > 0 and (
            clsFull:find("^Class /Script/Engine%.") or
            clsFull:find("^Class /Script/CoreUObject%.") or
            clsFull:find("^Class /Script/UMG%.")
        ) then
            break
        end
        visitor(current, clsFull)
        local okSuper, superCls = pcall(function() return current:GetSuperStruct() end)
        if not okSuper or not superCls or not superCls:IsValid() then break end
        current = superCls
        depth = depth + 1
    end
end

local function GetWeaponSchema(pawn)
    if not pawn or not pawn:IsValid() then return nil, nil end
    local cls = pawn:GetClass()
    if not cls or not cls:IsValid() then return nil, nil end

    local clsFull = cls:GetFullName()
    if WeaponSchemaCache[clsFull] then
        return WeaponSchemaCache[clsFull], clsFull
    end

    local schema = {
        ammoIntProps = {},
        maxAmmoIntProps = {},
        heatFloatProps = {},
        overheatBoolProps = {},
        reloadingBoolProps = {},
        canFireBoolProps = {},
        reloadDurationFloatProps = {},
        fireRateFloatProps = {},
        scatterZeroFloatProps = {},
        recoilRestorableFloatProps = {},
    }
    local seen = {}

    WalkCustomClassHierarchy(cls, 8, function(c)
        pcall(function()
            c:ForEachProperty(function(prop)
                local pname = prop:GetFName():ToString()
                if seen[pname] then return end
                seen[pname] = true

                local lower = string.lower(pname)
                local ptype = ""
                pcall(function() ptype = prop:GetClass():GetFName():ToString() end)

                if ptype == "IntProperty" then
                    if lower == "ammocount" or lower == "currentammo" or lower == "ammo" or
                       lower == "currentmagammo" or lower == "clipammo" or lower == "magammo" or
                       lower == "remainingammo" then
                        table.insert(schema.ammoIntProps, pname)
                    elseif lower == "maxammo" or lower == "magazinecapacity" or
                           lower == "maxmagammo" or lower == "clipsize" then
                        table.insert(schema.maxAmmoIntProps, pname)
                    end
                elseif ptype == "FloatProperty" then
                    if lower == "heat" or lower == "currentheat" or lower == "barrelheat" then
                        table.insert(schema.heatFloatProps, pname)
                    elseif lower == "reloadduration" or lower == "reloadtime" then
                        table.insert(schema.reloadDurationFloatProps, pname)
                    elseif lower == "roundspersecond" or lower == "firerate" then
                        table.insert(schema.fireRateFloatProps, pname)
                    elseif lower == "scattervalue" or lower == "currentscatter" then
                        table.insert(schema.scatterZeroFloatProps, pname)
                    elseif lower == "scattermult" or lower == "recoil" then
                        table.insert(schema.recoilRestorableFloatProps, pname)
                    end
                elseif ptype == "BoolProperty" then
                    if lower == "isoverheated" or lower == "overheat" then
                        table.insert(schema.overheatBoolProps, pname)
                    elseif lower == "reloading" or lower == "isreloading" then
                        table.insert(schema.reloadingBoolProps, pname)
                    elseif lower == "can fire" or lower == "canfire" or lower == "enablefire" then
                        table.insert(schema.canFireBoolProps, pname)
                    end
                end
            end)
        end)
    end)

    WeaponSchemaCache[clsFull] = schema
    Log(string.format(
        "Weapon schema cached: %s (ammo=%d heat=%d fireRate=%d scatter=%d recoil=%d)",
        clsFull,
        #schema.ammoIntProps, #schema.heatFloatProps,
        #schema.fireRateFloatProps, #schema.scatterZeroFloatProps, #schema.recoilRestorableFloatProps
    ))
    return schema, clsFull
end

local function GetGameStateSchema(gs)
    if not gs or not gs:IsValid() then return nil, nil end
    local cls = gs:GetClass()
    if not cls or not cls:IsValid() then return nil, nil end

    local clsFull = cls:GetFullName()
    if GameStateSchemaCache[clsFull] then
        return GameStateSchemaCache[clsFull], clsFull
    end

    local schema = {
        healthSlots = {},
        maxHealthSlots = {},
        pointsProps = {},
        artilleryProps = {},
    }
    local seen = {}

    WalkCustomClassHierarchy(cls, 8, function(c)
        pcall(function()
            c:ForEachProperty(function(prop)
                local pname = prop:GetFName():ToString()
                if seen[pname] then return end
                seen[pname] = true

                local lower = string.lower(pname)
                local ptype = ""
                pcall(function() ptype = prop:GetClass():GetFName():ToString() end)

                if ptype == "FloatProperty" then
                    local slotStr = lower:match("^w(%d+)%s+health$")
                        or lower:match("^weapon(%d+)%s*health$")
                        or lower:match("^weaponhealth(%d+)$")
                    if slotStr then
                        local slot = tonumber(slotStr)
                        if slot and not schema.healthSlots[slot] then
                            schema.healthSlots[slot] = pname
                        end
                    else
                        local mslot, suffix = lower:match("^w(%d+)%s*max%s*health(.*)$")
                        if not mslot then
                            mslot, suffix = lower:match("^weapon(%d+)%s*max%s*health(.*)$")
                        end
                        if mslot then
                            local slot = tonumber(mslot)
                            if slot then
                                local normSuffix = (suffix or ""):gsub("^%s+", ""):gsub("%s+$", "")
                                schema.maxHealthSlots[slot] = schema.maxHealthSlots[slot] or {}
                                schema.maxHealthSlots[slot][normSuffix] = pname
                            end
                        end
                    end
                elseif ptype == "IntProperty" then
                    if lower == "progpoints" or lower == "shoppoints" or lower == "totalpoints" or
                       (lower:find("points$") and not (
                           lower:find("spawn") or lower:find("landing") or lower:find("cover") or
                           lower:find("max") or lower:find("index") or lower:find("earned")
                       )) then
                        table.insert(schema.pointsProps, pname)
                    elseif lower == "artillery" then
                        table.insert(schema.artilleryProps, pname)
                    end
                end
            end)
        end)
    end)

    GameStateSchemaCache[clsFull] = schema
    return schema, clsFull
end

-- ============================================================================
-- Telemetry & State Sync (state.json)
-- ============================================================================
local function CollectTelemetry()
    local worldName = "Menu"
    local weaponName = "None"
    local pointsVal = -1
    local artilleryVal = -1
    local remainingVal = -1

    pcall(function()
        local world = UEHelpers.GetWorld()
        if world and world:IsValid() then
            worldName = world:GetFName():ToString()
        end
    end)

    local pc = nil
    pcall(function() pc = UEHelpers.GetPlayerController() end)
    if pc and pc:IsValid() then
        pcall(function()
            local pawn = pc.Pawn
            if pawn and pawn:IsValid() then
                local cls = pawn:GetClass()
                if cls and cls:IsValid() then
                    weaponName = cls:GetFName():ToString():gsub("_C$", "")
                end
            end
        end)
    end

    local gs = nil
    pcall(function() gs = UEHelpers.GetGameStateBase() end)
    if gs and gs:IsValid() then
        local schema = GetGameStateSchema(gs)
        if schema then
            for _, p in ipairs(schema.pointsProps) do
                local ok, v = pcall(function() return gs[p] end)
                if ok and type(v) == "number" then
                    pointsVal = v
                    break
                end
            end
            for _, p in ipairs(schema.artilleryProps) do
                local ok, v = pcall(function() return gs[p] end)
                if ok and type(v) == "number" then
                    artilleryVal = v
                    break
                end
            end
        end
        local okRem, rem = pcall(function() return gs.RemainingEnemies end)
        if okRem and type(rem) == "number" then
            remainingVal = rem
        end
    end

    local gi = nil
    pcall(function() gi = UEHelpers.GetGameInstance() end)
    if gi and gi:IsValid() then
        if pointsVal < 0 then
            local okTP, tp = pcall(function() return gi.TotalPoints end)
            if okTP and type(tp) == "number" then pointsVal = tp end
        end
        if artilleryVal < 0 then
            local okAC, ac = pcall(function() return gi.ArtilleryCount end)
            if okAC and type(ac) == "number" then artilleryVal = ac end
        end
    end

    return worldName, weaponName, pointsVal, artilleryVal, remainingVal
end

local function WriteStateFile(connected)
    local worldName, weaponName, pointsVal, artilleryVal, remainingVal = CollectTelemetry()
    local timeScale = Config.Settings.TimeScales[State.TimeScaleIdx] or 1.0
    local fireRateScale = Config.Settings.FireRateScales[State.FireRateIdx] or 1.0

    local json = string.format(
        '{\n' ..
        '  "connected": %s,\n' ..
        '  "timestamp": %d,\n' ..
        '  "world": "%s",\n' ..
        '  "weapon": "%s",\n' ..
        '  "points": %d,\n' ..
        '  "artillery": %d,\n' ..
        '  "remaining_enemies": %d,\n' ..
        '  "infinite_ammo": %s,\n' ..
        '  "no_overheat": %s,\n' ..
        '  "god_mode": %s,\n' ..
        '  "damage_boost": %s,\n' ..
        '  "no_recoil": %s,\n' ..
        '  "powerup_lock": %s,\n' ..
        '  "horde_mode": %s,\n' ..
        '  "hud_visible": %s,\n' ..
        '  "time_scale": %.2f,\n' ..
        '  "fire_rate_scale": %.2f,\n' ..
        '  "last_message": "%s"\n' ..
        '}\n',
        connected and "true" or "false",
        os.time(),
        JsonEscape(worldName),
        JsonEscape(weaponName),
        pointsVal,
        artilleryVal,
        remainingVal,
        State.InfiniteAmmo and "true" or "false",
        State.NoOverheat and "true" or "false",
        State.GodMode and "true" or "false",
        State.DamageBoost and "true" or "false",
        State.NoRecoil and "true" or "false",
        State.PowerUpLock and "true" or "false",
        State.HordeMode and "true" or "false",
        State.HudVisible and "true" or "false",
        timeScale,
        fireRateScale,
        JsonEscape(State.LastMessage)
    )

    for _, path in ipairs(GetRuntimeFileCandidates("state.json")) do
        local f = io.open(path, "w")
        if f then
            f:write(json)
            f:close()
            return true
        end
    end
    return false
end

local function Notify(msg)
    State.LastMessage = tostring(msg)
    Log(State.LastMessage)
    local ok, pc = pcall(UEHelpers.GetPlayerController)
    if ok and pc and pc:IsValid() then
        pcall(function()
            pc:ClientMessage(State.LastMessage, FName("None"), 3.0)
        end)
    end
    if RefreshHudWidget then
        pcall(RefreshHudWidget)
    end
    pcall(WriteStateFile, ModActive)
end

-- ============================================================================
-- Cleanup & Restore Helpers (Hot-Reload Hygiene)
-- ============================================================================
local function SaveWeaponFloatOnce(pawn, propName, category, curVal)
    local addr = pawn:GetAddress()
    local saveKey = string.format("0x%X:%s", addr, propName)
    if SavedWeaponFloats[saveKey] == nil then
        SavedWeaponFloats[saveKey] = {
            obj = pawn,
            propName = propName,
            value = curVal,
            category = category,
        }
    end
    return SavedWeaponFloats[saveKey]
end

local function RestoreWeaponFloatsByCategory(targetCategory)
    for key, entry in pairs(SavedWeaponFloats) do
        if targetCategory == nil or entry.category == targetCategory then
            if entry.obj and entry.obj:IsValid() then
                pcall(function()
                    entry.obj[entry.propName] = entry.value
                end)
            end
            SavedWeaponFloats[key] = nil
        end
    end
end

local function SaveGlobalIntOnce(obj, propName, curVal)
    local addr = obj:GetAddress()
    local saveKey = string.format("0x%X:%s", addr, propName)
    if SavedGlobalInts[saveKey] == nil then
        SavedGlobalInts[saveKey] = {
            obj = obj,
            propName = propName,
            value = curVal,
        }
    end
end

local function RestoreSavedGlobalInts()
    for key, entry in pairs(SavedGlobalInts) do
        if entry.obj and entry.obj:IsValid() then
            pcall(function()
                entry.obj[entry.propName] = entry.value
            end)
        end
        SavedGlobalInts[key] = nil
    end
end

local function DestroyHudWidget()
    if HudWidget and HudWidget:IsValid() then
        pcall(function()
            HudWidget:RemoveFromParent()
        end)
    end
    HudWidget = nil
    HudTextBlocks = {}
    HudHasDonorFont = false
end

local function CleanupMod()
    ModActive = false
    pcall(ClearAllDelayedActions)
    LoopHandle = nil

    for _, h in ipairs(RegisteredHooks) do
        pcall(UnregisterHook, h.name, h.preId, h.postId)
    end
    RegisteredHooks = {}

    DestroyHudWidget()
    RestoreWeaponFloatsByCategory(nil)
    RestoreSavedGlobalInts()
    State.LastMessage = "Mod unloaded"
    pcall(WriteStateFile, false)
    Log("Unloaded cleanly (hooks unregistered, HUD removed, saved properties restored).")
end

if ModRef and ModRef.OnUnload then
    ModRef:OnUnload(CleanupMod)
end

-- ============================================================================
-- P0 & P1 Weapon Mods (Ammo, NoOverheat, FireRate, NoSpread/NoRecoil)
-- ============================================================================
local function ApplyWeaponMods(pawn, pc)
    local schema, clsFull = GetWeaponSchema(pawn)
    if not schema then return end

    if State.InfiniteAmmo then
        local maxVal = 0
        for _, maxProp in ipairs(schema.maxAmmoIntProps) do
            local ok, v = pcall(function() return pawn[maxProp] end)
            if ok and type(v) == "number" and v > maxVal then
                maxVal = v
            end
        end

        WeaponMaxAmmoCache[clsFull] = WeaponMaxAmmoCache[clsFull] or {}
        for _, ammoProp in ipairs(schema.ammoIntProps) do
            local ok, cur = pcall(function() return pawn[ammoProp] end)
            if ok and type(cur) == "number" then
                if cur > 0 then
                    local prev = WeaponMaxAmmoCache[clsFull][ammoProp] or 0
                    if cur > prev then
                        WeaponMaxAmmoCache[clsFull][ammoProp] = cur
                    end
                end
                local cachedMax = WeaponMaxAmmoCache[clsFull][ammoProp] or 0
                local target = (maxVal > 0) and maxVal or (cachedMax > 0 and cachedMax or 30)
                if cur < target then
                    pcall(function() pawn[ammoProp] = target end)
                end
            end
        end

        for _, reloadProp in ipairs(schema.reloadingBoolProps) do
            local ok, v = pcall(function() return pawn[reloadProp] end)
            if ok and v == true then
                pcall(function() pawn[reloadProp] = false end)
            end
        end

        for _, canFireProp in ipairs(schema.canFireBoolProps) do
            local ok, v = pcall(function() return pawn[canFireProp] end)
            if ok and v == false then
                pcall(function() pawn[canFireProp] = true end)
            end
        end

        for _, durProp in ipairs(schema.reloadDurationFloatProps) do
            local ok, cur = pcall(function() return pawn[durProp] end)
            if ok and type(cur) == "number" and cur > 0.05 then
                SaveWeaponFloatOnce(pawn, durProp, "reload", cur)
                pcall(function() pawn[durProp] = 0.05 end)
            end
        end
    end

    if State.NoOverheat then
        for _, heatProp in ipairs(schema.heatFloatProps) do
            local ok, v = pcall(function() return pawn[heatProp] end)
            if ok and type(v) == "number" and v > 0.0 then
                pcall(function() pawn[heatProp] = 0.0 end)
            end
        end

        for _, ohProp in ipairs(schema.overheatBoolProps) do
            local ok, v = pcall(function() return pawn[ohProp] end)
            if ok and v == true then
                pcall(function() pawn[ohProp] = false end)
            end
        end
    end

    local fireRateScale = Config.Settings.FireRateScales[State.FireRateIdx] or 1.0
    if fireRateScale > 1.0 then
        for _, rateProp in ipairs(schema.fireRateFloatProps) do
            local ok, cur = pcall(function() return pawn[rateProp] end)
            if ok and type(cur) == "number" and cur > 0.0 then
                local saved = SaveWeaponFloatOnce(pawn, rateProp, "firerate", cur)
                local desired = saved.value * fireRateScale
                if math.abs(cur - desired) > 0.01 then
                    pcall(function() pawn[rateProp] = desired end)
                end
            end
        end
    end

    if State.NoRecoil then
        for _, spProp in ipairs(schema.scatterZeroFloatProps) do
            local ok, cur = pcall(function() return pawn[spProp] end)
            if ok and type(cur) == "number" and cur ~= 0.0 then
                pcall(function() pawn[spProp] = 0.0 end)
            end
        end
        for _, recProp in ipairs(schema.recoilRestorableFloatProps) do
            local ok, cur = pcall(function() return pawn[recProp] end)
            if ok and type(cur) == "number" and cur ~= 0.0 then
                SaveWeaponFloatOnce(pawn, recProp, "recoil", cur)
                pcall(function() pawn[recProp] = 0.0 end)
            end
        end
        if pc and pc:IsValid() then
            pcall(function()
                if type(pc.ScatterValue) == "number" and pc.ScatterValue ~= 0.0 then
                    pc.ScatterValue = 0.0
                end
                if type(pc.ScatterIndex) == "number" and pc.ScatterIndex ~= 0.0 then
                    pc.ScatterIndex = 0.0
                end
            end)
        end
    end
end

-- ============================================================================
-- P0: 6-Map Accurate Health Restoration / God Mode
-- ============================================================================
local function GetPreferredMapSuffix(gs)
    local okFlag, isIwo = pcall(function() return gs.T_Iwo_F_Peleliu end)
    if okFlag and type(isIwo) == "boolean" then
        return isIwo and "iwo" or "peleliu"
    end
    return nil
end

local function DetectMapTagFromWorld(worldKey, gs)
    local lower = string.lower(worldKey or "")
    if lower:find("iwo") then return "Iwo" end
    if lower:find("peleliu") then return "Peleliu" end
    if lower:find("phil") then return "Phill" end
    if lower:find("alaska") then return "Alaska" end
    if lower:find("pearl") then return "PearlHarbor" end
    if lower:find("wake") then return "WakeIsland" end

    if gs and gs:IsValid() then
        local okIwo, isIwo = pcall(function() return gs.T_Iwo_F_Peleliu end)
        if okIwo and type(isIwo) == "boolean" then
            return isIwo and "Iwo" or "Peleliu"
        end
        local okPhil, isPhil = pcall(function() return gs.T_Philip_F_Alaska end)
        if okPhil and type(isPhil) == "boolean" then
            return isPhil and "Phill" or "Alaska"
        end
    end
    return nil
end

local function ResolveSlotTargetMax(gs, schema, slot, preferredSuffix, worldKey)
    local variants = schema.maxHealthSlots[slot]
    if variants then
        if preferredSuffix and variants[preferredSuffix] then
            local ok, v = pcall(function() return gs[variants[preferredSuffix]] end)
            if ok and type(v) == "number" and v > 0 then return v end
        end
        if variants[""] then
            local ok, v = pcall(function() return gs[variants[""]] end)
            if ok and type(v) == "number" and v > 0 then return v end
        end
        for _, propName in pairs(variants) do
            local ok, v = pcall(function() return gs[propName] end)
            if ok and type(v) == "number" and v > 0 then return v end
        end
    end

    -- Fallback to BP_GameInstanceBH_C 6-map health lookup (W<slot>_Health_<MapTag>)
    local gi = UEHelpers.GetGameInstance()
    if gi and gi:IsValid() then
        local mapTag = DetectMapTagFromWorld(worldKey, gs)
        if mapTag then
            local giProp = string.format("W%d_Health_%s", slot, mapTag)
            local ok, v = pcall(function() return gi[giProp] end)
            if ok and type(v) == "number" and v > 0 then
                return v
            end
        end
    end

    local observed = ObservedSlotMaxHealth[worldKey] and ObservedSlotMaxHealth[worldKey][slot] or 0
    if observed > 0 then
        return observed
    end
    return 10000.0
end

local function HealAllWeapons(gs, pc)
    if not gs or not gs:IsValid() then return 0 end
    local schema = GetGameStateSchema(gs)
    if not schema then return 0 end

    local world = UEHelpers.GetWorld()
    local worldKey = (world and world:IsValid()) and world:GetFullName() or "default"
    ObservedSlotMaxHealth[worldKey] = ObservedSlotMaxHealth[worldKey] or {}

    local preferredSuffix = GetPreferredMapSuffix(gs)
    local hudWidget = nil
    if pc and pc:IsValid() then
        local okW, w = pcall(function() return pc.CoopWidget end)
        if okW and w and w:IsValid() then
            hudWidget = w
        end
    end

    local healed = 0
    for slot, healthProp in pairs(schema.healthSlots) do
        local okCur, cur = pcall(function() return gs[healthProp] end)
        if okCur and type(cur) == "number" then
            if cur > (ObservedSlotMaxHealth[worldKey][slot] or 0) then
                ObservedSlotMaxHealth[worldKey][slot] = cur
            end
            local targetMax = ResolveSlotTargetMax(gs, schema, slot, preferredSuffix, worldKey)
            if cur < targetMax then
                local okSet = pcall(function() gs[healthProp] = targetMax end)
                if okSet then
                    healed = healed + 1
                    if hudWidget then
                        pcall(function()
                            hudWidget["WeaponHealth" .. tostring(slot)] = targetMax
                        end)
                    end
                end
            end
        end
    end

    if healed > 0 and pc and pc:IsValid() then
        pcall(function() pc:UpdateSelectedWeaponHealth() end)
    end
    return healed
end

-- ============================================================================
-- P1: Shop Points, Artillery, Power-Up Lock, Unlock All Weapons & Battlefield
-- ============================================================================
local function AddShopPoints(amount)
    local updated = {}

    local gs = UEHelpers.GetGameStateBase()
    if gs and gs:IsValid() then
        local schema = GetGameStateSchema(gs)
        if schema then
            for _, propName in ipairs(schema.pointsProps) do
                local ok, cur = pcall(function() return gs[propName] end)
                if ok and type(cur) == "number" then
                    local nextVal = cur + amount
                    if pcall(function() gs[propName] = nextVal end) then
                        table.insert(updated, string.format("GS.%s:%d->%d", propName, cur, nextVal))
                    end
                end
            end
        end
    end

    local gi = UEHelpers.GetGameInstance()
    if gi and gi:IsValid() then
        local cls = gi:GetClass()
        if cls and cls:IsValid() then
            WalkCustomClassHierarchy(cls, 6, function(c)
                pcall(function()
                    c:ForEachProperty(function(prop)
                        local pname = prop:GetFName():ToString()
                        local lower = string.lower(pname)
                        local ptype = ""
                        pcall(function() ptype = prop:GetClass():GetFName():ToString() end)
                        if ptype == "IntProperty" and (
                            lower == "progpoints" or lower == "shoppoints" or lower == "totalpoints" or
                            (lower:find("points$") and not (
                                lower:find("spawn") or lower:find("landing") or lower:find("cover") or
                                lower:find("max") or lower:find("index") or lower:find("earned")
                            ))
                        ) then
                            local ok, cur = pcall(function() return gi[pname] end)
                            if ok and type(cur) == "number" then
                                local nextVal = cur + amount
                                if pcall(function() gi[pname] = nextVal end) then
                                    table.insert(updated, string.format("GI.%s:%d->%d", pname, cur, nextVal))
                                end
                            end
                        end
                    end)
                end)
            end)
        end
    end

    if #updated > 0 then
        Notify("Shop Points +" .. tostring(amount) .. " (" .. table.concat(updated, ", ") .. ")")
    else
        Notify("Shop Points failed: no valid points property in current level")
    end
end

local function AddArtillery(amount)
    local updated = {}

    local gs = UEHelpers.GetGameStateBase()
    if gs and gs:IsValid() then
        local schema = GetGameStateSchema(gs)
        if schema then
            for _, propName in ipairs(schema.artilleryProps) do
                local ok, cur = pcall(function() return gs[propName] end)
                if ok and type(cur) == "number" then
                    local nextVal = cur + amount
                    if pcall(function() gs[propName] = nextVal end) then
                        table.insert(updated, string.format("GS.%s:%d->%d", propName, cur, nextVal))
                    end
                end
            end
        end
    end

    local gi = UEHelpers.GetGameInstance()
    if gi and gi:IsValid() then
        local ok, cur = pcall(function() return gi.ArtilleryCount end)
        if ok and type(cur) == "number" then
            local nextVal = cur + amount
            if pcall(function() gi.ArtilleryCount = nextVal end) then
                table.insert(updated, string.format("GI.ArtilleryCount:%d->%d", cur, nextVal))
            end
        end
    end

    if #updated > 0 then
        Notify("Artillery +" .. tostring(amount) .. " (" .. table.concat(updated, ", ") .. ")")
    else
        Notify("Add Artillery failed: enter a combat map first")
    end
end

local function ApplyPowerUpLockTick(pc)
    if not State.PowerUpLock then return end
    if pc and pc:IsValid() then
        pcall(function()
            if type(pc.FirstPowerUp) == "number" and pc.FirstPowerUp == 0 then
                pc.FirstPowerUp = 1
            end
            if type(pc.SecondPowerUp) == "number" and pc.SecondPowerUp == 0 then
                pc.SecondPowerUp = 2
            end
            if type(pc.PowerUpCombinationValue) == "number" and pc.PowerUpCombinationValue == 0 then
                pc.PowerUpCombinationValue = 1
            end
        end)

        local okW, widget = pcall(function() return pc.CoopWidget end)
        if okW and widget and widget:IsValid() then
            pcall(function()
                if type(widget.PowerUpSeconds) == "number" and widget.PowerUpSeconds < 30 then
                    widget.PowerUpSeconds = 99
                end
            end)
        end
    end
end

local function ClearPlayerPowerUps()
    local ok, pc = pcall(UEHelpers.GetPlayerController)
    if ok and pc and pc:IsValid() then
        pcall(function()
            if type(pc.FirstPowerUp) == "number" then pc.FirstPowerUp = 0 end
            if type(pc.SecondPowerUp) == "number" then pc.SecondPowerUp = 0 end
            if type(pc.PowerUpCombinationValue) == "number" then pc.PowerUpCombinationValue = 0 end
        end)
    end
end

local function UnlockAllBoolArray(arr, activeSlot0, defaultUnlockedBool)
    if type(arr) ~= "userdata" then return false end
    local okType, tname = pcall(function() return arr:type() end)
    if not okType or tname ~= "TArray" then return false end

    local vals = {}
    local okIter = pcall(function()
        arr:ForEach(function(idx, elem)
            local okV, v = pcall(function() return elem:get() end)
            if okV then
                vals[idx] = v
            end
        end)
    end)
    if not okIter or #vals == 0 then return false end

    local unlockedVal = defaultUnlockedBool
    if type(activeSlot0) == "number" then
        local idx1 = activeSlot0 + 1
        if idx1 >= 1 and idx1 <= #vals and type(vals[idx1]) == "boolean" then
            unlockedVal = vals[idx1]
        end
    end
    if type(unlockedVal) ~= "boolean" then
        return false
    end

    local changed = false
    pcall(function()
        arr:ForEach(function(idx, elem)
            local okV, cur = pcall(function() return elem:get() end)
            if okV and type(cur) == "boolean" and cur ~= unlockedVal then
                elem:set(unlockedVal)
                changed = true
            end
        end)
    end)
    return changed or (#vals > 0)
end

local function UnlockAllWeapons()
    local pc = UEHelpers.GetPlayerController()
    local gs = UEHelpers.GetGameStateBase()
    local gi = UEHelpers.GetGameInstance()

    local activeSlot0 = nil
    if gs and gs:IsValid() then
        local okIdx, idx = pcall(function() return gs.P1WeaponIndex end)
        if okIdx and type(idx) == "number" and idx >= 0 then
            activeSlot0 = idx
        end
    end
    if activeSlot0 == nil and pc and pc:IsValid() then
        local okIdx, idx = pcall(function() return pc.PossedRandomWeaponIndex end)
        if okIdx and type(idx) == "number" and idx >= 0 then
            activeSlot0 = idx
        end
    end
    if activeSlot0 == nil then activeSlot0 = 0 end

    local actions = 0

    if pc and pc:IsValid() then
        local okArr, arr = pcall(function() return pc.WeaponLockArray end)
        if okArr and UnlockAllBoolArray(arr, activeSlot0, false) then
            actions = actions + 1
        end

        local okW, widget = pcall(function() return pc.CoopWidget end)
        if okW and widget and widget:IsValid() then
            for i = 1, 9 do
                local lockProp = string.format("%02dLockVisibility", i)
                pcall(function()
                    if type(widget[lockProp]) == "number" then
                        widget[lockProp] = 2
                        actions = actions + 1
                    end
                end)
            end
        end
    end

    if gs and gs:IsValid() then
        local okLA, lockArr = pcall(function() return gs["Weapon Lock Array"] end)
        if okLA and UnlockAllBoolArray(lockArr, activeSlot0, false) then
            actions = actions + 1
        end

        local okAA, availArr = pcall(function() return gs.WeaponAvailabilityArray end)
        if okAA and type(availArr) == "userdata" then
            pcall(function()
                availArr:ForEach(function(idx, elem)
                    local okV, cur = pcall(function() return elem:get() end)
                    if okV and type(cur) == "boolean" and cur ~= true then
                        elem:set(true)
                        actions = actions + 1
                    end
                end)
            end)
        end
    end

    if gi and gi:IsValid() then
        local cls = gi:GetClass()
        if cls and cls:IsValid() then
            WalkCustomClassHierarchy(cls, 6, function(c)
                pcall(function()
                    c:ForEachProperty(function(prop)
                        local pname = prop:GetFName():ToString()
                        local ptype = ""
                        pcall(function() ptype = prop:GetClass():GetFName():ToString() end)
                        if ptype == "BoolProperty" and pname:find("Available$") then
                            local okV, cur = pcall(function() return gi[pname] end)
                            if okV and cur == false then
                                pcall(function() gi[pname] = true end)
                                actions = actions + 1
                            end
                        end
                    end)
                end)
            end)
        end
    end

    if actions > 0 then
        Notify(string.format("Unlocked All Weapons (ref slot=%d, updated=%d)", activeSlot0, actions))
    else
        Notify("Unlock Weapons: no lock arrays found (enter a level first)")
    end
end

local function SpawnSupplyBox()
    local gm = UEHelpers.GetGameModeBase()
    if not gm or not gm:IsValid() then
        Notify("Spawn Supply Box failed: no active GameMode")
        return
    end

    local targetFn = nil
    local fnParamCount = 0
    WalkCustomClassHierarchy(gm:GetClass(), 6, function(c)
        if targetFn then return end
        pcall(function()
            c:ForEachFunction(function(fn)
                local fname = fn:GetFName():ToString()
                local norm = string.lower(fname):gsub("%s+", "")
                if norm == "spawnsupplybox" then
                    targetFn = fn
                    local cnt = 0
                    pcall(function()
                        fn:ForEachProperty(function()
                            cnt = cnt + 1
                        end)
                    end)
                    fnParamCount = cnt
                    return true
                end
            end)
        end)
    end)

    if not targetFn or not targetFn:IsValid() then
        Notify("Spawn Supply Box: function not available in this GameMode")
        return
    end
    if fnParamCount > 0 then
        Notify(string.format("Spawn Supply Box aborted: unexpected param count (%d)", fnParamCount))
        return
    end

    local okCall, err = pcall(function()
        gm:CallFunction(targetFn)
    end)
    if okCall then
        Notify("Spawned Supply Box!")
    else
        Notify("Spawn Supply Box failed: " .. tostring(err))
    end
end

local function ApplyHordeModeValues()
    if not State.HordeMode then return end
    local gs = UEHelpers.GetGameStateBase()
    if gs and gs:IsValid() then
        local okT, curTarget = pcall(function() return gs["Target Concurrent Enemy Number"] end)
        if okT and type(curTarget) == "number" then
            SaveGlobalIntOnce(gs, "Target Concurrent Enemy Number", curTarget)
            local desired = Config.Settings.HordeConcurrentTarget or 75
            if curTarget ~= desired then
                pcall(function() gs["Target Concurrent Enemy Number"] = desired end)
            end
        end
    end

    local gi = UEHelpers.GetGameInstance()
    if gi and gi:IsValid() then
        local okM, curMax = pcall(function() return gi.MaxCount end)
        if okM and type(curMax) == "number" then
            SaveGlobalIntOnce(gi, "MaxCount", curMax)
            local desiredMax = Config.Settings.HordeMaxCount or 80
            if curMax ~= desiredMax then
                pcall(function() gi.MaxCount = desiredMax end)
            end
        end
    end
end

local function ToggleHordeMode()
    State.HordeMode = not State.HordeMode
    if State.HordeMode then
        ApplyHordeModeValues()
        Notify(string.format(
            "Horde Mode: ON (Target=%d, Max=%d)",
            Config.Settings.HordeConcurrentTarget or 75,
            Config.Settings.HordeMaxCount or 80
        ))
    else
        RestoreSavedGlobalInts()
        Notify("Horde Mode: OFF (restored default enemy counts)")
    end
end

local function QuickFinishWave()
    local gs = UEHelpers.GetGameStateBase()
    if not gs or not gs:IsValid() then
        Notify("Quick Finish Wave failed: no active GameState")
        return
    end
    local ok, rem = pcall(function() return gs.RemainingEnemies end)
    if not ok or type(rem) ~= "number" then
        Notify("Quick Finish Wave: RemainingEnemies not found")
        return
    end
    if rem <= 1 then
        Notify(string.format("Quick Finish Wave: RemainingEnemies already %d", rem))
        return
    end
    if pcall(function() gs.RemainingEnemies = 1 end) then
        Notify(string.format("Quick Finish Wave: RemainingEnemies %d -> 1 (kill 1 enemy to finish)", rem))
    else
        Notify("Quick Finish Wave failed: unable to write RemainingEnemies")
    end
end

-- ============================================================================
-- Actor Classification & Damage Pipeline Hooks (God Mode + Damage Boost)
-- ============================================================================
local function IsPlayerWeaponActor(actor)
    if not actor or not actor:IsValid() then return false end

    local okPc, pc = pcall(UEHelpers.GetPlayerController)
    if okPc and pc and pc:IsValid() then
        local okPawn, pawn = pcall(function() return pc.Pawn end)
        if okPawn and pawn and pawn:IsValid() and actor:GetAddress() == pawn:GetAddress() then
            return true
        end
    end

    local okIsA1, isA1 = pcall(function()
        return actor:IsA("/Game/COOP/LatestMEthod/BP_PlayerWeaponPawn.BP_PlayerWeaponPawn_C")
    end)
    if okIsA1 and isA1 then return true end

    local okIsA2, isA2 = pcall(function()
        return actor:IsA("/Game/BP_WeaponPawn.BP_WeaponPawn_C")
    end)
    if okIsA2 and isA2 then return true end

    local cls = actor:GetClass()
    if not cls or not cls:IsValid() then return false end
    local clsFull = cls:GetFullName()

    return clsFull:find("PlayerWeaponPawn") ~= nil
        or clsFull:find("WeaponPawn") ~= nil
        or clsFull:find("BP_Type92") ~= nil
        or clsFull:find("BP_Type99") ~= nil
        or clsFull:find("BP_Type96") ~= nil
        or clsFull:find("BP_SK_Type10") ~= nil
        or clsFull:find("BP_Type11") ~= nil
        or clsFull:find("TankTurret") ~= nil
        or clsFull:find("BP_25Cal") ~= nil
        or clsFull:find("BP_M1919") ~= nil
        or clsFull:find("BP_50Call") ~= nil
        or clsFull:find("BP_75Cal") ~= nil
        or clsFull:find("BP_90mm") ~= nil
        or clsFull:find("BP_Bofors") ~= nil
        or clsFull:find("BP_M1917") ~= nil
        or clsFull:find("BP_Oerlikon") ~= nil
        or clsFull:find("BP_PlaneWeapon") ~= nil
end

local function IsEnemyActor(actor)
    if not actor or not actor:IsValid() then return false end
    if IsPlayerWeaponActor(actor) then return false end

    local okFriendly, friendly = pcall(function() return actor.Friendly end)
    if okFriendly and friendly == true then
        return false
    end

    local okChar, isChar = pcall(function()
        return actor:IsA("/Game/BH/Characters/BP_CharacterBase.BP_CharacterBase_C")
    end)
    if okChar and isChar then return true end

    local okVeh, isVeh = pcall(function()
        return actor:IsA("/Game/BH/Vehicles/BP_VehicleBase.BP_VehicleBase_C")
    end)
    if okVeh and isVeh then return true end

    local okPlane, isPlane = pcall(function()
        return actor:IsA("/Game/BH/Vehicles/BP_PlaneBase.BP_PlaneBase_C")
    end)
    if okPlane and isPlane then return true end

    local cls = actor:GetClass()
    if not cls or not cls:IsValid() then return false end
    local clsFull = cls:GetFullName()

    return clsFull:find("LandingCraft") ~= nil
        or clsFull:find("Submarine") ~= nil
        or clsFull:find("Fighter") ~= nil
        or clsFull:find("Bomber") ~= nil
        or clsFull:find("JapBoat") ~= nil
        or clsFull:find("PearlBoat") ~= nil
        or clsFull:find("Pearl_Japboat") ~= nil
        or clsFull:find("JapAmfiTank") ~= nil
        or clsFull:find("JapArmoredCar") ~= nil
        or clsFull:find("VehicleJapJeep") ~= nil
        or clsFull:find("CharacterHuman") ~= nil
end

local function IsPlayerCausedRadial(causer, instigator)
    if causer and causer:IsValid() and IsEnemyActor(causer) then
        return false
    end

    local okPc, pc = pcall(UEHelpers.GetPlayerController)
    local instValid = instigator and instigator:IsValid()
    local instMatchesPc = okPc and pc and pc:IsValid() and instValid and (instigator:GetAddress() == pc:GetAddress())
    local instIsPlayerCtrl = false
    if instValid then
        local okIsPC, res = pcall(function() return instigator:IsA("/Script/Engine.PlayerController") end)
        instIsPlayerCtrl = okIsPC and res
    end

    if instValid and not instIsPlayerCtrl and not instMatchesPc then
        return false
    end

    if instMatchesPc then
        return true
    end

    if causer and causer:IsValid() then
        if IsPlayerWeaponActor(causer) then
            return true
        end
        local cls = causer:GetClass()
        if cls and cls:IsValid() then
            local clsFull = cls:GetFullName()
            if clsFull:find("Proj") or clsFull:find("Shell") or clsFull:find("Bullet") or
               clsFull:find("Cannon") or clsFull:find("Artillery") or clsFull:find("Mortar") or
               clsFull:find("Barrel") or clsFull:find("Mine") or clsFull:find("Weapon") or
               clsFull:find("TankTurret") or clsFull:find("Type9") or clsFull:find("Type10") or
               clsFull:find("Bofors") or clsFull:find("Oerlikon") or clsFull:find("25Cal") or
               clsFull:find("50Call") or clsFull:find("75Cal") or clsFull:find("90mm") then
                return true
            end
        end
    end

    return false
end

local function MaybeLogDamageHook(tag, targetName, oldDmg, newDmg)
    if DamageHookLogCount < (Config.Settings.DebugDamageHookLogs or 5) then
        DamageHookLogCount = DamageHookLogCount + 1
        Log(string.format("DamageHook[%s] %s: %.2f -> %.2f", tag, tostring(targetName), oldDmg, newDmg))
    end
end

local function SafeRegisterNativeHook(fnPath, preCallback, postCallback)
    local ok, preId, postId = pcall(RegisterHook, fnPath, preCallback, postCallback)
    if ok and preId then
        table.insert(RegisteredHooks, { name = fnPath, preId = preId, postId = postId })
        Log("Hooked " .. fnPath)
    else
        Log("WARN: Failed to hook " .. fnPath .. " (" .. tostring(preId) .. ")")
    end
end

local function SetupDamageHooks()
    SafeRegisterNativeHook("/Script/Engine.GameplayStatics:ApplyDamage",
        function(Context, DamagedActor, BaseDamage, EventInstigator, DamageCauser, DamageTypeClass)
            if not ModActive or (not State.GodMode and not State.DamageBoost) then return end
            local okT, damaged = pcall(function() return DamagedActor:get() end)
            local okD, dmg = pcall(function() return BaseDamage:get() end)
            if not okT or not okD or type(dmg) ~= "number" or not damaged or not damaged:IsValid() then return end

            if State.GodMode and IsPlayerWeaponActor(damaged) then
                pcall(function() BaseDamage:set(0.0) end)
                MaybeLogDamageHook("ApplyDamage:God", damaged:GetFName():ToString(), dmg, 0.0)
            elseif State.DamageBoost and IsEnemyActor(damaged) then
                local boosted = dmg * Config.Settings.DamageMultiplier
                pcall(function() BaseDamage:set(boosted) end)
                MaybeLogDamageHook("ApplyDamage:Boost", damaged:GetFName():ToString(), dmg, boosted)
            end
        end
    )

    SafeRegisterNativeHook("/Script/Engine.GameplayStatics:ApplyPointDamage",
        function(Context, DamagedActor, BaseDamage, HitFromDirection, HitInfo, EventInstigator, DamageCauser, DamageTypeClass)
            if not ModActive or (not State.GodMode and not State.DamageBoost) then return end
            local okT, damaged = pcall(function() return DamagedActor:get() end)
            local okD, dmg = pcall(function() return BaseDamage:get() end)
            if not okT or not okD or type(dmg) ~= "number" or not damaged or not damaged:IsValid() then return end

            if State.GodMode and IsPlayerWeaponActor(damaged) then
                pcall(function() BaseDamage:set(0.0) end)
                MaybeLogDamageHook("ApplyPointDamage:God", damaged:GetFName():ToString(), dmg, 0.0)
            elseif State.DamageBoost and IsEnemyActor(damaged) then
                local boosted = dmg * Config.Settings.DamageMultiplier
                pcall(function() BaseDamage:set(boosted) end)
                MaybeLogDamageHook("ApplyPointDamage:Boost", damaged:GetFName():ToString(), dmg, boosted)
            end
        end
    )

    SafeRegisterNativeHook("/Script/Engine.GameplayStatics:ApplyRadialDamage",
        function(Context, WorldContextObject, BaseDamage, Origin, DamageRadius, DamageTypeClass, IgnoreActors, DamageCauser, InstigatedByController, bDoFullDamage, DamagePreventionChannel)
            if not ModActive or not State.DamageBoost then return end
            local okD, dmg = pcall(function() return BaseDamage:get() end)
            if not okD or type(dmg) ~= "number" then return end

            local okC, causer = pcall(function() return DamageCauser:get() end)
            local okI, inst = pcall(function() return InstigatedByController:get() end)
            if IsPlayerCausedRadial(okC and causer or nil, okI and inst or nil) then
                local boosted = dmg * Config.Settings.DamageMultiplier
                pcall(function() BaseDamage:set(boosted) end)
                local cname = (okC and causer and causer:IsValid()) and causer:GetFName():ToString() or "Radial"
                MaybeLogDamageHook("ApplyRadialDamage:Boost", cname, dmg, boosted)
            end
        end
    )

    SafeRegisterNativeHook("/Script/Engine.GameplayStatics:ApplyRadialDamageWithFalloff",
        function(Context, WorldContextObject, BaseDamage, MinimumDamage, Origin, DamageInnerRadius, DamageOuterRadius, DamageFalloff, DamageTypeClass, IgnoreActors, DamageCauser, InstigatedByController, DamagePreventionChannel)
            if not ModActive or not State.DamageBoost then return end
            local okD, dmg = pcall(function() return BaseDamage:get() end)
            local okMin, minDmg = pcall(function() return MinimumDamage:get() end)
            if not okD or type(dmg) ~= "number" then return end

            local okC, causer = pcall(function() return DamageCauser:get() end)
            local okI, inst = pcall(function() return InstigatedByController:get() end)
            if IsPlayerCausedRadial(okC and causer or nil, okI and inst or nil) then
                local boosted = dmg * Config.Settings.DamageMultiplier
                pcall(function() BaseDamage:set(boosted) end)
                if okMin and type(minDmg) == "number" then
                    pcall(function() MinimumDamage:set(minDmg * Config.Settings.DamageMultiplier) end)
                end
                local cname = (okC and causer and causer:IsValid()) and causer:GetFName():ToString() or "RadialFalloff"
                MaybeLogDamageHook("ApplyRadialDamageWithFalloff:Boost", cname, dmg, boosted)
            end
        end
    )
end

-- ============================================================================
-- Projectile BeginPlay Hook (Power-Up Lock & Boosted Bullet Speed)
-- ============================================================================
local function SetupProjectileHook()
    if not RegisterBeginPlayPostHook then return end
    RegisterBeginPlayPostHook(function(actorParam)
        if not ModActive or not State.PowerUpLock then return end

        local actor = actorParam
        if actorParam and type(actorParam) == "userdata" then
            if actorParam.get then
                local ok, unwrapped = pcall(function() return actorParam:get() end)
                if ok then actor = unwrapped end
            elseif actorParam.Get then
                local ok, unwrapped = pcall(function() return actorParam:Get() end)
                if ok then actor = unwrapped end
            end
        end

        if not actor or not actor.IsValid or not actor:IsValid() then return end

        local cls = actor:GetClass()
        if not cls or not cls:IsValid() then return end
        local clsFull = cls:GetFullName()

        if (clsFull:find("Proj") or clsFull:find("Bullet")) and
           not clsFull:find("Fake") and not clsFull:find("Enemy") then
            pcall(function()
                local targetSpd = Config.Settings.BoostedBulletSpeed or 60000.0
                if type(actor.BulletSpeed) == "number" and actor.BulletSpeed < targetSpd then
                    actor.BulletSpeed = targetSpd
                end
                if type(actor.PowerUp) == "number" and actor.PowerUp == 0 then
                    actor.PowerUp = 1
                end
                if type(actor.PowerUpCombinationVal) == "number" and actor.PowerUpCombinationVal == 0 then
                    actor.PowerUpCombinationVal = 1
                end
            end)
        end
    end)
    Log("Registered BeginPlayPostHook for projectile speed/powerup boost")
end

-- ============================================================================
-- In-Game UMG HUD Overlay (Procedural UUserWidget) & bi_help
-- ============================================================================
local function BuildHudLines()
    local timeScale = Config.Settings.TimeScales[State.TimeScaleIdx] or 1.0
    local fireScale = Config.Settings.FireRateScales[State.FireRateIdx] or 1.0
    return {
        { text = "BI1945 Trainer v2.0 (NumPad * Toggle)", on = true, header = true },
        { text = string.format("[1] Inf Ammo / Reload : %s", BoolTag(State.InfiniteAmmo)), on = State.InfiniteAmmo },
        { text = string.format("[2] No Overheat       : %s", BoolTag(State.NoOverheat)), on = State.NoOverheat },
        { text = string.format("[3] God Mode (Slots)  : %s", BoolTag(State.GodMode)), on = State.GodMode },
        { text = "[4] Heal All Weapons  : Trigger", on = false },
        { text = "[5] Shop Points +5000 : Trigger", on = false },
        { text = string.format("[6] Damage x%.0f       : %s", Config.Settings.DamageMultiplier or 10, BoolTag(State.DamageBoost)), on = State.DamageBoost },
        { text = string.format("[7] Game Speed        : %.2fx", timeScale), on = timeScale ~= 1.0 },
        { text = string.format("[/] Fire Rate         : %.1fx", fireScale), on = fireScale > 1.0 },
        { text = string.format("[+] No Recoil/Spread  : %s", BoolTag(State.NoRecoil)), on = State.NoRecoil },
        { text = string.format("[-] PowerUp/FastProj  : %s", BoolTag(State.PowerUpLock)), on = State.PowerUpLock },
        { text = "[.] Unlock Weapons    : Trigger  [0] Arty +5", on = false },
        { text = string.format("Ctrl+1 Supply | Ctrl+2 Horde:%s | Ctrl+3 Wave=1", BoolTag(State.HordeMode)), on = State.HordeMode },
        { text = "[8] Reset All | [9] Probe | WPF Panel Recommended", on = false },
    }
end

local function FindDonorFontInfo()
    local allTbs = FindAllOf("TextBlock")
    if allTbs then
        for _, tb in ipairs(allTbs) do
            if tb and tb:IsValid() then
                local ok, fObj, tName = pcall(function()
                    local f = tb.Font
                    if f and f.FontObject and f.FontObject:IsValid() then
                        return f.FontObject, f.TypefaceFontName
                    end
                    return nil, nil
                end)
                if ok and fObj and fObj:IsValid() then
                    return fObj, tName
                end
            end
        end
    end
    return nil, nil
end

local function EnsureHudWidget()
    if HudWidget and HudWidget:IsValid() then
        local okVp, inVp = pcall(function() return HudWidget:IsInViewport() end)
        if okVp and inVp then
            if not HudHasDonorFont then
                local donorFontObj = FindDonorFontInfo()
                if donorFontObj and donorFontObj:IsValid() then
                    DestroyHudWidget()
                else
                    return true
                end
            else
                return true
            end
        end
    end

    DestroyHudWidget()

    local pc = UEHelpers.GetPlayerController()
    local world = UEHelpers.GetWorld()
    if not pc or not pc:IsValid() or not world or not world:IsValid() then
        return false
    end

    local ok, err = pcall(function()
        local widgetCls = StaticFindObject("/Game/BH/Widgets/WBP_Empty.WBP_Empty_C")
        if not widgetCls or not widgetCls:IsValid() then
            pcall(LoadAsset, "/Game/BH/Widgets/WBP_Empty.WBP_Empty_C")
            widgetCls = StaticFindObject("/Game/BH/Widgets/WBP_Empty.WBP_Empty_C")
        end

        local widget = nil
        local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        if wbl and wbl:IsValid() and widgetCls and widgetCls:IsValid() then
            widget = wbl:Create(world, widgetCls, pc)
        end

        if not widget or not widget:IsValid() then
            local fallbackCls = (widgetCls and widgetCls:IsValid()) and widgetCls or StaticFindObject("/Script/UMG.UserWidget")
            if fallbackCls and fallbackCls:IsValid() then
                widget = StaticConstructObject(fallbackCls, pc)
            end
        end

        if not widget or not widget:IsValid() then
            error("Failed to construct UUserWidget")
        end

        local tree = widget.WidgetTree
        if not tree or not tree:IsValid() then
            local treeCls = StaticFindObject("/Script/UMG.WidgetTree")
            tree = StaticConstructObject(treeCls, widget)
            widget.WidgetTree = tree
        end
        if not tree or not tree:IsValid() then
            error("Failed to obtain WidgetTree")
        end

        local canvasCls = StaticFindObject("/Script/UMG.CanvasPanel")
        local canvas = tree.RootWidget
        local isCanvas = false
        if canvas and canvas:IsValid() then
            local okIs, res = pcall(function() return canvas:IsA("/Script/UMG.CanvasPanel") end)
            isCanvas = okIs and res
        end
        if not isCanvas then
            canvas = StaticConstructObject(canvasCls, tree)
            tree.RootWidget = canvas
        end
        if not canvas or not canvas:IsValid() then
            error("Failed to create root CanvasPanel")
        end

        local borderCls = StaticFindObject("/Script/UMG.Border")
        local border = StaticConstructObject(borderCls, tree)
        pcall(function() border:SetBrushColor({ R = 0.04, G = 0.06, B = 0.09, A = 0.78 }) end)
        pcall(function() border:SetPadding({ Left = 14.0, Top = 10.0, Right = 14.0, Bottom = 10.0 }) end)
        pcall(function() border:SetVisibility(3) end)

        local vboxCls = StaticFindObject("/Script/UMG.VerticalBox")
        local vbox = StaticConstructObject(vboxCls, tree)
        pcall(function() vbox:SetVisibility(3) end)
        border:AddChild(vbox)

        local donorFontObj, donorTypeface = FindDonorFontInfo()
        local hasFont = donorFontObj ~= nil and donorFontObj:IsValid()
        local tbCls = StaticFindObject("/Script/UMG.TextBlock")
        local lines = BuildHudLines()
        local createdBlocks = {}

        for _, entry in ipairs(lines) do
            local tb = StaticConstructObject(tbCls, tree)
            pcall(function()
                if hasFont then
                    tb.Font.FontObject = donorFontObj
                end
                if donorTypeface then
                    tb.Font.TypefaceFontName = donorTypeface
                end
                tb.Font.Size = entry.header and 14 or 12
            end)
            pcall(function() tb:SetShadowOffset({ X = 1.0, Y = 1.0 }) end)
            pcall(function() tb:SetShadowColorAndOpacity({ R = 0.0, G = 0.0, B = 0.0, A = 0.90 }) end)
            pcall(function() tb:SetVisibility(3) end)

            local added = pcall(function() vbox:AddChildToVerticalBox(tb) end)
            if not added then
                vbox:AddChild(tb)
            end
            table.insert(createdBlocks, tb)
        end

        local slot = canvas:AddChildToCanvas(border)
        if slot and slot:IsValid() then
            pcall(function() slot:SetPosition({ X = 20.0, Y = 20.0 }) end)
            pcall(function() slot:SetAutoSize(true) end)
        end

        widget:AddToViewport(999)
        pcall(function()
            widget:SetVisibility(State.HudVisible and 3 or 1)
        end)

        HudWidget = widget
        HudTextBlocks = createdBlocks
        HudHasDonorFont = hasFont
        HudCreateFailedLogged = false
        Log(string.format("UMG In-Game HUD created (lines=%d, donorFont=%s)", #createdBlocks, hasFont and "yes" or "no"))
    end)

    if not ok then
        DestroyHudWidget()
        if not HudCreateFailedLogged then
            HudCreateFailedLogged = true
            Log("WARN: Failed to create UMG In-Game HUD: " .. tostring(err))
        end
        return false
    end

    return true
end

RefreshHudWidget = function()
    if not ModActive then return end

    if not State.HudVisible then
        if HudWidget and HudWidget:IsValid() then
            pcall(function() HudWidget:SetVisibility(1) end)
        end
        return
    end

    if not EnsureHudWidget() then return end

    pcall(function() HudWidget:SetVisibility(3) end)

    local lines = BuildHudLines()
    local headerColor = { R = 0.96, G = 0.76, B = 0.25, A = 1.0 }
    local onColor     = { R = 0.25, G = 1.00, B = 0.45, A = 1.0 }
    local offColor    = { R = 0.85, G = 0.89, B = 0.93, A = 1.0 }

    for idx, entry in ipairs(lines) do
        local tb = HudTextBlocks[idx]
        if tb and tb:IsValid() then
            local c = entry.header and headerColor or (entry.on and onColor or offColor)
            pcall(function()
                tb:SetText(FText(entry.text))
                tb:SetColorAndOpacity({ SpecifiedColor = c, ColorUseRule = 0 })
            end)
        end
    end
end

local function PrintHelpToConsole()
    Log("=== BI1945Trainer v2.0 Hotkeys & Status ===")
    for _, entry in ipairs(BuildHudLines()) do
        Log("  " .. entry.text)
    end
end

-- ============================================================================
-- Time Dilation
-- ============================================================================
local function ApplyTimeDilation(scale)
    local gs = UEHelpers.GetGameplayStatics()
    local world = UEHelpers.GetWorld()
    if gs:IsValid() and world:IsValid() then
        gs:SetGlobalTimeDilation(world, scale)
        Notify(string.format("Time Dilation: %.2fx", scale))
        return
    end
    local ws = UEHelpers.GetWorldSettings()
    if ws:IsValid() then
        ws.TimeDilation = scale
        Notify(string.format("WorldSettings Time Dilation: %.2fx", scale))
        return
    end
    Notify("Time Dilation failed: no active level loaded")
end

-- ============================================================================
-- Non-Overwriting Runtime Probe (NumPad 9 / bi_probe)
-- ============================================================================
local function WriteProbeFile(content, worldShort)
    local ts = os.date("%Y%m%d_%H%M%S")
    local safeWorld = tostring(worldShort or "Unknown"):gsub("[^%w_%-]", "_")
    local stampedName = string.format("runtime_probe_%s_%s.txt", safeWorld, ts)

    local latestCandidates = {}
    local stampedCandidates = {}
    local root = GetTrainerRootDir()
    if root then
        table.insert(stampedCandidates, root .. "\\docs\\" .. stampedName)
        table.insert(latestCandidates, root .. "\\docs\\runtime_probe_latest.txt")
    end
    table.insert(stampedCandidates, "../../../UE4SS_Trainer/docs/" .. stampedName)
    table.insert(latestCandidates, Config.Settings.ProbeOutputRelPath)
    table.insert(latestCandidates, "UE4SS_Trainer/docs/runtime_probe_latest.txt")
    table.insert(latestCandidates, Config.Settings.ProbeFallbackPath)

    local stampedPath = nil
    for _, p in ipairs(stampedCandidates) do
        local f = io.open(p, "w")
        if f then
            f:write(content)
            f:close()
            stampedPath = p
            break
        end
    end

    local latestPath = nil
    for _, p in ipairs(latestCandidates) do
        local f = io.open(p, "w")
        if f then
            f:write(content)
            f:close()
            latestPath = p
            break
        end
    end

    return stampedPath or latestPath
end

local function SafeReadValue(obj, propName)
    local ok, val = pcall(function() return obj[propName] end)
    if not ok then return "<err>" end
    local t = type(val)
    if t == "number" or t == "boolean" or t == "string" then
        return tostring(val)
    elseif t == "userdata" then
        local okStr, s = pcall(function()
            if val.IsValid and not val:IsValid() then return "<invalid>" end
            if val.GetFullName then return val:GetFullName() end
            if val.ToString then return val:ToString() end
            if val.type then return "<" .. tostring(val:type()) .. ">" end
            return "<userdata>"
        end)
        return okStr and s or "<userdata>"
    end
    return tostring(val)
end

local function DumpClassChain(cls, instance, out, visitedClasses)
    local current = cls
    local depth = 0
    while current and current:IsValid() and depth < 8 do
        local clsFull = current:GetFullName()
        if depth > 0 and (
            clsFull:find("^Class /Script/Engine%.") or
            clsFull:find("^Class /Script/CoreUObject%.") or
            clsFull:find("^Class /Script/UMG%.")
        ) then
            table.insert(out, "  [Super truncated at " .. clsFull .. "]")
            break
        end

        if not visitedClasses[clsFull] then
            visitedClasses[clsFull] = true
            table.insert(out, string.format("  [Class] %s", clsFull))

            pcall(function()
                current:ForEachProperty(function(prop)
                    local pname = prop:GetFName():ToString()
                    local ptype = "?"
                    pcall(function() ptype = prop:GetClass():GetFName():ToString() end)
                    local valStr = ""
                    if instance and instance:IsValid() then
                        valStr = " = " .. SafeReadValue(instance, pname)
                    end
                    table.insert(out, string.format("    [Prop] %-36s (%s)%s", pname, ptype, valStr))
                end)
            end)

            pcall(function()
                current:ForEachFunction(function(fn)
                    local fname = fn:GetFName():ToString()
                    table.insert(out, string.format("    [Func] %s", fname))
                end)
            end)
        end

        local okSuper, superCls = pcall(function() return current:GetSuperStruct() end)
        if not okSuper or not superCls or not superCls:IsValid() then break end
        current = superCls
        depth = depth + 1
    end
end

local function RunRuntimeProbe()
    local out = {}
    local visited = {}

    table.insert(out, "=== Beach Invasion 1945 - Pacific Runtime Probe ===")
    table.insert(out, "Timestamp: " .. os.date("%Y-%m-%d %H:%M:%S"))
    table.insert(out, string.format("UE Version: %d.%d", UnrealVersion.GetMajor(), UnrealVersion.GetMinor()))

    local world = UEHelpers.GetWorld()
    local worldShort = world:IsValid() and world:GetFName():ToString() or "InvalidWorld"
    table.insert(out, "World: " .. (world:IsValid() and world:GetFullName() or "<invalid>"))

    local gi = UEHelpers.GetGameInstance()
    if gi:IsValid() then
        table.insert(out, "\n--- Active GameInstance ---")
        table.insert(out, "Instance: " .. gi:GetFullName())
        DumpClassChain(gi:GetClass(), gi, out, visited)
    end

    local pc = UEHelpers.GetPlayerController()
    if pc:IsValid() then
        table.insert(out, "\n--- Active PlayerController ---")
        table.insert(out, "Instance: " .. pc:GetFullName())
        DumpClassChain(pc:GetClass(), pc, out, visited)

        local pawn = pc.Pawn
        if pawn and pawn:IsValid() then
            table.insert(out, "\n--- Active Pawn ---")
            table.insert(out, "Instance: " .. pawn:GetFullName())
            DumpClassChain(pawn:GetClass(), pawn, out, visited)
        end

        local okSave, saveObj = pcall(function() return pc.SaveGame end)
        if okSave and saveObj and saveObj:IsValid() then
            table.insert(out, "\n--- PlayerController SaveGame ---")
            table.insert(out, "Instance: " .. saveObj:GetFullName())
            DumpClassChain(saveObj:GetClass(), saveObj, out, visited)
        end

        local okShop, shopWidget = pcall(function() return pc.ProgShopWidget end)
        if okShop and shopWidget and shopWidget:IsValid() then
            table.insert(out, "\n--- PlayerController ProgShopWidget ---")
            table.insert(out, "Instance: " .. shopWidget:GetFullName())
            DumpClassChain(shopWidget:GetClass(), shopWidget, out, visited)
        end
    end

    local gs = UEHelpers.GetGameStateBase()
    if gs:IsValid() then
        table.insert(out, "\n--- Active GameState ---")
        table.insert(out, "Instance: " .. gs:GetFullName())
        DumpClassChain(gs:GetClass(), gs, out, visited)
    end

    local gm = UEHelpers.GetGameModeBase()
    if gm:IsValid() then
        table.insert(out, "\n--- Active GameMode ---")
        table.insert(out, "Instance: " .. gm:GetFullName())
        DumpClassChain(gm:GetClass(), gm, out, visited)
    end

    local priorityClasses = {
        "PlayerController_BASE_C",
        "GameState_BASE_C",
        "BP_WeaponPawn_C",
        "BP_PlayerWeaponPawn_C",
        "BP_25Cal_Cannon_C",
        "BP_M1919_Wake_C",
        "BP_50Call_C",
        "BP_75Cal_C",
        "BP_90mm_Wake_C",
        "BP_Bofors_C",
        "BP_M1917_Wake_C",
        "BP_Oerlikon_C",
        "BP_PlaneWeapon_C",
        "WBP_ProgressiveShopPearlWake_C",
        "WBP_InGameWidget_BASE_C",
        "BP_COOP_Gamemode_Harbor_C",
        "BP_COOP_Gamemode_Wake_C",
        "BP_FighterBase_C",
        "BP_PearlFighter_C",
        "BP_Pearl_Bomber_C",
        "BP_Pearl_Flame_Bomber_C",
        "BP_Submarine_C",
        "BP_JapAmfiTank_Wake_C",
        "BP_JapArmoredCar2_Wake_C",
        "BP_Pearl_Japboat_C",
    }
    table.insert(out, "\n--- Priority Gameplay Classes ---")
    for _, clsName in ipairs(priorityClasses) do
        local inst = FindFirstOf(clsName)
        if inst and inst:IsValid() then
            local cls = inst:GetClass()
            if cls and cls:IsValid() and not visited[cls:GetFullName()] then
                table.insert(out, "Instance (" .. clsName .. "): " .. inst:GetFullName())
                DumpClassChain(cls, inst, out, visited)
            end
        end
    end

    local scanRoots = {
        { tag = "Pawns",   list = FindAllOf("Pawn") },
        { tag = "Widgets", list = FindAllOf("UserWidget") },
        { tag = "Actors",  list = FindAllOf("Actor") },
    }

    local function IsDecorativePack(clsFull)
        return clsFull:find("Industrial_Harbour") or
               clsFull:find("Megascans") or
               clsFull:find("Brushify") or
               clsFull:find("AbandonedFactory") or
               clsFull:find("Arctic_Base") or
               clsFull:find("Tropical_Jungle_Pack") or
               clsFull:find("MeatFactory") or
               clsFull:find("ArtOfExplosions") or
               clsFull:find("Water_Element") or
               clsFull:find("M5VFXVOL2") or
               clsFull:find("puddle")
    end

    for _, group in ipairs(scanRoots) do
        table.insert(out, "\n--- Discovered Game Classes (" .. group.tag .. ") ---")
        local list = group.list
        if list then
            local count = 0
            for _, obj in ipairs(list) do
                if obj:IsValid() then
                    local cls = obj:GetClass()
                    local clsFull = cls:GetFullName()
                    if not visited[clsFull] and not IsDecorativePack(clsFull) and (
                        clsFull:find("/Game/") or
                        clsFull:find("/PearlHarbor/") or
                        clsFull:find("Weapon") or
                        clsFull:find("Shop") or
                        clsFull:find("Wave") or
                        clsFull:find("Plane") or
                        clsFull:find("Bomber") or
                        clsFull:find("Boat") or
                        clsFull:find("Tank") or
                        clsFull:find("Submarine") or
                        clsFull:find("Fighter") or
                        clsFull:find("Turret") or
                        clsFull:find("Cannon") or
                        clsFull:find("Bofors") or
                        clsFull:find("Oerlikon")
                    ) then
                        count = count + 1
                        table.insert(out, "Instance: " .. obj:GetFullName())
                        DumpClassChain(cls, obj, out, visited)
                        if count >= 80 then
                            table.insert(out, "  [Truncated after 80 classes in " .. group.tag .. "]")
                            break
                        end
                    end
                end
            end
        end
    end

    local writtenPath = WriteProbeFile(table.concat(out, "\n"), worldShort)
    if writtenPath then
        Notify("Runtime Probe saved -> " .. writtenPath)
    else
        Notify("Runtime Probe failed to write file (check permissions)")
    end
end

-- ============================================================================
-- Unified Action Handlers (Shared by Hotkeys & WPF Overlay IPC)
-- ============================================================================
local Actions = {}

function Actions.toggle_ammo()
    State.InfiniteAmmo = not State.InfiniteAmmo
    if not State.InfiniteAmmo then
        RestoreWeaponFloatsByCategory("reload")
    else
        local pc = UEHelpers.GetPlayerController()
        if pc and pc:IsValid() and pc.Pawn and pc.Pawn:IsValid() then
            ApplyWeaponMods(pc.Pawn, pc)
        end
    end
    Notify("Infinite Ammo & Fast Reload: " .. BoolTag(State.InfiniteAmmo))
end

function Actions.toggle_noheat()
    State.NoOverheat = not State.NoOverheat
    if State.NoOverheat then
        local pc = UEHelpers.GetPlayerController()
        if pc and pc:IsValid() and pc.Pawn and pc.Pawn:IsValid() then
            ApplyWeaponMods(pc.Pawn, pc)
        end
    end
    Notify("No Overheat: " .. BoolTag(State.NoOverheat))
end

function Actions.toggle_god()
    State.GodMode = not State.GodMode
    if State.GodMode then
        local gs = UEHelpers.GetGameStateBase()
        local pc = UEHelpers.GetPlayerController()
        local healed = HealAllWeapons(gs, pc)
        Notify(string.format("God Mode: ON (healed %d slots)", healed))
    else
        Notify("God Mode: OFF")
    end
end

function Actions.heal_full()
    local gs = UEHelpers.GetGameStateBase()
    local pc = UEHelpers.GetPlayerController()
    if not gs or not gs:IsValid() then
        Notify("Heal All Weapons failed: no active level loaded")
        return
    end
    local healed = HealAllWeapons(gs, pc)
    Notify(string.format("Heal All Weapons: restored %d damaged slots", healed))
end

function Actions.add_points()
    AddShopPoints(Config.Settings.ShopPointsStep or 5000)
end

function Actions.toggle_damage()
    State.DamageBoost = not State.DamageBoost
    if State.DamageBoost then
        DamageHookLogCount = 0
        Notify(string.format("Damage Boost (%.1fx): ON", Config.Settings.DamageMultiplier or 10.0))
    else
        Notify("Damage Boost: OFF")
    end
end

function Actions.cycle_speed()
    local scales = Config.Settings.TimeScales
    State.TimeScaleIdx = (State.TimeScaleIdx % #scales) + 1
    ApplyTimeDilation(scales[State.TimeScaleIdx])
end

function Actions.cycle_firerate()
    local scales = Config.Settings.FireRateScales
    State.FireRateIdx = (State.FireRateIdx % #scales) + 1
    local scale = scales[State.FireRateIdx]
    if scale <= 1.0 then
        RestoreWeaponFloatsByCategory("firerate")
        Notify("Fire Rate Multiplier: 1.0x (Restored)")
    else
        local pc = UEHelpers.GetPlayerController()
        if pc and pc:IsValid() and pc.Pawn and pc.Pawn:IsValid() then
            ApplyWeaponMods(pc.Pawn, pc)
        end
        Notify(string.format("Fire Rate Multiplier: %.1fx", scale))
    end
end

function Actions.toggle_norecoil()
    State.NoRecoil = not State.NoRecoil
    if not State.NoRecoil then
        RestoreWeaponFloatsByCategory("recoil")
    else
        local pc = UEHelpers.GetPlayerController()
        if pc and pc:IsValid() and pc.Pawn and pc.Pawn:IsValid() then
            ApplyWeaponMods(pc.Pawn, pc)
        end
    end
    Notify("No Spread & No Recoil: " .. BoolTag(State.NoRecoil))
end

function Actions.toggle_powerup()
    State.PowerUpLock = not State.PowerUpLock
    if State.PowerUpLock then
        local pc = UEHelpers.GetPlayerController()
        ApplyPowerUpLockTick(pc)
        Notify("Power-Up Lock & Fast Projectiles: ON")
    else
        ClearPlayerPowerUps()
        Notify("Power-Up Lock & Fast Projectiles: OFF")
    end
end

function Actions.unlock_weapons()
    UnlockAllWeapons()
end

function Actions.add_artillery()
    AddArtillery(Config.Settings.ArtilleryStep or 5)
end

function Actions.spawn_supply()
    SpawnSupplyBox()
end

function Actions.toggle_horde()
    ToggleHordeMode()
end

function Actions.quick_wave()
    QuickFinishWave()
end

function Actions.toggle_hud()
    State.HudVisible = not State.HudVisible
    pcall(RefreshHudWidget)
    Notify("In-Game HUD Overlay: " .. BoolTag(State.HudVisible))
end

function Actions.probe()
    Log("Running Runtime Probe...")
    RunRuntimeProbe()
end

function Actions.reset_all()
    State.InfiniteAmmo = false
    State.NoOverheat = false
    State.GodMode = false
    State.DamageBoost = false
    State.NoRecoil = false
    State.PowerUpLock = false
    State.HordeMode = false
    State.TimeScaleIdx = 1
    State.FireRateIdx = 1
    RestoreWeaponFloatsByCategory(nil)
    RestoreSavedGlobalInts()
    ClearPlayerPowerUps()
    ApplyTimeDilation(1.0)
    Notify("All Trainer toggles RESET (OFF, 1.00x)")
end

-- ============================================================================
-- Game-Thread Maintenance Loop & IPC Command Polling (100ms)
-- ============================================================================
local function PollCmdFile()
    for _, cmdPath in ipairs(GetRuntimeFileCandidates("cmd.txt")) do
        local f = io.open(cmdPath, "r")
        if f then
            local content = f:read("*a")
            f:close()
            if content and content:match("%S") then
                local clearF = io.open(cmdPath, "w")
                if clearF then clearF:close() end
                for line in content:gmatch("[^\r\n]+") do
                    local cmd = line:match("^%s*(.-)%s*$")
                    if cmd ~= "" and Actions[cmd] then
                        pcall(Actions[cmd])
                    elseif cmd ~= "" then
                        Log("Unknown IPC command: " .. cmd)
                    end
                end
            end
            return
        end
    end
end

local function StartMaintenanceLoop()
    LoopHandle = LoopInGameThreadWithDelay(Config.Settings.LoopIntervalMs or 100, function()
        if not ModActive then return end

        pcall(PollCmdFile)

        local fireScale = Config.Settings.FireRateScales[State.FireRateIdx] or 1.0
        local anyWeaponMod = State.InfiniteAmmo or State.NoOverheat or State.NoRecoil or (fireScale > 1.0)

        if anyWeaponMod or State.GodMode or State.PowerUpLock or State.HordeMode then
            pcall(function()
                local pc = UEHelpers.GetPlayerController()
                if anyWeaponMod and pc and pc:IsValid() then
                    local okP, pawn = pcall(function() return pc.Pawn end)
                    if okP and pawn and pawn:IsValid() then
                        ApplyWeaponMods(pawn, pc)
                    end
                end

                if State.GodMode then
                    local gs = UEHelpers.GetGameStateBase()
                    if gs and gs:IsValid() then
                        HealAllWeapons(gs, pc)
                    end
                end

                if State.PowerUpLock and pc and pc:IsValid() then
                    ApplyPowerUpLockTick(pc)
                end

                if State.HordeMode then
                    ApplyHordeModeValues()
                end
            end)
        end

        TickCounter = TickCounter + 1
        if TickCounter >= (Config.Settings.StateSyncIntervalTicks or 10) then
            TickCounter = 0
            pcall(WriteStateFile, true)
            if State.HudVisible then
                local needRestore = (not HudWidget or not HudWidget:IsValid())
                if not needRestore then
                    local okVp, inVp = pcall(function() return HudWidget:IsInViewport() end)
                    needRestore = (not okVp or not inVp)
                end
                if needRestore then
                    pcall(RefreshHudWidget)
                end
            end
        end
    end)
end

-- ============================================================================
-- Hotkey & Console Registration
-- ============================================================================
local function BindHotkey(keyCode, actionFn)
    if keyCode then
        RegisterKeyBind(keyCode, function()
            ExecuteInGameThread(actionFn)
        end)
    end
end

local function BindCtrlHotkey(keyCode, actionFn)
    if keyCode then
        RegisterKeyBind(keyCode, { ModifierKey.CONTROL }, function()
            ExecuteInGameThread(actionFn)
        end)
    end
end

BindHotkey(Config.Hotkeys.AddArtillery,      Actions.add_artillery)
BindHotkey(Config.Hotkeys.InfiniteAmmo,      Actions.toggle_ammo)
BindHotkey(Config.Hotkeys.NoOverheat,        Actions.toggle_noheat)
BindHotkey(Config.Hotkeys.GodMode,           Actions.toggle_god)
BindHotkey(Config.Hotkeys.HealFull,          Actions.heal_full)
BindHotkey(Config.Hotkeys.AddShopPoints,     Actions.add_points)
BindHotkey(Config.Hotkeys.DamageBoost,       Actions.toggle_damage)
BindHotkey(Config.Hotkeys.CycleTimeDilation, Actions.cycle_speed)
BindHotkey(Config.Hotkeys.ResetAll,          Actions.reset_all)
BindHotkey(Config.Hotkeys.ProbeAndDump,      Actions.probe)
BindHotkey(Config.Hotkeys.ToggleHud,         Actions.toggle_hud)
BindHotkey(Config.Hotkeys.CycleFireRate,     Actions.cycle_firerate)
BindHotkey(Config.Hotkeys.NoRecoil,          Actions.toggle_norecoil)
BindHotkey(Config.Hotkeys.PowerUpLock,       Actions.toggle_powerup)
BindHotkey(Config.Hotkeys.UnlockWeapons,     Actions.unlock_weapons)

BindCtrlHotkey(Config.CtrlHotkeys.SpawnSupplyBox,  Actions.spawn_supply)
BindCtrlHotkey(Config.CtrlHotkeys.HordeMode,       Actions.toggle_horde)
BindCtrlHotkey(Config.CtrlHotkeys.QuickFinishWave, Actions.quick_wave)

RegisterConsoleCommandHandler("bi_probe", function(Cmd, CommandParts, Ar)
    ExecuteInGameThread(Actions.probe)
    return true
end)

RegisterConsoleCommandHandler("bi_help", function(Cmd, CommandParts, Ar)
    ExecuteInGameThread(PrintHelpToConsole)
    return true
end)

SetupDamageHooks()
SetupProjectileHook()
StartMaintenanceLoop()
ExecuteInGameThreadWithDelay(1500, function()
    if ModActive and State.HudVisible then
        pcall(RefreshHudWidget)
    end
end)
pcall(WriteStateFile, true)

Log("BI1945Trainer v2.0 loaded. Use WPF overlay or NumPad keys (type bi_help in console for list).")
