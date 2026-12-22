local addonName, ns = ...

-- The chosen stats and how they combine, shared by every auction list, and the Stats button that sets them
ns.Filter = {}

-- Fixed on the grid, narrow enough to fit Blizzard's search bar and keep the reset X clear of Auctionator's right edge.
local DROPDOWN_WIDTH = 72
-- Between Stats and Blizzard's Filter button
local GAP = 8
local DROPDOWN_LABEL = "Stats"
local TIP_TEXT = "Pick item stats here to fade out gear without them."

-- How the chosen stats combine, the radios at the top of the menu
local LOGIC = {
    { label = "Match All", logic = "AND", help = "Gear fades unless it has every stat you tick." },
    { label = "Match Any", logic = "OR", help = "Gear fades unless it has at least one stat you tick." },
    { label = "Match at Least", logic = "MIN", help = "Gear fades unless it has at least this many of the stats you tick." },
}
local DEFAULT_MIN_MATCH = 2
-- Native WowStyle2IconButtonTemplate size (Blizzard_Menu/MenuTemplates.xml:57)
local STEPPER_WIDTH, STEPPER_HEIGHT = 26, 25
local STEPPER_COUNT_WIDTH = 24

-- The stats on offer in the character sheet's categories; each key is one ns.ItemStats reads
local CATEGORIES = {
    { STAT_CATEGORY_ATTRIBUTES, { "strength", "agility", "stamina", "intellect", "spirit" } },
    { STAT_CATEGORY_ATTACK, { "attackpower", "rangedattackpower", "hit", "crit" } },
    { STAT_CATEGORY_SPELL, { "spellpower", "healing", "spellpenetration", "mp5",
        "arcanedamage", "firedamage", "frostdamage", "holydamage", "naturedamage", "shadowdamage" } },
    { STAT_CATEGORY_DEFENSE, { "defense", "dodge", "parry", "block", "blockvalue", "bonusarmor", "hp5" } },
    { STAT_CATEGORY_RESISTANCE, { "arcaneresistance", "fireresistance", "frostresistance", "natureresistance", "shadowresistance" } },
}

-- Labels use the client's own stat names so they match item tooltips in every locale.
local LABELS = {
    strength = SPELL_STAT1_NAME,
    agility = SPELL_STAT2_NAME,
    stamina = SPELL_STAT3_NAME,
    intellect = SPELL_STAT4_NAME,
    spirit = SPELL_STAT5_NAME,
    attackpower = ITEM_MOD_ATTACK_POWER_SHORT,
    rangedattackpower = ITEM_MOD_RANGED_ATTACK_POWER_SHORT,
    hit = ITEM_MOD_HIT_RATING_SHORT,
    crit = ITEM_MOD_CRIT_RATING_SHORT,
    spellpower = ITEM_MOD_SPELL_POWER_SHORT,
    healing = ITEM_MOD_SPELL_HEALING_DONE_SHORT,
    spellpenetration = ITEM_MOD_SPELL_PENETRATION_SHORT,
    mp5 = ITEM_MOD_MANA_REGENERATION_SHORT,
    arcanedamage = ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT,
    firedamage = ITEM_MOD_FIRE_DAMAGE_DONE_SHORT,
    frostdamage = ITEM_MOD_FROST_DAMAGE_DONE_SHORT,
    holydamage = ITEM_MOD_HOLY_DAMAGE_DONE_SHORT,
    naturedamage = ITEM_MOD_NATURE_DAMAGE_DONE_SHORT,
    shadowdamage = ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT,
    defense = ITEM_MOD_DEFENSE_SKILL_RATING_SHORT,
    dodge = ITEM_MOD_DODGE_RATING_SHORT,
    parry = ITEM_MOD_PARRY_RATING_SHORT,
    block = ITEM_MOD_BLOCK_RATING_SHORT,
    blockvalue = ITEM_MOD_BLOCK_VALUE_SHORT,
    bonusarmor = ITEM_MOD_EXTRA_ARMOR_SHORT,
    hp5 = ITEM_MOD_HEALTH_REGEN_SHORT,
    arcaneresistance = RESISTANCE6_NAME,
    fireresistance = RESISTANCE2_NAME,
    frostresistance = RESISTANCE4_NAME,
    natureresistance = RESISTANCE3_NAME,
    shadowresistance = RESISTANCE5_NAME,
}

local MAX_MIN_MATCH = 0
for _ in pairs(LABELS) do MAX_MIN_MATCH = MAX_MIN_MATCH + 1 end

-- Bumps on every change, so the lists know when to filter again
ns.Filter.version = 0

local dropdowns = {}
-- Each Stats button's ShowTip, for /asf intro
local showTips = {}

