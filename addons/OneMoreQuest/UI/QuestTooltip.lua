local _, ns = ...

-- What every quest tooltip says the same way: the experience a quest gives, at the right end of its title line, and,
-- while Shift is held, the quest's details: its money beside the experience, and under the title what it asks in one
-- sentence, each objective with its count, the standing it gives, how many quests follow it in its chain and what
-- they pay together, where it is handed in; for a quest the character is too low for, the level it needs. Without
-- Shift a grey line says Shift shows more. Used by the marks on the world map and the minimap, the spawn and area
-- tooltips, the tracker's rows and creatures' tooltips. A tooltip that shows details is filled again the moment Shift
-- goes down or up.
--
-- Nothing stands in from the left: the game's tooltip indents only the first row of a line that wraps, so indented
-- text zigzags. Several quests under one heading (a giver's) are told apart by their title lines and an empty line
-- between them. Nothing is said twice: what a quest pays is on its title line only.
local QuestTooltip = {}
ns.QuestTooltip = QuestTooltip

local TITLE_COLOR = { 1, 0.82, 0 } -- the game's NORMAL_FONT_COLOR
local EXPERIENCE_COLOR = { 0.73, 0.64, 1 }
local TEXT_COLOR = { 1, 1, 1 }
local SENTENCE_COLOR = { 0.85, 0.81, 0.66 }
local HINT_COLOR = { 0.6, 0.6, 0.6 }
local TURN_IN_COLOR = { 0.25, 1, 0.25 }
local GROUP_COLOR = { 1, 0.69, 0.38 } -- the players icon's orange
local REPUTATION_COLOR = { 0.5, 0.5, 1 } -- the game's colour for standing gained
local REPUTATION_SHOWN = 2 -- how many standings are named, the largest first, before the rest are counted
local CHAIN_FOLLOWED = 30 -- how many later quests are followed at most (a loop in the data ends there)
local CHAIN_KEPT_SECONDS = 2 -- how long a chain's sum stands (a tooltip on the minimap is filled every frame)
local MONEY_COLOR_CODE = "|cffffffff"

---@return number? experience What the quest gives this character now, or nil: none, or the character cannot gain any
function QuestTooltip.getExperience(questId)
    if not questId then
        return nil
    end
    local level = UnitLevel and UnitLevel("player") or nil
    local maxLevel = GetMaxPlayerLevel and GetMaxPlayerLevel() or nil
    if level and maxLevel and level >= maxLevel then
        return nil
    end
    -- The game's own amount, for a quest not in the log too once the game has its rewards (asked for as the lists
    -- offer it): Forever pays a quest the character has outlevelled by its own rule, not the classic one
    local experience = GetQuestLogRewardXP and GetQuestLogRewardXP(questId) or 0
    if experience <= 0 then
        -- The game has no amount yet: the database's, lowered by the classic rule for a quest the character has
        -- outlevelled
        experience = ns.Database.getQuestExperience(questId, level) or 0
    end
    return experience > 0 and experience or nil
end

---@return boolean isShown The experience a quest gives may be told: the rewards' spoiler choice is "shown" (with
---"this quest only" the game's own reward window tells what it gives, and nothing more is added)
function QuestTooltip.isExperienceShown(questId)
    return not ns.Spoilers.isActive() or ns.Spoilers.get("rewards", questId) == "shown"
end

