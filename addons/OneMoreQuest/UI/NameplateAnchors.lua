local _, ns = ...

-- Where a creature's quest parts stand on its nameplate (NameplateParts, NameplateLines): the frame they ride on,
-- which gives them its scale and its showing, and the parts they line up against: the health bar, the name over it,
-- and what stands outermost at each side. On the game's own plates those are its unit frame's parts, as the game lays
-- them out (Blizzard_NamePlates). A nameplate addon that draws plates of its own in the game's place (EllesmereUI,
-- which hides the game's unit frame) says where its own parts are: an integration of the kind "nameplates"
-- (Integrations.lua), asked in order, the first that answers for a plate wins; for the plates none answers, the
-- game's own as before.
-- The client lets no addon measure a nameplate's parts ("can't measure restricted regions"), another addon's plate
-- on it included: nothing here is measured, the parts are only anchored to.
local NameplateAnchors = {}
ns.NameplateAnchors = NameplateAnchors

local Integrations = ns.Integrations
local ORNAMENT_KINDS = { elite = true, worldboss = true, rare = true, rareelite = true }
local NAME_LINE_SHARE, NAME_GAP = 1.2, 2 -- a name's line height to its font's size; the room the game leaves under it

local isCreated = false -- the login settled: a nameplate addon that comes later is started at once
local isRedrawQueued = false

---@return any answer What a call answered, or nil where the game refused to tell (a nameplate unit's answers may be
---secret in a fight; the game's answer is looked up inside the protected call, so no function is made per plate)
local function ask(fn, ...)
    local isAnswered, answer = pcall(fn, ...)
    return isAnswered and answer or nil
end
NameplateAnchors.ask = ask

-- Another addon's answer --------------------------------------------------------------------------------------------

---@return boolean isRegion A widget of the game's (a frame, a texture, a text) that addons may use: not forbidden
local function isUsableRegion(value)
    if type(value) ~= "table" or type(value.GetObjectType) ~= "function" then
        return false
    end
    if type(value.IsForbidden) == "function" then
        local isFine, isForbidden = pcall(value.IsForbidden, value)
        return isFine and not isForbidden
    end
    return true
end

---@return boolean isFrame A usable region that can hold others: a frame, not a texture or a text
local function isUsableFrame(value)
    return isUsableRegion(value) and type(value.GetFrameLevel) == "function" and type(value.CreateTexture) == "function"
end

-- A nameplate addon's answer, copied: one table, filled again for each plate (asked as plates are drawn, never per
-- frame, and read at once)
local hostAnswer = {}

---Checks and copies what a nameplate addon answers for a plate: its frame, which must be a frame of the game's the
---addon may use, and the parts beside it, each kept only when it is a usable region (else the bar, else the frame).
---@return table? answer { frame, bar, name, left, right, under }; nil when it does not draw this plate
function NameplateAnchors.cleanHostAnswer(given)
    if type(given) ~= "table" or not isUsableFrame(given.frame) then
        return nil
    end
    hostAnswer.frame = given.frame
    hostAnswer.bar = isUsableRegion(given.bar) and given.bar or given.frame
    hostAnswer.name = isUsableRegion(given.name) and given.name or nil
    hostAnswer.left = isUsableRegion(given.left) and given.left or nil
    hostAnswer.right = isUsableRegion(given.right) and given.right or nil
    hostAnswer.under = isUsableRegion(given.under) and given.under or nil
    return hostAnswer
end

---Draws every plate again on the next frame, once for a burst (a nameplate addon rebuilt its plates).
local function queueRedraw()
    if isRedrawQueued or not (C_Timer and C_Timer.After) then
        return
    end
    isRedrawQueued = true
    C_Timer.After(0, function()
        isRedrawQueued = false
        ns.Nameplates.redraw()
    end)
end

---Starts the nameplate addons in play not started yet: each is given the function that asks for the plates to be
---drawn again (its plates came later than the game's, or were rebuilt).
local function startHosts()
    Integrations.startNew("nameplates", queueRedraw)
end

-- A nameplate addon is an integration of the kind "nameplates": asked for each plate drawn, in order, the first that
-- answers is where the parts go.
---@class NameplateHost
---@field getPlate fun(unit: string, nameplate: table): table? Its own plate for that unit, { frame, bar, name, left,
---right, under }; nil where it leaves the game's plate as it is
---@field start fun(redraw: fun())? Called once it is in play, with what asks for every plate to be drawn again
local Clean = Integrations.Clean
Integrations.defineKind("nameplates", {
    policy = "chain",
    label = "Nameplates",
    required = { "getPlate" },
    onChange = function()
        if isCreated then
            startHosts()
            queueRedraw()
        end
    end,
    outside = {
        getPlate = { answer = NameplateAnchors.cleanHostAnswer, isRequired = true },
        start = { answer = Clean.nothing },
    },
})

-- The game's own plate ------------------------------------------------------------------------------------------------

---@return table? frame What is drawn of a nameplate, which the game scales (nameplate size, the target's larger
---plate): its unit frame, or a nameplate addon's in its place (Plater's)
local function getUnitFrame(plate)
    -- A nameplate addon's frame while it shows (Plater keeps the game's hidden under its own)
    if type(plate.unitFrame) == "table" and plate.unitFrame.IsShown and plate.unitFrame:IsShown() then
        return plate.unitFrame
    end
    -- The game's own, shown or not yet
    if type(plate.UnitFrame) == "table" then
        return plate.UnitFrame
    end
    return nil
end

local function hasOrnament(unit)
    return ORNAMENT_KINDS[UnitClassification(unit)] == true
end