-- Account-wide { stats = { strength = true, ... }, logic = "AND" or "OR", tipSeen = true once the tip is done } in
-- ns.db from ADDON_LOADED on. An absent table marks the account's first run, for the welcome line. A saved stat the
-- menu no longer offers is dropped
EventUtil.ContinueOnAddOnLoaded(addonName, function()
    ns.firstRun = type(AuctionStatFilterDB) ~= "table"
    if ns.firstRun then AuctionStatFilterDB = {} end
    local db = AuctionStatFilterDB
    if type(db.stats) ~= "table" then db.stats = {} end
    if db.logic ~= "OR" and db.logic ~= "MIN" then db.logic = "AND" end
    if type(db.minMatch) ~= "number" or db.minMatch < 1 then
        db.minMatch = DEFAULT_MIN_MATCH
    else
        db.minMatch = math.min(math.floor(db.minMatch), MAX_MIN_MATCH)
    end
    for key in pairs(db.stats) do
        if not LABELS[key] then db.stats[key] = nil end
    end
    ns.db = db
end)

local function isActive()
    return next(ns.db.stats) ~= nil
end

-- The lists read the version on their next frame; the buttons update at once
local function changed()
    ns.Filter.version = ns.Filter.version + 1
    for _, dropdown in ipairs(dropdowns) do
        dropdown:ValidateResetState()
    end
end

-- Unified Hit/Crit also match spell variants; Spell Power covers every school damage; All Resistances covers every school.
local function hasStat(present, key)
    if present[key] then return true end
    if key == "hit" then return present.spellhit ~= nil end
    if key == "crit" then return present.spellcrit ~= nil end
    if key:match("damage$") then return present.spellpower ~= nil end
    if key:match("resistance$") then return present.spellresistance ~= nil end
    return false
end

-- Whether an auction item key passes: true or false, nil while its item data loads. Only weapons and armour are
-- filtered, so consumables, trade goods and Auctionator's placeholder for a missing search term (item 1217) always pass
function ns.Filter.Matches(itemKey)
    if not isActive() or not itemKey or not itemKey.itemID then return true end
    local classID = select(6, C_Item.GetItemInfoInstant(itemKey.itemID))
    if classID ~= Enum.ItemClass.Weapon and classID ~= Enum.ItemClass.Armor then return true end

    local present = ns.ItemStats.ForItemKey(itemKey)
    if not present then return nil end

    local total, matched = 0, 0
    for key in pairs(ns.db.stats) do
        total = total + 1
        if hasStat(present, key) then matched = matched + 1 end
    end
    if ns.db.logic == "OR" then return matched >= 1 end
    if ns.db.logic == "MIN" then return matched >= math.min(ns.db.minMatch, total) end
    return matched == total
end

local function isLogic(logic) return ns.db.logic == logic end
local function setLogic(logic)
    ns.db.logic = logic
    changed()
    return MenuResponse.Refresh
end

local function isChecked(key) return ns.db.stats[key] == true end
local function toggle(key)
    local stats = ns.db.stats
    stats[key] = not stats[key] or nil
    changed()
end

local function clearStats()
    wipe(ns.db.stats)
    changed()
end

-- A GameTooltip owned by the hovered frame, filled with Blizzard's GameTooltip_* line helpers. A frame whose
-- template already sets OnEnter gets HookScript instead.
local function AttachTooltip(frame, fill, anchor)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
        fill(GameTooltip, self)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Native Filter button (Blizzard_Menu/Mainline/MenuTemplates.xml:66) fixed on the grid so text changes never shift it.
local function CreateFilterDropdown(parent, width)
    local dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1FilterDropdownTemplate")
    dropdown.resizeToText = false
    dropdown:SetWidth(width)
    return dropdown
end

-- One owner for the menu callbacks, so the registry takes it instead of counting up an id of Blizzard's own
local callbackOwner = {}

-- Rebinds WowStyle2IconButtonTemplate scripts cleared by Compositor's SetToDefaults on pooled frames.
local function initStepper(stepper, enabled, onClick, helpText)
    stepper:SetScript("OnShow", stepper.OnShow)
    stepper:SetScript("OnMouseDown", stepper.OnMouseDown)
    stepper:SetScript("OnMouseUp", stepper.OnMouseUp)
    stepper:SetScript("OnEnable", stepper.OnEnable)
    stepper:SetScript("OnDisable", stepper.OnDisable)
    stepper:SetScript("OnEnter", function(self)
        self:OnEnter()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip_SetTitle(GameTooltip, "Match at Least")
        GameTooltip_AddNormalLine(GameTooltip, helpText)
        GameTooltip:Show()
    end)
    stepper:SetScript("OnLeave", function(self)
        self:OnLeave()
        GameTooltip_Hide()
    end)
    stepper:SetScript("OnClick", onClick)
    stepper:SetMotionScriptsWhileDisabled(true)
    stepper:SetEnabled(enabled)
    stepper.down = nil
    stepper.over = enabled and stepper:IsMouseOver() or nil
    stepper:OnLoad()
end