---@return string text "2,850 XP"
function QuestTooltip.formatExperience(experience)
    -- The game's grouping of thousands (as its own texts write them), else commas
    local number = BreakUpLargeNumbers and BreakUpLargeNumbers(experience)
        or tostring(math.floor(experience)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return ns.L("%s XP", number)
end

---@return number? level The quest's level: the log's for a quest in it, else the database's; nil when unknown
local function getLevel(questId)
    local quest = ns.QuestState.isInLog(questId) and ns.QuestState.getQuest(questId)
    local level = quest and quest.level or ns.Database.getQuestField(questId, "questLevel")
    return type(level) == "number" and level > 0 and level or nil
end

---@return string text The title as the quest lists write it: "[37] Name", a group quest "[37+] Name" with the players
---icon and how many it suggests. A title given with its level already ("[37] Name") keeps that level; whatever stands
---before it (a "!" or "?" icon) stays in front.
function QuestTooltip.formatTitle(text, questId)
    local prefix, level, name = text:match("^(.-)%[(%d+)%+?%] (.+)$")
    if not level then
        prefix, name, level = "", text, getLevel(questId)
    end
    level = tonumber(level)
    local group = ns.QuestState.getGroupInfo(questId)
    if level then
        return prefix .. ns.Widgets.formatQuestTitle(level, name, group)
    end
    return prefix .. (group and (name .. "  " .. ns.Widgets.formatGroup(group)) or name)
end

local DUNGEON_TAG_IDS = { [62] = true, [81] = true, [85] = true } -- raid, dungeon, heroic

---@return string? name The dungeon or raid a dungeon quest is for ("Dungeon quest · Razorfen Downs"): the one it is
---filed under, else the one its work lies in. nil for other quests, when it is not known, or when the player's
---Spoilers keep the dungeon back (hidden, or one not entered yet)
local function getDungeonName(questId)
    if not DUNGEON_TAG_IDS[ns.QuestState.getTagId(questId)] then
        return nil
    end
    local dungeonId = ns.Location.getQuestDungeonId(questId) or ns.Location.getObjectivesDungeonId(questId)
    local dungeon = dungeonId and ns.Database.getDungeon(dungeonId)
    if not dungeon or type(dungeon.name) ~= "string" then
        return nil
    end
    local choice = ns.Spoilers and ns.Spoilers.get("dungeons", questId) or "shown"
    if choice == "hidden" or (choice == "entered" and not ns.Spoilers.hasEntered(dungeon.areaId)) then
        return nil
    end
    return dungeon.name
end

---@return boolean isShowing The details are shown: Shift is held
function QuestTooltip.isShowingDetails()
    -- (with the gamepad interface always: a pad has no Shift to hold)
    return (IsShiftKeyDown ~= nil and IsShiftKeyDown() == true) or (ns.Gamepad ~= nil and ns.Gamepad.isGamepadUI())
end

---@return boolean isShown The money a quest gives may be told: unless the rewards are hidden (Spoilers)
local function isMoneyShown(questId)
    return not ns.Spoilers.isActive() or ns.Spoilers.get("rewards", questId) ~= "hidden"
end

---@return number copper The money a quest gives, as the game tells it: for a quest not in the log too, once the game
---has its rewards (asked for at the first look, so a quest never seen says none until the game answers)
local function getMoney(questId)
    if not isMoneyShown(questId) then
        return 0
    end
    return ns.QuestState.getRewards(questId).money or 0
end

---@param experience number|false|nil
---@param money number|false|nil In copper
---@return string? text "2,850 XP · 45s" (the money in white): what a quest pays; nil for nothing
local function composePay(experience, money)
    local experienceText = experience and experience > 0 and QuestTooltip.formatExperience(experience) or nil
    local moneyText = money and money > 0 and (MONEY_COLOR_CODE .. ns.Widgets.formatMoney(money) .. "|r") or nil
    if experienceText and moneyText then
        return experienceText .. " · " .. moneyText
    end
    return experienceText or moneyText
end

---A quest's title line: its level, a group quest's "+" and players icon, and at the right end the experience it gives;
---with the details (Shift held) its money too. The tooltip's heading (not one of several quests a giver lists) also
---says what kind of group quest it is.
---@param color number[]? The title's colour; the game's gold when left out
---@param isListed boolean? One of several quests under a heading: the title alone, and with the details an empty
---line before it, which sets it apart from the quest above
function QuestTooltip.addTitle(tooltip, text, questId, color, isListed)
    color = color or TITLE_COLOR
    text = questId and QuestTooltip.formatTitle(text, questId) or text
    local isDetailed = questId ~= nil and QuestTooltip.isShowingDetails()
    if isListed and isDetailed and tooltip:NumLines() > 1 then
        tooltip:AddLine(" ")
    end
    local experience = QuestTooltip.isExperienceShown(questId) and QuestTooltip.getExperience(questId)
    local pay = composePay(experience, isDetailed and getMoney(questId))
    if pay then
        tooltip:AddDoubleLine(
            text,
            pay,
            color[1],
            color[2],
            color[3],
            EXPERIENCE_COLOR[1],
            EXPERIENCE_COLOR[2],
            EXPERIENCE_COLOR[3]
        )
    else
        tooltip:AddLine(text, color[1], color[2], color[3])
    end
    local group = questId and not isListed and ns.QuestState.getGroupInfo(questId)
    if group then
        local dungeonName = getDungeonName(questId)
        tooltip:AddLine(
            dungeonName and (group.kindText .. " · " .. dungeonName) or group.kindText,
            GROUP_COLOR[1],
            GROUP_COLOR[2],
            GROUP_COLOR[3]
        )
    end
end

local listedColors = {} -- [the player's level * 1000 + the quest's] = the difficulty's colour (asked every frame)

---@return number[] color The colour of a quest listed under a heading: its difficulty's for the character, as the
---game's quest log colours titles (grey for a low-level one); white when its level is not known
function QuestTooltip.getListedColor(questId)
    local level = questId and getLevel(questId)
    if not level then
        return TEXT_COLOR
    end
    local key = (UnitLevel and UnitLevel("player") or 0) * 1000 + level
    local color = listedColors[key]
    if not color then
        color = ns.Widgets.getDifficultyColor(level)
        listedColors[key] = color
    end
    return color
end

---One quest of several under a heading, the same line wherever quests are listed (a giver's quests on the map and the
---minimap, a dungeon entrance's, a person's tooltip): its sign in the colour of its kind's icon on the map (a "!" to
---pick up, a "?" to hand in), its title in its difficulty's colour, what it pays at the right end; with Shift held,
---its details under it.
---@param kind string? "offer" (a "!") or "turnIn" (a "?") before the title; nil for no sign
---@return boolean isDetailed The details were added
function QuestTooltip.addListed(tooltip, text, questId, kind)
    if kind and questId then
        text = ns.MapMarks.formatQuestSign(questId, kind == "turnIn") .. " " .. text
    end
    QuestTooltip.addTitle(tooltip, text, questId, QuestTooltip.getListedColor(questId), true)
    return QuestTooltip.addDetails(tooltip, questId, { isBrief = true })
