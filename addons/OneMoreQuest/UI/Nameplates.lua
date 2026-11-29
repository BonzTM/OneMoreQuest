local _, ns = ...
local CreateFrame = ns.CreateFrame -- (Core: frames made inside an open gamepad window)

-- A creature your quests still need shows it on its nameplate: what each quest wants of it (a kill, an item it drops),
-- with the counts and drop chances, drawn by NameplateParts in the look the player chose. Worked out from the quests
-- in the log, as its tooltip is (UnitTooltip), and again whenever the log changes. Which plates show it (every one,
-- your target and the one under the mouse, or your target alone) and what they show in a fight are the player's too.
local Nameplates = {}
ns.Nameplates = Nameplates

local ask = ns.NameplateAnchors.ask -- (a protected call: a nameplate unit's answers may be secret in a fight)
local MAX_WANTS_LIMIT = 6 -- the most a plate may be set to show
local MOUSE_LOOK_SECONDS = 0.1 -- how often to look whether the mouse left the creature it was over

local wantsByNpcId = {} -- [npcId] = NameplateWant[] or false: worked out once until the log changes
local wantKey = "guide" -- what the spoiler choices let show when they were worked out (Spoilers.getKey): a creature's
-- first kill, under "after the first kill", gives its kind a want from then on
local isFighting = false -- between PLAYER_REGEN_DISABLED and PLAYER_REGEN_ENABLED

---@class NameplateWant
---@field kind "kill"|"loot"
---@field questId number
---@field label string What it is: the creature, or the item it drops
---@field fulfilled number
---@field required number
---@field chance number? The item's drop chance, where the spoiler choices let it be told
---@field isDone boolean

---@return NameplateWant[] wants What the quests of the log want of a creature, the ones still to do first, each kind in
---the log's order
local function composeWants(npcId)
    local open, done = {}, {}
    for _, quest in ipairs(ns.UnitTooltip.compose(npcId)) do
        for _, line in ipairs(quest.lines) do
            local list = line.isDone and done or open
            list[#list + 1] = {
                kind = line.kind,
                questId = quest.questId,
                label = line.label,
                fulfilled = line.fulfilled,
                required = line.required,
                chance = line.chance,
                isDone = line.isDone,
            }
        end
    end
    for _, want in ipairs(done) do
        open[#open + 1] = want
    end
    return open
end

---@return NameplateWant[]? wants What the quests of the log want of a creature; nil when none wants anything of it, or
---the spoiler choices hold back which creatures quests need (UnitTooltip.compose leaves those out)
function Nameplates.getWants(npcId)
    if not npcId then
        return nil
    end
    local key = ns.Spoilers.getKey() -- (one call and a compare: the same "guide" while nothing is held back)
    if key ~= wantKey then
        wantsByNpcId, wantKey = {}, key
    end
    if wantsByNpcId[npcId] == nil then
        local wants = composeWants(npcId)
        wantsByNpcId[npcId] = #wants > 0 and not wants[1].isDone and wants or false
    end
    return wantsByNpcId[npcId] or nil
end

---@return string? kind "kill" when the creature counts as a kill still wanted, else "loot" when it drops an item
---still wanted (a kill wins: it is what the player does to the creature either way); nil when none is wanted
---@return number? questId The quest that wants it
function Nameplates.getKind(npcId)
    local found
    for _, want in ipairs(Nameplates.getWants(npcId) or {}) do
        if not want.isDone and (not found or (want.kind == "kill" and found.kind ~= "kill")) then
            found = want
        end
    end
    if not found then
        return nil
    end
    return found.kind, found.questId
end

---@return table? plate The nameplate of a unit, when the game lets addons draw on it (not a friendly plate in a
---dungeon, which the game keeps to itself)
local function getPlate(unit)
    local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then
        return nil
    end
    return plate
end

local function isUnit(unit, other)
    return UnitIsUnit(unit, other)
end

---@return boolean isTarget The unit is the player's target (asked in a protected call: a nameplate unit's answers may be
---secret in a fight)
local function isTarget(unit)
    return UnitIsUnit ~= nil and ask(isUnit, unit, "target") == true
end

---@return boolean isShown The player's choice of plates shows this one: every plate, your target and the one under the
---mouse, or your target alone
local function isPlateChosen(unit)
    local scope = ns.settings.nameplateScope
    if scope ~= "target" and scope ~= "mouse" then
        return true
    end
    if isTarget(unit) then
        return true
    end
    return scope == "mouse" and UnitIsUnit ~= nil and ask(isUnit, unit, "mouseover") == true
end

-- What the plates show, as the settings and the moment say: one table, filled again for each plate
---@class NameplateOptions
local options = {}

---@return NameplateOptions options
local function composeOptions(unit)
    local settings = ns.settings
    local isLines = settings.nameplateLook ~= "icons"
    options.look = isLines and "lines" or "icons"
    options.side = isLines and settings.nameplateLineSide or settings.nameplateIconSide
    local size = math.max(0.5, math.min(2, tonumber(settings.nameplateIconScale) or 1))
    options.scale = size * ns.NameplateParts.BASE_SCALE
    options.max = math.max(1, math.min(MAX_WANTS_LIMIT, math.floor(tonumber(settings.nameplateMaxWants) or 3)))
    options.isDetailed = not isFighting or settings.shouldShowNameplateDetailsInFight == true
    options.isCountShown = settings.shouldShowNameplateCounts == true
    options.isChanceShown = settings.shouldShowNameplateChances == true
    options.areNamesShown = isLines and settings.shouldShowNameplateNames == true
    options.isColored = settings.shouldColorNameplateQuests == true
    options.isDoneShown = settings.shouldShowNameplateDone == true
    return options
end

---@return NameplateWant[]? wants What this unit's plate shows: nil while the plates are off, the unit is not a creature
---a quest wants (or is dead), or the player's choice of plates leaves this one out
local function getShownWants(unit)
    if not ns.settings.shouldShowNameplateIcons or not UnitGUID or (UnitIsDead and UnitIsDead(unit)) then
        return nil
    end
    if not isPlateChosen(unit) then
        return nil
    end
    return Nameplates.getWants(ns.UnitTooltip.getNpcId(UnitGUID(unit)))
end

---Draws a plate again on the next frame. A plate just given its unit is laid out by the game in the same moment (its
---bar sized, its level and its elite or rare ornament shown), in an order no addon has a say in: it is drawn at once,
---by what is there, and once more when everything is.
local function drawLater(unit)
    if not (C_Timer and C_Timer.After) then
        return
    end
    C_Timer.After(0, function()
        Nameplates.update(unit)
    end)
end

---Shows or hides one unit's plate's parts.
---@param isNewPlate boolean? The plate was just given this unit (NAME_PLATE_UNIT_ADDED)
function Nameplates.update(unit, isNewPlate)
    local plate = getPlate(unit)
    if not plate then
        return
    end
    local wants = getShownWants(unit)
    if not wants then
        ns.NameplateParts.hide(plate)
        return
    end
    ns.NameplateParts.draw(plate, unit, wants, composeOptions(unit))
    if isNewPlate then
        drawLater(unit)
    end
end

---@return string? unit A plate's unit
local function getPlateUnit(plate)
    return plate.namePlateUnitToken or plate.unitToken or (type(plate.UnitFrame) == "table" and plate.UnitFrame.unit)
end

---Every plate on screen drawn again, what each creature is wanted for kept (the target changed, a fight began).
function Nameplates.redraw()
    for _, plate in ipairs(C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates() or {}) do
        local unit = getPlateUnit(plate)
        if unit then
            Nameplates.update(unit)
        else
            ns.NameplateParts.hide(plate)
        end
    end
end

---Every plate on screen again: the log changed, or the settings did.
function Nameplates.refresh()
    wantsByNpcId = {}
    Nameplates.redraw()
end

-- While plates show for your target and the creature under the mouse, a plate shown for the mouse goes once the mouse
-- leaves it: the game says when the mouse comes onto a creature, never when it leaves, so a small watcher looks
local mouseWatcher
local function watchMouseLeaving()
    if not mouseWatcher then
        mouseWatcher = CreateFrame("Frame")
        mouseWatcher.elapsed = 0
    end
    mouseWatcher.elapsed = 0
    mouseWatcher:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < MOUSE_LOOK_SECONDS then
            return
        end
        self.elapsed = 0
        if not (UnitExists and UnitExists("mouseover")) then
            self:SetScript("OnUpdate", nil)
            Nameplates.redraw()
        end
    end)
