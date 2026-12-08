-- ox_lib menus (/k9 and /k9cert) and optional ox_target scent-locking for blue_k9.

local function formatSkillList(skills)
    if type(skills) ~= 'table' or #skills == 0 then
        return 'None trained'
    end
    local names = {}
    for i = 1, #skills do
        local cat = Config.ScentCategories[skills[i]]
        names[#names + 1] = cat and cat.label or skills[i]
    end
    return table.concat(names, ', ')
end

local function buildCategoryChecklistDialog(title, currentSkills, allowNotes, currentNotes, allowRankSelect)
    local ids = BlueK9Logic.listEnabledCategories(Config.ScentCategories)
    local currentSet = {}
    for i = 1, #(currentSkills or {}) do
        currentSet[currentSkills[i]] = true
    end

    local fields = {}
    for i = 1, #ids do
        local id = ids[i]
        local cat = Config.ScentCategories[id]
        fields[#fields + 1] = {
            type = 'checkbox',
            label = cat.label or id,
            checked = currentSet[id] == true,
        }
    end

    local nextIdx = #ids + 1
    local rankIdx = nil
    if allowRankSelect then
        local rankOptions = {
            { value = 'keep', label = 'Keep existing XP' },
        }
        local maxLvl = BlueK9Logic.maxLevel(Config.Progression)
        local levels = Config.Progression and Config.Progression.Levels or {}
        for lvl = 1, maxLvl do
            local def = levels[lvl]
            local lbl = (type(def) == 'table' and def.label) or ('Level ' .. tostring(lvl))
            rankOptions[#rankOptions + 1] = {
                value = tostring(lvl),
                label = ('Lv.%d %s'):format(lvl, lbl),
            }
        end
        fields[#fields + 1] = {
            type = 'select',
            label = 'Starting / Override Rank',
            default = 'keep',
            options = rankOptions,
            clearable = false,
        }
        rankIdx = nextIdx
        nextIdx = nextIdx + 1
    end

    local notesIdx = nil
    if allowNotes then
        fields[#fields + 1] = {
            type = 'input',
            label = 'Certification Notes (optional)',
            default = currentNotes or '',
            max = 255,
        }
        notesIdx = nextIdx
    end

    local maxSkills = tonumber(Config.Skills.MaxSkills) or 0
    local header = maxSkills > 0 and ('%s (Max %d)'):format(title, maxSkills) or title
    local input = lib.inputDialog(header, fields)
    if not input then return nil end

    local selected = {}
    for i = 1, #ids do
        if input[i] == true then
            selected[#selected + 1] = ids[i]
        end
    end

    if maxSkills > 0 and #selected > maxSkills then
        ClientBridge.notify(('Maximum %d scent skills allowed; extra selections were trimmed.'):format(maxSkills), 'warning')
        while #selected > maxSkills do
            selected[#selected] = nil
        end
    end

    local grantLevel = nil
    if rankIdx and input[rankIdx] and input[rankIdx] ~= 'keep' then
        grantLevel = tonumber(input[rankIdx])
    end

    local notes = notesIdx and input[notesIdx] or nil
    return selected, notes, grantLevel
end

-- =============================================================================
-- Main K9 Menu (/k9)
-- =============================================================================

local openMainMenu
local openSkillsMenu
local openSkillDetailMenu

local function canRunDrillOnSkill(prog, unlockedCount)
    local skillMode = Config.Skills.Mode or 'learn'
    local maxSkills = tonumber(Config.Skills.MaxSkills) or 0
    local trainCfg = Config.Progression and Config.Progression.Training or {}
    local progEnabled = Config.Progression and Config.Progression.Enabled ~= false

    if not prog.unlocked then
        local canLearn = (skillMode == 'learn' or skillMode == 'both')
        local slotsFull = maxSkills > 0 and unlockedCount >= maxSkills
        return canLearn and not slotsFull, canLearn, slotsFull
    end

    if not progEnabled then
        return false, false, false
    end
    if prog.level >= prog.maxLevel then
        return false, false, false
    end
    local maxDrill = tonumber(trainCfg.MaxDrillLevel)
    if maxDrill ~= nil and prog.level >= maxDrill then
        return false, false, false
    end
    return true, false, false
end

local function buildSkillMetadata(prog, cat)
    local progEnabled = Config.Progression and Config.Progression.Enabled ~= false
    local statusVal
    if prog.unlocked then
        statusVal = progEnabled and ('Lv.%d %s'):format(prog.level, prog.rankLabel) or 'Trained'
    else
        statusVal = 'Untrained'
    end

    local xpLabel, xpVal
    if prog.unlocked then
        xpLabel = 'XP'
        if prog.nextXp then
            xpVal = ('%d / %d'):format(prog.xp, prog.nextXp)
        else
            xpVal = ('%d (MAX)'):format(prog.xp)
        end
    else
        xpLabel = 'Unlock XP'
        xpVal = ('%d / %d'):format(prog.unlockXp, prog.unlockRequired)
    end

    if type(cat) == 'table' and cat.isApprehension == true then
        local params = BlueK9Logic.computeApprehensionParams(prog.unlocked and prog.level or 1, Config.Apprehension)
        return {
            { label = 'Status', value = statusVal },
            { label = xpLabel, value = xpVal },
            { label = 'Apprehension Cooldown', value = params.cooldown .. 's' },
            { label = 'Trip / Slow', value = params.tripDurationMs .. 'ms / ' .. params.slowDurationMs .. 'ms' },
        }
    end

    return {
        { label = 'Status', value = statusVal },
        { label = xpLabel, value = xpVal },
        { label = 'Nose Sensitivity', value = ('%d%% threshold'):format(math.floor(prog.thresholdMult * 100 + 0.5)) },
        { label = 'Range Bonus', value = ('+%gm'):format(prog.rangeBonus) },
    }
end

local function runTrainingDrill(catId, state)
    local cat = Config.ScentCategories[catId]
    if type(cat) ~= 'table' then return end

    local startRes = lib.callback.await('blue_k9:server:startDrill', false, catId)
    if not startRes or not startRes.ok then
        ClientBridge.notify(K9Scent.reasonMessage(startRes and startRes.reason, startRes and startRes.cooldown), 'error')
        openSkillDetailMenu(catId, state)
        return
    end

    if ClientBridge.isK9Ped(PlayerPedId()) then
        K9Ped.playAction('sniff', true)
    end

    local trainCfg = Config.Progression and Config.Progression.Training or {}
    if trainCfg.UseSkillCheck then
        local difficulty = trainCfg.SkillCheckDifficulty or { 'easy', 'easy', 'medium' }
        local passed = lib.skillCheck(difficulty)
        if not passed then
            local failRes = lib.callback.await('blue_k9:server:completeDrill', false, catId, false)
            ClientBridge.notify(K9Scent.reasonMessage(failRes and failRes.reason or 'drill_failed', failRes and failRes.cooldown), 'error')
            openSkillsMenu(state)
            return
        end
    end

    local duration = tonumber(trainCfg.DrillDurationMs) or 5000
    local completed = lib.progressBar({
        duration = duration,
        label = ('Training %s scent...'):format(cat.label or catId),
        useWhileDead = false,
        canCancel = true,
        disable = {
            move = false,
            combat = true,
        },
    })

    local res = lib.callback.await('blue_k9:server:completeDrill', false, catId, completed == true)
    if not res or not res.ok then
        if not completed then
            ClientBridge.notify('Training drill cancelled.', 'inform')
        else
            ClientBridge.notify(K9Scent.reasonMessage(res and res.reason, res and res.cooldown), 'error')
        end
        openSkillsMenu(state)
        return
    end

    K9Scent.setSkillProfile(res.skills, res.skillData)
    state = state or {}
    state.skills = res.skills
    state.skillData = res.skillData

    local newProg = BlueK9Logic.getSkillProgress(res.skillData and res.skillData[catId], Config.Progression)
    local catLabel = cat.label or catId
    if res.unlockedNow then
        ClientBridge.notify(('Skill Unlocked! %s — Lv.1 %s'):format(catLabel, newProg.rankLabel), 'success')
    elseif res.leveledUp then
        ClientBridge.notify(('K9 Rank Up! %s reached Lv.%d %s!'):format(catLabel, newProg.level, newProg.rankLabel), 'success')
    elseif not newProg.unlocked then
        ClientBridge.notify(('+%d XP toward unlocking %s (%d/%d XP)'):format(res.xpGain or 0, catLabel, newProg.unlockXp, newProg.unlockRequired), 'success')
    elseif newProg.nextXp then
        ClientBridge.notify(('+%d XP in %s (%d/%d XP)'):format(res.xpGain or 0, catLabel, newProg.xp, newProg.nextXp), 'success')
    else
        ClientBridge.notify(('+%d XP in %s'):format(res.xpGain or 0, catLabel), 'success')
    end

    openSkillsMenu(state)
end

openSkillDetailMenu = function(catId, state)
    local cat = Config.ScentCategories[catId]
    if type(cat) ~= 'table' then return end

    local skills = (state and state.skills) or K9Scent.getOwnedSkills()
    local skillData = (state and state.skillData) or K9Scent.getSkillData()
    local prog = BlueK9Logic.getSkillProgress(skillData[catId], Config.Progression)
    local canDrill, canLearn, slotsFull = canRunDrillOnSkill(prog, #skills)
    local trainCfg = Config.Progression and Config.Progression.Training or {}
    local maxDrill = tonumber(trainCfg.MaxDrillLevel)
    local progEnabled = Config.Progression and Config.Progression.Enabled ~= false

    local options = {
        {
            title = prog.unlocked
                and (progEnabled and ('Rank: Lv.%d %s'):format(prog.level, prog.rankLabel) or 'Status: Trained')
                or ('Status: Untrained (%d/%d XP)'):format(prog.unlockXp, prog.unlockRequired),
            description = cat.description or 'K9 scent specialty.',
            icon = cat.icon or 'fas fa-paw',
            progress = prog.progressPct,
            colorScheme = (not prog.unlocked and prog.progressPct == 0) and 'gray' or (cat.colorScheme or 'blue'),
            metadata = buildSkillMetadata(prog, cat),
            readOnly = true,
        },
    }

    if canDrill then
        local xpGain = tonumber(trainCfg.XpPerDrill) or 25
        options[#options + 1] = {
            title = 'Run Scent Training Drill',
            description = prog.unlocked
                and ('Practice this scent (+%d XP toward next rank)'):format(xpGain)
                or ('Train this scent (+%d XP toward unlocking Lv.1)'):format(xpGain),
            icon = 'fas fa-dumbbell',
            iconColor = '#4ade80',
            onSelect = function()
                runTrainingDrill(catId, state)
            end,
        }
    else
        local blockedDesc
        if prog.unlocked then
            if not progEnabled then
                blockedDesc = 'Skill XP progression is disabled.'
            elseif prog.level >= prog.maxLevel then
                blockedDesc = 'This skill is already at Master rank.'
            elseif maxDrill ~= nil and prog.level >= maxDrill then
                blockedDesc = 'Max drill rank reached — earn Field XP in Scent Mode to rank up further.'
            end
        else
            if not canLearn then
                blockedDesc = (Config.Skills.Mode == 'self')
                    and 'Unlock this skill via Choose K9 Specialties in /k9.'
                    or 'Supervisor certification required (/k9cert).'
            elseif slotsFull then
                blockedDesc = 'Skill slots full — forget another skill first to learn this scent.'
            end
        end
        if blockedDesc then
            options[#options + 1] = {
                title = 'Training Drill Unavailable',
                description = blockedDesc,
                icon = 'fas fa-circle-info',
                disabled = true,
            }
        end
    end

    if prog.unlocked and Config.Skills.AllowFocusFilter then
        local filter = K9Scent.getFocusFilter()
        local enabled = filter[catId] ~= false
        options[#options + 1] = {
            title = enabled and 'Mute in Scent Mode' or 'Unmute in Scent Mode',
            description = enabled
                and 'Currently active in Scent Mode — click to temporarily hide this scent'
                or 'Currently muted — click to show this scent in Scent Mode again',
            icon = enabled and 'fas fa-eye-slash' or 'fas fa-eye',
            iconColor = enabled and '#f59e0b' or '#4ade80',
            onSelect = function()
                K9Scent.setFocusSkill(catId, not enabled)
                ClientBridge.notify(('%s %s in Scent Mode.'):format(cat.label or catId, enabled and 'muted' or 'unmuted'), 'inform')
                openSkillDetailMenu(catId, state)
            end,
        }
    end

    if prog.unlocked and Config.Skills.AllowForgetSkill then
        options[#options + 1] = {
            title = 'Forget / Unlearn Skill',
            description = 'Remove this trained skill & reset its XP to free up a slot',
            icon = 'fas fa-trash',
            iconColor = '#ef4444',
            onSelect = function()
                local confirm = lib.alertDialog({
                    header = 'Forget K9 Skill',
                    content = ('Unlearn %s and reset all XP for this scent? This frees up a skill slot.'):format(cat.label or catId),
                    centered = true,
                    cancel = true,
                })
                if confirm ~= 'confirm' then
                    openSkillDetailMenu(catId, state)
                    return
                end
                local res = lib.callback.await('blue_k9:server:forgetSkill', false, catId)
                if res and res.ok then
                    K9Scent.setSkillProfile(res.skills, res.skillData)
                    state = state or {}
                    state.skills = res.skills
                    state.skillData = res.skillData
                    ClientBridge.notify(('Unlearned %s.'):format(cat.label or catId), 'inform')
                    openSkillsMenu(state)
                else
                    ClientBridge.notify(K9Scent.reasonMessage(res and res.reason, res and res.cooldown), 'error')
                end
            end,
        }
    end

    lib.registerContext({
        id = 'blue_k9_skill_detail',
        title = cat.label or catId,
        menu = 'blue_k9_skills',
        options = options,
    })
    lib.showContext('blue_k9_skill_detail')
end

openSkillsMenu = function(state)
    local skills = (state and state.skills) or K9Scent.getOwnedSkills()
    local skillData = (state and state.skillData) or K9Scent.getSkillData()
    local filter = K9Scent.getFocusFilter()
    local maxSkills = tonumber(Config.Skills.MaxSkills) or 0
    local unlockedCount = #skills
    local progEnabled = Config.Progression and Config.Progression.Enabled ~= false
    local trainCfg = Config.Progression and Config.Progression.Training or {}
    local maxDrill = tonumber(trainCfg.MaxDrillLevel)
    local slotText = maxSkills > 0 and ('%d / %d'):format(unlockedCount, maxSkills) or ('%d (Unlimited)'):format(unlockedCount)

    local options = {
        {
            title = ('K9 Skill Slots: %s'):format(slotText),
            description = progEnabled
                and 'Run training drills to learn scents & earn Field XP in Scent Mode to rank up.'
                or 'Select a category below to manage your K9 scent specialties.',
            icon = 'fas fa-shield-dog',
            readOnly = true,
        },
    }

    local ids = BlueK9Logic.listEnabledCategories(Config.ScentCategories)
    for i = 1, #ids do
        local catId = ids[i]
        local cat = Config.ScentCategories[catId]
        local prog = BlueK9Logic.getSkillProgress(skillData[catId], Config.Progression)
        local canDrill, canLearn, slotsFull = canRunDrillOnSkill(prog, unlockedCount)
        local catLabel = cat.label or catId

        local title
        if prog.unlocked then
            title = progEnabled
                and ('%s — Lv.%d %s'):format(catLabel, prog.level, prog.rankLabel)
                or ('%s — Trained'):format(catLabel)
        else
            title = ('%s — Untrained (%d/%d XP)'):format(catLabel, prog.unlockXp, prog.unlockRequired)
        end

        local desc
        if prog.unlocked then
            if not progEnabled then
                desc = 'Trained — click for options'
            elseif prog.level >= prog.maxLevel then
                desc = 'Mastered'
            elseif maxDrill ~= nil and prog.level >= maxDrill then
                desc = 'Max drill rank — earn Field XP in Scent Mode'
            elseif canDrill then
                desc = 'Click to run training drill'
            else
                desc = 'Click for skill options'
            end
            if Config.Skills.AllowFocusFilter and filter[catId] == false then
                desc = desc .. ' [Muted]'
            end
        else
            if not canLearn then
                desc = (Config.Skills.Mode == 'self')
                    and 'Unlock via Choose K9 Specialties'
                    or 'Supervisor certification required (/k9cert)'
            elseif slotsFull then
                desc = 'Slots full — forget a skill to learn'
            else
                desc = 'Click to run training drill'
            end
        end

        options[#options + 1] = {
            title = title,
            description = desc,
            icon = cat.icon or 'fas fa-paw',
            progress = prog.progressPct,
            colorScheme = (not prog.unlocked and prog.progressPct == 0) and 'gray' or (cat.colorScheme or 'blue'),
            metadata = buildSkillMetadata(prog, cat),
            onSelect = function()
                openSkillDetailMenu(catId, state)
            end,
        }
    end

    lib.registerContext({
        id = 'blue_k9_skills',
        title = 'K9 Skills & Training',
        menu = 'blue_k9_main',
        options = options,
    })
    lib.showContext('blue_k9_skills')
end

local function openFocusMenu()
    local skills = K9Scent.getOwnedSkills()
    local filter = K9Scent.getFocusFilter()
    local options = {}

    for i = 1, #skills do
        local id = skills[i]
        local cat = Config.ScentCategories[id]
        local enabled = filter[id] ~= false
        options[#options + 1] = {
            title = cat and cat.label or id,
            description = enabled and 'Active in Scent Mode (click to mute)' or 'Muted (click to enable)',
            icon = cat and cat.icon or 'fas fa-paw',
            iconColor = enabled and '#4ade80' or '#94a3b8',
            onSelect = function()
                K9Scent.setFocusSkill(id, not enabled)
                openFocusMenu()
            end,
        }
    end

    lib.registerContext({
        id = 'blue_k9_focus',
        title = 'Filter Active Scents',
        menu = 'blue_k9_main',
        options = options,
    })
    lib.showContext('blue_k9_focus')
end

local function openK9PedMenu(state)
    local inForm = K9Ped.isInForm()
    local options = {
        {
            title = inForm and 'Exit K9 Form (Restore Human)' or 'Enter K9 Form',
            description = inForm and 'Switch back to your officer appearance' or 'Transform into your police K9 ped',
            icon = 'fas fa-dog',
            onSelect = function()
                K9Ped.toggle(state.breed)
            end,
        },
        {
            title = 'Sniff (Action)',
            icon = 'fas fa-wind',
            onSelect = function() K9Ped.playAction('sniff') end,
        },
        {
            title = 'Bark / Alert (Action)',
            description = 'Signal a positive hit to your handler',
            icon = 'fas fa-volume-high',
            onSelect = function() K9Ped.playAction('bark') end,
        },
        {
            title = 'Sit (Toggle)',
            icon = 'fas fa-paw',
            onSelect = function() K9Ped.playAction('sit') end,
        },
        {
            title = 'Lay Down (Toggle)',
            icon = 'fas fa-bed',
            onSelect = function() K9Ped.playAction('lay') end,
        },
        {
            title = 'Enter / Exit Nearest Vehicle',
            icon = 'fas fa-car-side',
            onSelect = function() K9Ped.toggleVehicle() end,
        },
    }

    local breeds = Config.K9Ped.Breeds or {}
    for i = 1, #breeds do
        local b = breeds[i]
        if not b.optional or (b.model and IsModelInCdimage(joaat(b.model))) then
            options[#options + 1] = {
                title = ('Breed: %s'):format(b.label),
                description = (K9Ped.getCurrentBreed() == b.id and inForm) and 'Currently active' or 'Switch to this K9 breed',
                icon = 'fas fa-shield-dog',
                onSelect = function()
                    K9Ped.enter(b.id)
                end,
            }
        end
    end

    lib.registerContext({
        id = 'blue_k9_ped_menu',
        title = 'K9 Ped & Actions',
        menu = 'blue_k9_main',
        options = options,
    })
    lib.showContext('blue_k9_ped_menu')
end

local openSupervisorMenu

openMainMenu = function()
    local state = lib.callback.await('blue_k9:server:getState', false)
    if not state then return end

    if not state.authorized and not state.isSupervisor then
        ClientBridge.notify('You are not authorized to access the K9 Unit menu.', 'error')
        return
    end

    K9Scent.setSkillProfile(state.skills or {}, state.skillData or {})
    K9Scent.setDecoy(state.isDecoy == true)

    local options = {}

    if state.authorized then
        local active = K9Scent.isActive()
        local scentDesc
        if active then
            scentDesc = state.scentRemaining and state.scentRemaining > 0
                and ('Active (%ds left) — click to turn off'):format(state.scentRemaining)
                or 'Currently active — click to turn off'
        elseif (state.cooldownRemaining or 0) > 0 then
            scentDesc = ('Cooldown: %ds remaining'):format(state.cooldownRemaining)
        else
            scentDesc = ('Skills: %s'):format(formatSkillList(state.skills))
        end

        options[#options + 1] = {
            title = active and 'Deactivate Scent Mode' or 'Activate Scent Mode',
            description = scentDesc,
            icon = 'fas fa-nose',
            iconColor = active and '#4ade80' or '#38bdf8',
            onSelect = function()
                K9Scent.toggle()
            end,
        }

        local maxSkills = tonumber(Config.Skills.MaxSkills) or 0
        local skillCount = #(state.skills or {})
        local slotSummary = maxSkills > 0
            and ('%d/%d slots'):format(skillCount, maxSkills)
            or ('%d trained'):format(skillCount)
        options[#options + 1] = {
            title = 'K9 Skills & Training',
            description = ('%s — Train scents, track XP & manage focus'):format(slotSummary),
            icon = 'fas fa-award',
            iconColor = '#f59e0b',
            onSelect = function()
                openSkillsMenu(state)
            end,
        }

        if Config.Skills.AllowFocusFilter and #(state.skills or {}) > 1 then
            options[#options + 1] = {
                title = 'Filter Active Scents',
                description = 'Temporarily mute/unmute specific certified scents',
                icon = 'fas fa-sliders',
                onSelect = openFocusMenu,
            }
        end

        local skillMode = Config.Skills.Mode or 'learn'
        if skillMode == 'self' or skillMode == 'both' then
            options[#options + 1] = {
                title = 'Choose K9 Specialties',
                description = ('Current: %s'):format(formatSkillList(state.skills)),
                icon = 'fas fa-graduation-cap',
                onSelect = function()
                    local selected = buildCategoryChecklistDialog('Select K9 Specialties', state.skills, false)
                    if not selected then return end
                    local res = lib.callback.await('blue_k9:server:setSelfSkills', false, selected)
                    if res and res.ok then
                        K9Scent.setSkillProfile(res.skills, res.skillData)
                        ClientBridge.notify(('K9 skills updated: %s'):format(formatSkillList(res.skills)), 'success')
                    else
                        ClientBridge.notify('Could not update K9 skills.', 'error')
                    end
                end,
            }
        end

        -- Human Scent Tracking controls
        if Config.Tracking.Enabled then
            local canTrack = (not Config.Tracking.RequireSkill) or BlueK9Logic.hasSkill(state.skills, 'tracking')
            if canTrack then
                local locked = K9Scent.getLockedTrack() or state.lockedTrack
                options[#options + 1] = {
                    title = 'Sniff & Lock Nearest Scent',
                    description = locked and ('Locked: %s (click to re-lock)'):format(locked.label) or 'Lock onto nearest suspect or ground trail',
                    icon = 'fas fa-shoe-prints',
                    onSelect = function()
                        K9Scent.lockTrack({ kind = 'nearest' })
                    end,
                }
                options[#options + 1] = {
                    title = 'Sniff Nearest Vehicle Driver Scent',
                    description = 'Pick up the last driver\'s scent from a nearby vehicle',
                    icon = 'fas fa-car',
                    onSelect = function()
                        local veh = lib.getClosestVehicle(GetEntityCoords(PlayerPedId()), Config.Tracking.LockDistance or 8.0, false)
                        if not veh or veh == 0 then
                            ClientBridge.notify('No vehicle nearby.', 'error')
                            return
                        end
                        local netId = NetworkGetNetworkIdFromEntity(veh)
                        K9Scent.lockTrack({ kind = 'vehicle', netId = netId })
                    end,
                }
                if locked then
                    options[#options + 1] = {
                        title = 'Clear Tracking Lock',
                        description = ('Drop locked %s'):format(locked.label or 'trail'),
                        icon = 'fas fa-xmark',
                        onSelect = function()
                            K9Scent.clearTrack()
                        end,
                    }
                end
            end
        end

        if Config.Apprehension and Config.Apprehension.Enabled then
            local canApprehend = (not Config.Apprehension.RequireSkill) or BlueK9Logic.hasSkill(state.skills, 'apprehension')
            if canApprehend then
                options[#options + 1] = {
                    title = 'Apprehension / Leg-Latch',
                    description = 'Lunge and latch onto the nearest fleeing suspect on foot',
                    icon = 'fas fa-teeth-open',
                    iconColor = '#f43f5e',
                    onSelect = function()
                        K9Scent.apprehend()
                    end,
                }
            end
        end

        if Config.TrainingDecoy and Config.TrainingDecoy.Enabled and Config.TrainingDecoy.AllowLeoDecoyToggle then
            local decoyOn = K9Scent.isDecoy()
            options[#options + 1] = {
                title = 'Training Decoy Mode',
                description = decoyOn
                    and 'Currently ON — K9s can smell your real gear & fake drugs'
                    or 'Currently OFF — click to act as a live K9 training decoy',
                icon = 'fas fa-bullseye',
                iconColor = decoyOn and '#4ade80' or '#94a3b8',
                onSelect = function()
                    K9Scent.toggleDecoy()
                end,
            }
        end

        if Config.K9Ped.Enabled then
            options[#options + 1] = {
                title = 'K9 Ped & Dog Actions',
                description = K9Ped.isInForm() and 'Currently in K9 form' or 'Switch to K9 dog ped, bark, sit, vehicle entry',
                icon = 'fas fa-dog',
                onSelect = function()
                    openK9PedMenu(state)
                end,
            }
        end
    end

    if state.isSupervisor then
        options[#options + 1] = {
            title = 'Supervisor: Certify K9 Officers',
            description = 'Assign or revoke scent skills for K9 officers',
            icon = 'fas fa-certificate',
            iconColor = '#f5c630',
            onSelect = openSupervisorMenu,
        }
    end

    lib.registerContext({
        id = 'blue_k9_main',
        title = 'Police K9 Unit',
        options = options,
    })
    lib.showContext('blue_k9_main')
end

-- =============================================================================
-- Supervisor Certification Menu (/k9cert)
-- =============================================================================

local function editOfficerCertification(target)
    local selected, notes, grantLevel = buildCategoryChecklistDialog(
        ('Certify %s'):format(target.name or target.identifier),
        target.skills,
        true,
        target.notes,
        true
    )
    if not selected then return end

    local res = lib.callback.await('blue_k9:server:certifyProfile', false, {
        identifier = target.identifier,
        characterName = target.name or target.identifier,
        skills = selected,
        notes = notes,
        grantLevel = grantLevel,
    })

    if res and res.ok then
        ClientBridge.notify(('Certified %s: %s'):format(target.name or target.identifier, formatSkillList(res.profile.skills)), 'success')
    else
        ClientBridge.notify('Failed to save K9 certification.', 'error')
    end
end

openSupervisorMenu = function()
    local overview = lib.callback.await('blue_k9:server:supervisorOverview', false)
    if not overview or not overview.ok then
        ClientBridge.notify('You do not have supervisor permission to certify K9s.', 'error')
        return
    end

    local options = {
        {
            title = 'Certify Online Player',
            description = ('%d player(s) online'):format(#(overview.online or {})),
            icon = 'fas fa-users',
            onSelect = function()
                local onlineOpts = {}
                for i = 1, #(overview.online or {}) do
                    local p = overview.online[i]
                    onlineOpts[#onlineOpts + 1] = {
                        title = ('[%d] %s%s'):format(p.src, p.name, p.authorized and ' (LEO)' or ''),
                        description = ('Skills: %s'):format(formatSkillList(p.skills)),
                        icon = 'fas fa-user-shield',
                        onSelect = function()
                            editOfficerCertification(p)
                        end,
                    }
                end
                lib.registerContext({
                    id = 'blue_k9_cert_online',
                    title = 'Certify Online Officer',
                    menu = 'blue_k9_cert',
                    options = onlineOpts,
                })
                lib.showContext('blue_k9_cert_online')
            end,
        },
        {
            title = 'Certify by CitizenID / Identifier',
            description = 'Certify an offline officer directly by identifier',
            icon = 'fas fa-id-card',
            onSelect = function()
                local idInput = lib.inputDialog('Certify Offline Officer', {
                    { type = 'input', label = 'CitizenID / Identifier', required = true },
                    { type = 'input', label = 'Officer Name (optional)' },
                })
                if not idInput or not idInput[1] or idInput[1] == '' then return end
                editOfficerCertification({
                    identifier = idInput[1],
                    name = (idInput[2] and idInput[2] ~= '') and idInput[2] or idInput[1],
                    skills = {},
                })
            end,
        },
    }

    local profiles = overview.profiles or {}
    for i = 1, #profiles do
        local prof = profiles[i]
        options[#options + 1] = {
            title = prof.characterName or prof.identifier,
            description = ('Skills: %s%s'):format(
                formatSkillList(prof.skills),
                (prof.notes and prof.notes ~= '') and (' | ' .. prof.notes) or ''
            ),
            metadata = {
                { label = 'Identifier', value = prof.identifier },
                { label = 'Updated By', value = prof.updatedBy or 'Unknown' },
            },
            icon = 'fas fa-certificate',
            onSelect = function()
                lib.registerContext({
                    id = 'blue_k9_cert_entry',
                    title = prof.characterName or prof.identifier,
                    menu = 'blue_k9_cert',
                    options = {
                        {
                            title = 'Edit Scent Certifications',
                            icon = 'fas fa-pen',
                            onSelect = function()
                                editOfficerCertification({
                                    identifier = prof.identifier,
                                    name = prof.characterName,
                                    skills = prof.skills,
                                    notes = prof.notes,
                                })
                            end,
                        },
                        {
                            title = 'Revoke / Delete Profile',
                            icon = 'fas fa-trash',
                            iconColor = '#ef4444',
                            onSelect = function()
                                local confirm = lib.alertDialog({
                                    header = 'Revoke K9 Certification',
                                    content = ('Remove all saved K9 skills for %s?'):format(prof.characterName or prof.identifier),
                                    centered = true,
                                    cancel = true,
                                })
                                if confirm == 'confirm' then
                                    lib.callback.await('blue_k9:server:deleteProfile', false, prof.identifier)
                                    ClientBridge.notify('K9 profile removed.', 'inform')
                                    openSupervisorMenu()
                                end
                            end,
                        },
                    },
                })
                lib.showContext('blue_k9_cert_entry')
            end,
        }
    end

    lib.registerContext({
        id = 'blue_k9_cert',
        title = 'K9 Skill Certifications',
        options = options,
    })
    lib.showContext('blue_k9_cert')
end

-- =============================================================================
-- Commands, Keybinds & Optional ox_target Integration
-- =============================================================================

if Config.Commands.Menu and Config.Commands.Menu ~= '' then
    RegisterCommand(Config.Commands.Menu, function()
        openMainMenu()
    end, false)
end

if Config.Commands.Certify and Config.Commands.Certify ~= '' then
    RegisterCommand(Config.Commands.Certify, function()
        openSupervisorMenu()
    end, false)
end

ClientBridge.registerKeybind('menu', 'K9: Open K9 Unit Menu', Config.Keybinds.Menu, function()
    openMainMenu()
end)

-- Optional ox_target options for locking onto a suspect or vehicle driver's scent
CreateThread(function()
    if not Config.Tracking.Enabled or not Config.Tracking.UseOxTarget then return end
    if GetResourceState('ox_target') ~= 'started' then return end

    local function canTargetTrack()
        if Config.ScentMode.RequireK9Ped and not ClientBridge.isK9Ped(PlayerPedId()) then
            return false
        end
        if Config.Tracking.RequireSkill and not BlueK9Logic.hasSkill(K9Scent.getOwnedSkills(), 'tracking') then
            return false
        end
        return true
    end

    exports.ox_target:addGlobalPlayer({
        {
            name = 'blue_k9:lock_player_scent',
            label = 'K9: Lock Onto Scent',
            icon = 'fas fa-paw',
            distance = Config.Tracking.LockDistance or 8.0,
            canInteract = canTargetTrack,
            onSelect = function(data)
                if not data or not data.entity then return end
                local idx = NetworkGetPlayerIndexFromPed(data.entity)
                if idx == -1 then return end
                K9Scent.lockTrack({ kind = 'player', targetSrc = GetPlayerServerId(idx) })
            end,
        },
    })

    exports.ox_target:addGlobalVehicle({
        {
            name = 'blue_k9:lock_vehicle_scent',
            label = 'K9: Sniff Driver Scent',
            icon = 'fas fa-paw',
            distance = Config.Tracking.LockDistance or 8.0,
            canInteract = canTargetTrack,
            onSelect = function(data)
                if not data or not data.entity then return end
                local netId = NetworkGetNetworkIdFromEntity(data.entity)
                if not netId or netId == 0 then return end
                K9Scent.lockTrack({ kind = 'vehicle', netId = netId })
            end,
        },
    })
end)

-- Preload owned skills once player spawns so ox_target canInteract checks work immediately
CreateThread(function()
    Wait(2500)
    local state = lib.callback.await('blue_k9:server:getState', false)
    if state then
        if type(state.skills) == 'table' then
            K9Scent.setSkillProfile(state.skills, state.skillData)
        end
        K9Scent.setDecoy(state.isDecoy == true)
    end
end)