end

---@return string? sentence What the quest asks, in one sentence: the database's, in the player's language when a
---translation has it
function QuestTooltip.getSentence(questId)
    local text = ns.Database.getQuestField(questId, "objectivesText")
    if type(text) == "table" then
        text = table.concat(text, " ")
    end
    if type(text) ~= "string" or text == "" then
        return nil
    end
    return ns.QuestText.getObjectives(questId, text)
end

---@return string? text "+100 Powderfuse · +50 Booty Bay and 4 more": the standing a quest gives, as the database has
---it, the largest first and the rest counted; nil for none, or while the rewards are not shown (Spoilers)
local function composeReputation(questId)
    if not QuestTooltip.isExperienceShown(questId) then
        return nil
    end
    local gains = {}
    for order, entry in ipairs(ns.Database.getQuestField(questId, "reputationReward") or {}) do
        local factionId, amount = entry[1], entry[2]
        local name = type(factionId) == "number" and ns.Availability.getFactionName(factionId)
        if name and type(amount) == "number" and amount > 0 then
            gains[#gains + 1] = { amount = amount, name = name, order = order }
        end
    end
    if #gains == 0 then
        return nil
    end
    table.sort(gains, function(a, b)
        if a.amount ~= b.amount then
            return a.amount > b.amount
        end
        return a.order < b.order
    end)
    local parts = {}
    for index = 1, math.min(#gains, REPUTATION_SHOWN) do
        parts[index] = string.format("+%d %s", gains[index].amount, gains[index].name)
    end
    local text = table.concat(parts, " · ")
    if #gains > REPUTATION_SHOWN then
        text = text .. ns.Lp(#gains - REPUTATION_SHOWN, " and %d more", " and %d more")
    end
    return text
end

---@return number[] questIds The quests that follow this one, the next first: each quest's next step and what it
---opens for this character (Chain.getNextQuestIds), followed on from quest to quest; where the chain forks, a
---step's quests side by side before what they open
local function getLaterQuestIds(questId)
    local later, seen = {}, { [questId] = true }
    local index, currentQuestId = 0, questId
    while currentQuestId and #later < CHAIN_FOLLOWED do
        for _, nextQuestId in ipairs(ns.Chain.getNextQuestIds(currentQuestId)) do
            -- (a chain's listed next step can be the other faction's version: left out, and not followed on)
            if not seen[nextQuestId] and ns.Availability.isForRaceAndClass(nextQuestId) then
                seen[nextQuestId] = true
                later[#later + 1] = nextQuestId
            end
        end
        index = index + 1
        currentQuestId = later[index]
    end
    return later
end

local chainSummaries = {} -- [questId] = { count, experience, money, at }: what follows a quest, summed

---@return { count: number, experience: number, money: number } summary The quests that follow this one in its
---chain: how many, and the experience and money they give together (whatever Spoilers hold back: the caller's to
---leave out). Kept a moment: a tooltip on the minimap asks every frame.
local function getChainSummary(questId)
    local now = GetTime and GetTime() or 0
    local summary = chainSummaries[questId]
    if summary and now >= summary.at and now - summary.at < CHAIN_KEPT_SECONDS then
        return summary
    end
    summary = summary or {}
    local later = getLaterQuestIds(questId)
    summary.count, summary.experience, summary.money, summary.at = #later, 0, 0, now
    for _, laterQuestId in ipairs(later) do
        summary.experience = summary.experience + (QuestTooltip.getExperience(laterQuestId) or 0)
        summary.money = summary.money + (ns.QuestState.getRewards(laterQuestId).money or 0)
    end
    chainSummaries[questId] = summary
    return summary
end

---What comes after a quest in its chain, in one line: how many quests, and what they pay together. With the chains'
---steps counted only (Spoilers) the count alone; with them hidden, nothing.
---@return string? text "Then 4 more quests in its chain"; nil when nothing follows, or nothing may be said
---@return string? pay "14,570 XP · 3g 11s", for the line's right end
local function composeChain(questId)
    local choice = ns.Spoilers.isActive() and ns.Spoilers.get("chains", questId) or "all"
    local summary = choice ~= "hidden" and getChainSummary(questId)
    if not summary or summary.count == 0 then
        return nil
    end
    local text = ns.Lp(summary.count, "Then %d more quest in its chain", "Then %d more quests in its chain")
    if choice ~= "all" then
        return text
    end
    return text,
        composePay(
            QuestTooltip.isExperienceShown(questId) and summary.experience,
            isMoneyShown(questId) and summary.money
        )
end

---The chain's line (composeChain): grey, what the chain pays at its right end.
local function addChainLine(tooltip, chain, chainPay)
    local h, e = HINT_COLOR, EXPERIENCE_COLOR
    if chain and chainPay then
        tooltip:AddDoubleLine(chain, chainPay, h[1], h[2], h[3], e[1], e[2], e[3])
    elseif chain then
        tooltip:AddLine(chain, h[1], h[2], h[3])
    end
end

---@return string? text "Turn in to Baron Revilgaz, Booty Bay"; nil when the turn-in is held back (Spoilers)
local function composeTurnIn(questId)
    if not ns.Model.isTurnInShown(questId) then
        return nil
    end
    local places, name = ns.Location.getFinisherPlaces(questId)
    if not name then
        return nil
    end
    local place = places and places[1]
    local zoneName = place and place.zoneId and ns.Database.getZoneName(place.zoneId)
    if zoneName and zoneName ~= "" and zoneName ~= ns.L("Unknown location") then
        return ns.L("Turn in to %s, %s", name, zoneName)
    end
    return ns.L("Turn in to %s", name)
end

---Each objective of a quest in the log, with its count ("4/10", or "done").
---@return boolean isListed There were objectives to list
local function addObjectives(tooltip, quest)
    if #quest.objectives == 0 then
        return false
    end
    tooltip:AddLine(" ")
    for _, objective in ipairs(quest.objectives) do
        local status = (objective.required or 0) > 0 and (objective.fulfilled .. "/" .. objective.required)
            or objective.isFinished and ns.L("done")
            or ""
        local shade = objective.isFinished and HINT_COLOR or TEXT_COLOR
        tooltip:AddDoubleLine(
            objective.shownLabel or objective.label or objective.text or "",
            status,
            shade[1],
            shade[2],
            shade[3],
            shade[1],
            shade[2],
            shade[3]
        )
    end
    return true
end

---@return string? text "From level 36" for a quest the character is too low to take yet; nil for one they can take
local function composeLevelNeeded(questId)
    local required = ns.Database.getQuestField(questId, "requiredLevel")
    local level = UnitLevel and UnitLevel("player") or 0
    if type(required) == "number" and required > level then
        return ns.L("From level %d", required)
    end
    return nil
end

---The quest's details, while Shift is held; without it, the grey line that says so (once a tooltip: hasHint).
---@param options { hasObjectives: boolean?, hasTurnIn: boolean?, isBrief: boolean? }?
---hasObjectives: the tooltip lists the objectives already; hasTurnIn: it says where to hand it in already;
---isBrief: one of several quests in the tooltip (a giver's): no objectives and no turn-in, no empty line above
---@return boolean isShown The details were added
function QuestTooltip.addDetails(tooltip, questId, options)
    options = options or {}
    if not questId or not QuestTooltip.isShowingDetails() then
        return false
    end
    local isInLog, isBrief = ns.QuestState.isInLog(questId), options.isBrief
    if not isBrief then
        tooltip:AddLine(" ") -- set apart from what the tooltip says above
    end
    local sentence = QuestTooltip.getSentence(questId)
    if sentence then
        local color = isBrief and SENTENCE_COLOR or TEXT_COLOR
        tooltip:AddLine(sentence, color[1], color[2], color[3], true)
    end
    local quest = isInLog and not options.hasObjectives and not isBrief and ns.QuestState.getQuest(questId)
    local hasObjectives = quest and addObjectives(tooltip, quest)
    local levelNeeded = not isInLog and composeLevelNeeded(questId)
    local reputation = composeReputation(questId)
    local chain, chainPay = composeChain(questId)
    local turnIn = not isBrief and not options.hasTurnIn and composeTurnIn(questId)
    if hasObjectives and (levelNeeded or reputation or chain or turnIn) then
        tooltip:AddLine(" ") -- (what follows is not one more objective)
    end
    if levelNeeded then
        tooltip:AddLine(levelNeeded, TEXT_COLOR[1], TEXT_COLOR[2], TEXT_COLOR[3])
    end
    if reputation then
        tooltip:AddLine(reputation, REPUTATION_COLOR[1], REPUTATION_COLOR[2], REPUTATION_COLOR[3], true)
    end
    addChainLine(tooltip, chain, chainPay)
    if turnIn then
        tooltip:AddLine(turnIn, TURN_IN_COLOR[1], TURN_IN_COLOR[2], TURN_IN_COLOR[3], true)
    end
    return true
end

---The grey line under a quest tooltip saying Shift shows more; nothing while Shift is held.
function QuestTooltip.addHint(tooltip)
    if not QuestTooltip.isShowingDetails() then
        tooltip:AddLine(ns.L("Hold Shift for details"), HINT_COLOR[1], HINT_COLOR[2], HINT_COLOR[3])
    end
end

-- The tooltip filled last, and how to fill it again: Shift going down or up fills it again while it is still up and
-- still that owner's. Kept in plain fields, the filling function and what it takes given apart, so a tooltip shown
-- makes no garbage (no closure each time).
local watchedTooltip, watchedOwner, watchedRefill, watchedArgument

---Fills it again when Shift goes down or up while it is shown for this owner: refill(argument).
---@param refill function Fills the tooltip again (owner, lines and Show, as the first time); a function made once
---@param argument any What refill takes (the button, the row, the quests under the cursor)
function QuestTooltip.watch(tooltip, owner, refill, argument)
    watchedTooltip, watchedOwner, watchedRefill, watchedArgument = tooltip, owner, refill, argument
end

---MODIFIER_STATE_CHANGED: a key press, never a frame; nothing done unless it is Shift and our tooltip is up.
function QuestTooltip.handleModifierChange(key)
    if not watchedRefill or type(key) ~= "string" or not key:find("SHIFT", 1, true) then
        return
    end
    if not watchedTooltip:IsShown() or watchedTooltip:GetOwner() ~= watchedOwner then
        watchedTooltip, watchedOwner, watchedRefill, watchedArgument = nil, nil, nil, nil -- (gone: forgotten)
        return
    end
    watchedRefill(watchedArgument)
end

ns.registerModule({
    name = "QuestTooltip",
    events = { MODIFIER_STATE_CHANGED = QuestTooltip.handleModifierChange },
})