end

local function handleMouseover()
    if ns.settings.nameplateScope == "mouse" then
        Nameplates.redraw()
        watchMouseLeaving()
    end
end

---A fight began or ended: plates without details in a fight change.
local function setFighting(isNow)
    isFighting = isNow
    if not ns.settings.shouldShowNameplateDetailsInFight then
        Nameplates.redraw()
    end
end

local function handleRemoved(unit)
    local plate = getPlate(unit)
    if plate then
        ns.NameplateParts.hide(plate)
    end
end

ns.registerModule({
    name = "Nameplates",
    events = {
        NAME_PLATE_UNIT_ADDED = function(unit)
            Nameplates.update(unit, true)
        end,
        NAME_PLATE_UNIT_REMOVED = handleRemoved,
        -- (an elite's ornament or a raid mark shown or taken off: the parts make way, or close the gap)
        UNIT_CLASSIFICATION_CHANGED = function(unit)
            if type(unit) == "string" and unit:find("^nameplate") then
                Nameplates.update(unit)
            end
        end,
        RAID_TARGET_UPDATE = Nameplates.redraw,
        -- Your target's plate names what each line is, and may be the only one shown
        PLAYER_TARGET_CHANGED = Nameplates.redraw,
        UPDATE_MOUSEOVER_UNIT = handleMouseover,
        PLAYER_REGEN_DISABLED = function()
            setFighting(true)
        end,
        PLAYER_REGEN_ENABLED = function()
            setFighting(false)
        end,
    },
    -- Once the log has really changed (the game sends QUEST_LOG_UPDATE many times a second, mostly for nothing),
    -- with the rest's redraw: the plates follow
    refresh = Nameplates.refresh,
})