-- Attaches Blizzard's Settings stepper buttons (SharedUIPanelTemplates.xml:1519-1531) around the count.
local function attachMinMatchStepper(radio, helpText)
    radio:AddInitializer(function(button, _, menu)
        local function step(delta)
            return function()
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                ns.db.minMatch = math.max(1, math.min(MAX_MIN_MATCH, ns.db.minMatch + delta))
                ns.db.logic = "MIN"
                changed()
                menu:ReinitializeAll()
            end
        end

        local dec = button:AttachTemplate("SteppersDecrementButtonTemplate")
        dec:SetPoint("LEFT", button.fontString, "RIGHT", GAP, 0)
        initStepper(dec, ns.db.minMatch > 1, step(-1), helpText)

        local count = button:AttachFontString()
        count:SetFontObject(GameFontHighlight)
        count:SetSize(STEPPER_COUNT_WIDTH, 20)
        count:SetJustifyH("CENTER")
        count:SetPoint("LEFT", dec, "RIGHT", 0, 0)
        count:SetText(ns.db.minMatch)

        local inc = button:AttachTemplate("SteppersIncrementButtonTemplate")
        inc:SetPoint("LEFT", count, "RIGHT", 0, 0)
        initStepper(inc, ns.db.minMatch < MAX_MIN_MATCH, step(1), helpText)

        -- 16 px radio dot plus gap (Mainline/MenuVariants.lua:29-36), text width, gap, two steppers and count.
        return 16 + button.fontString:GetUnboundedStringWidth() + GAP + STEPPER_WIDTH * 2 + STEPPER_COUNT_WIDTH, STEPPER_HEIGHT
    end)
end

-- Own HelpTipTemplate frame avoids Blizzard's shared HelpTip pool, which taints later Blizzard tips.
local function AttachTip(target, text, alignment)
    local tip
    local info = {
        text = text,
        buttonStyle = HelpTip.ButtonStyle.Close,
        targetPoint = HelpTip.Point.BottomEdgeCenter,
        alignment = alignment,
        onAcknowledgeCallback = function() ns.db.tipSeen = true end,
    }
    local function ShowTip()
        if ns.db.tipSeen or (tip and tip:IsShown()) then return end
        if not tip then
            tip = CreateFrame("Frame", nil, target, "HelpTipTemplate")
            tip.width = HelpTip.width
            tip:SetWidth(tip.width)
        end
        -- Reset clears acknowledged left by an earlier close so /asf intro can show the tip again.
        tip:Reset()
        tip:Init(target, info, target)
        tip:Show()
    end
    target:HookScript("OnShow", ShowTip)
    if target:IsVisible() then ShowTip() end

    local function Retire()
        if tip and tip.info then tip:Acknowledge() else ns.db.tipSeen = true end
    end
    return ShowTip, Retire
end

-- Places the Stats filter dropdown on the given side ("LEFT" or "RIGHT") of neighbour.
function ns.Filter.CreateDropdown(parent, neighbour, side, tipAlignment, offset)
    local dropdown = CreateFilterDropdown(parent, DROPDOWN_WIDTH)
    local gap = offset or GAP
    if side == "RIGHT" then
        dropdown:SetPoint("LEFT", neighbour, "RIGHT", gap, 0)
    else
        dropdown:SetPoint("RIGHT", neighbour, "LEFT", -gap, 0)
    end
    dropdown:SetText(DROPDOWN_LABEL)
    dropdown:SetDefaultCallback(clearStats)
    dropdown:SetIsDefaultCallback(function() return not isActive() end)
    dropdown:SetupMenu(function(_, root)
        for _, option in ipairs(LOGIC) do
            local radio = root:CreateRadio(option.label, isLogic, setLogic, option.logic)
            radio:SetTooltip(function(tooltip)
                GameTooltip_SetTitle(tooltip, option.label)
                GameTooltip_AddNormalLine(tooltip, option.help)
            end)
            if option.logic == "MIN" then attachMinMatchStepper(radio, option.help) end
        end
        root:CreateDivider()
        for _, category in ipairs(CATEGORIES) do
            local submenu = root:CreateButton(category[1])
            for _, key in ipairs(category[2]) do
                -- A stat whose name the client lacks is one its items never carry
                if LABELS[key] then submenu:CreateCheckbox(LABELS[key], isChecked, toggle, key) end
            end
        end
    end)
    -- The template's OnEnter drives the button's art, so the tooltips hook in after it
    AttachTooltip(dropdown, function(tooltip)
        GameTooltip_SetTitle(tooltip, DROPDOWN_LABEL)
        GameTooltip_AddNormalLine(tooltip, "Fades out gear without the stats you tick. Items that are not gear, such "
            .. "as consumables, always stay.")
    end)
    AttachTooltip(dropdown.ResetButton, function(tooltip)
        GameTooltip_SetTitle(tooltip, CLEAR_ALL)
        GameTooltip_AddNormalLine(tooltip, "Clears every stat, so no gear fades.")
    end)
    dropdowns[#dropdowns + 1] = dropdown
    local showTip, retireTip = AttachTip(dropdown, TIP_TEXT, tipAlignment)
    showTips[dropdown] = showTip
    -- Opening the menu is using the feature
    dropdown:RegisterCallback(DropdownButtonMixin.Event.OnMenuOpen, retireTip, callbackOwner)
    return dropdown
end

-- For /asf intro once the seen flag is cleared: the tip shows now on every Stats button on screen, and on the others
-- the next time they show
function ns.Filter.ShowTips()
    for _, dropdown in ipairs(dropdowns) do
        if dropdown:IsVisible() then showTips[dropdown]() end
    end
end
