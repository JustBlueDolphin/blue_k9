-- Client-side helper bridge for blue_k9 (notifications, keybinds, K9 ped checks, appearance snapshot/restore).

ClientBridge = {}

local allowedModelHashes = {}
for modelName, enabled in pairs(Config.K9Ped.AllowedModels or {}) do
    if enabled then
        allowedModelHashes[joaat(modelName)] = true
    end
end

function ClientBridge.notify(description, ntype, title)
    lib.notify({
        title = title or 'K9 Unit',
        description = description,
        type = ntype or 'inform',
        duration = 4000,
    })
end

function ClientBridge.isK9Ped(ped)
    local p = ped or PlayerPedId()
    if not p or p == 0 or not DoesEntityExist(p) then return false end
    return allowedModelHashes[GetEntityModel(p)] == true
end

---Register a keybind using blue_keybinds if present, otherwise standard ox_lib lib.addKeybind.
---@param name string
---@param description string
---@param defaultKey string?
---@param onPressed fun()
function ClientBridge.registerKeybind(name, description, defaultKey, onPressed)
    if type(defaultKey) ~= 'string' or defaultKey == '' then return end

    if GetResourceState('blue_keybinds') == 'started' then
        local cmd = 'blue_k9_bind_' .. name
        RegisterCommand(cmd, function()
            onPressed()
        end, false)
        local ok = pcall(function()
            exports.blue_keybinds:register(GetCurrentResourceName(), cmd, description, 'keyboard', defaultKey)
        end)
        if ok then return end
    end

    lib.addKeybind({
        name = 'blue_k9_' .. name,
        description = description,
        defaultKey = defaultKey,
        onPressed = onPressed,
    })
end

---Snapshot the local player's current appearance before swapping to a K9 ped.
---@return table
function ClientBridge.snapshotAppearance()
    local ped = PlayerPedId()
    if GetResourceState('illenium-appearance') == 'started' then
        local ok, app = pcall(function()
            return exports['illenium-appearance']:getPedAppearance(ped)
        end)
        if ok and type(app) == 'table' then
            return { provider = 'illenium', data = app }
        end
    elseif GetResourceState('fivem-appearance') == 'started' then
        local ok, app = pcall(function()
            return exports['fivem-appearance']:getPedAppearance(ped)
        end)
        if ok and type(app) == 'table' then
            return { provider = 'fivem', data = app }
        end
    end

    -- Native fallback: record model, components, and props
    local components = {}
    for comp = 0, 11 do
        components[comp] = {
            drawable = GetPedDrawableVariation(ped, comp),
            texture = GetPedTextureVariation(ped, comp),
            palette = GetPedPaletteVariation(ped, comp),
        }
    end
    local props = {}
    for prop = 0, 7 do
        props[prop] = {
            drawable = GetPedPropIndex(ped, prop),
            texture = GetPedPropTextureIndex(ped, prop),
        }
    end

    return {
        provider = 'native',
        model = GetEntityModel(ped),
        components = components,
        props = props,
    }
end

---Restore a previously captured player appearance snapshot.
---@param snapshot table?
function ClientBridge.restoreAppearance(snapshot)
    if type(snapshot) ~= 'table' then return end

    if snapshot.provider == 'illenium' and GetResourceState('illenium-appearance') == 'started' then
        pcall(function()
            exports['illenium-appearance']:setPlayerAppearance(snapshot.data)
        end)
        return
    elseif snapshot.provider == 'fivem' and GetResourceState('fivem-appearance') == 'started' then
        pcall(function()
            exports['fivem-appearance']:setPlayerAppearance(snapshot.data)
        end)
        return
    end

    local model = snapshot.model or `mp_m_freemode_01`
    if lib.requestModel(model, 5000) then
        SetPlayerModel(PlayerId(), model)
        SetModelAsNoLongerNeeded(model)
        local ped = PlayerPedId()
        if type(snapshot.components) == 'table' then
            for comp, c in pairs(snapshot.components) do
                SetPedComponentVariation(ped, comp, c.drawable or 0, c.texture or 0, c.palette or 0)
            end
        end
        if type(snapshot.props) == 'table' then
            for prop, p in pairs(snapshot.props) do
                if (p.drawable or -1) >= 0 then
                    SetPedPropIndex(ped, prop, p.drawable, p.texture or 0, true)
                else
                    ClearPedProp(ped, prop)
                end
            end
        end
    end
end