---@return boolean isOnTheRight The level stands past the bar's right end: its left side hung on the bar's right
---(TOPLEFT to TOPRIGHT, as Forever's plates do, or LEFT to RIGHT), not inside the bar's border
local function isLevelOnTheRight(levelFrame)
    local point, _, relativePoint = levelFrame:GetPoint()
    return levelFrame:IsShown()
        and type(point) == "string"
        and point:find("LEFT", 1, true) ~= nil
        and type(relativePoint) == "string"
        and relativePoint:find("RIGHT", 1, true) ~= nil
end

---@return table anchor What stands outermost at the game's plate's left. The game lines up before the bar an elite or
---rare creature's ornament, then its raid mark, then the bar.
local function getGameLeft(unitFrame, unit, bar)
    local ornament, raidMark = unitFrame.ClassificationFrame, unitFrame.RaidTargetFrame
    if ornament and unit and UnitClassification and ask(hasOrnament, unit) then
        return ornament
    end
    if raidMark and unit and GetRaidTargetIndex and ask(GetRaidTargetIndex, unit) then
        return raidMark
    end
    return bar
end

---@return table anchor What stands outermost at the game's plate's right: the level, where the game puts it past the
---bar, else the bar (with the classic look, the level's box is inside the bar's border)
local function getGameRight(unitFrame, bar)
    local levelFrame = unitFrame.PlayerLevelDiffFrame
    if levelFrame and ask(isLevelOnTheRight, levelFrame) then
        return levelFrame
    end
    return bar
end

-- Where the parts go on a plate ---------------------------------------------------------------------------------------

---@class NameplateAnchorSet
---@field frame table What the parts ride on (they take its scale, and show while it shows)
---@field bar table The health bar with its border, or the frame itself on a plate without one
---@field name table? The name over the bar
---@field unitFrame table? The game's unit frame, on the game's own plate (its sides are worked out when asked)
---@field unit string?
---@field left table? What stands outermost at the left, as a nameplate addon said
---@field right table? At the right
---@field under table? What stands under the bar right now, as a nameplate addon said (its cast bar, shown while the
---creature casts): the lines under the bar start under it
---@field isHost boolean A nameplate addon's plate
-- One table, filled again for each plate drawn
local anchors = {}

local function isShownPart(region)
    return region:IsShown()
end

-- What a nameplate addon shows under its bar only now and then (a cast bar): the plate it is on is drawn again as it
-- comes and goes, so the lines make way for it and close the gap after. Watched once a region (a plate addon keeps
-- its plates and hands them from unit to unit: the unit it is on now is noted at each drawing).
local watchedUnits = setmetatable({}, { __mode = "k" }) -- [region] = the unit of the plate it is on

local function redrawWatched(region)
    local unit = watchedUnits[region]
    if unit and ns.Nameplates then
        ns.Nameplates.update(unit)
    end
end

---@return boolean isShown The part under the bar shows now; its coming and going is watched from here on
local function watchUnder(region, unit)
    if watchedUnits[region] == nil and type(region.HookScript) == "function" then
        pcall(region.HookScript, region, "OnShow", redrawWatched)
        pcall(region.HookScript, region, "OnHide", redrawWatched)
    end
    watchedUnits[region] = unit
    return ask(isShownPart, region) == true
end

---@return boolean isFound A nameplate addon in play drew this plate, and anchors holds its parts
local function findHostPlate(plate, unit)
    for _, host in ipairs(Integrations.getActive("nameplates")) do
        local answer = Integrations.call(host, "getPlate", unit, plate)
        if type(answer) == "table" and answer.frame then
            anchors.frame, anchors.bar, anchors.name = answer.frame, answer.bar or answer.frame, answer.name
            anchors.left, anchors.right = answer.left, answer.right
            anchors.under = answer.under and watchUnder(answer.under, unit) and answer.under or nil
            anchors.unitFrame, anchors.unit, anchors.isHost = nil, unit, true
            return true
        end
    end
    return false
end

---@return NameplateAnchorSet? anchors Where a plate's parts go: on a nameplate addon's plate where one draws it, else
---on the game's own; nil for a plate with nothing to stand on
function NameplateAnchors.find(plate, unit)
    if findHostPlate(plate, unit) then
        return anchors
    end
    local unitFrame = getUnitFrame(plate)
    if not unitFrame then
        return nil
    end
    anchors.frame, anchors.unitFrame, anchors.unit, anchors.isHost = unitFrame, unitFrame, unit, false
    anchors.bar = unitFrame.HealthBarsContainer or unitFrame.healthBar or unitFrame
    anchors.name, anchors.left, anchors.right, anchors.under = unitFrame.name, nil, nil, nil
    return anchors
end

---@return table anchor What stands outermost at the plate's left (worked out only when the icons stand there)
function NameplateAnchors.getLeft(found)
    if found.unitFrame then
        return getGameLeft(found.unitFrame, found.unit, found.bar)
    end
    return found.left or found.bar
end

---@return table anchor What stands outermost at the plate's right
function NameplateAnchors.getRight(found)
    if found.unitFrame then
        return getGameRight(found.unitFrame, found.bar)
    end
    return found.right or found.bar
end

local function getFontSize(region)
    local _, size = region:GetFont()
    return size
end

---@return number height How tall the name over the bar is, with the room under it, in the plate's units; 0 without a
---name shown. The name may not be measured: its font's size may be asked, and it stands just over the bar.
function NameplateAnchors.getNameHeight(found)
    local name = found.name
    local size = name and ask(isShownPart, name) and ask(getFontSize, name)
    return type(size) == "number" and (size * NAME_LINE_SHARE + NAME_GAP) or 0
end

ns.registerModule({
    name = "NameplateAnchors",
    create = function()
        isCreated = true
        startHosts()
    end,
})
