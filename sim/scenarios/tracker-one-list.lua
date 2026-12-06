-- The tracker as one list (Settings, Tracker, Group by zone, off): every tracked quest together, no zone headings, in
-- the order chosen; the Here filter still keeps the quests of the zone the player is in; switched on again, the
-- zones are back.
setProfile({ level = 14, race = "Scourge", class = "MAGE" })
moveTo(1413, 0.52, 0.31) -- The Barrens
local addon = require("addons").byName["onemorequest"].private
accept(844) -- Plainstrider Menace, the Barrens
accept(869) -- Raptor Thieves, the Barrens
accept(1060) -- Letter to Jin'Zil: handed in at Stonetalon Mountains
wait(1.5)
local Tracker = addon.Tracker

local function lines()
    local texts = {}
    for _, line in ipairs(Tracker.getDrawnLines()) do
        texts[#texts + 1] = line.left
    end
    return table.concat(texts, " | ")
end
local function has(text)
    return lines():find(text, 1, true) ~= nil
end

expect(has("The Barrens") and has("Stonetalon Mountains"), "as it comes, the quests stand under their zones")

addon.settings.shouldGroupTrackerByZone = false
Tracker.refresh()
expect(not has("The Barrens") and not has("Stonetalon Mountains"), "one list: no zone headings (" .. lines() .. ")")
expect(
    has("Plainstrider Menace") and has("Raptor Thieves") and has("Letter to Jin'Zil"),
    "every tracked quest is listed"
)
local model = addon.Model.compose(addon.Focus.getPicked())
expect(#model.groups == 1 and #model.groups[1].entries == 3, "all three in the one list")

addon.settings.trackerOrder = "level"
Tracker.refresh()
local levels = {}
for _, entry in ipairs(addon.Model.compose(addon.Focus.getPicked()).groups[1].entries) do
    levels[#levels + 1] = entry.level or 0
end
local isSorted = true
for index = 2, #levels do
    isSorted = isSorted and levels[index - 1] <= levels[index]
end
expect(isSorted, "by level, across the zones (" .. table.concat(levels, ",") .. ")")
addon.settings.trackerOrder = "number"

addon.settings.trackerFilter = "here"
Tracker.refresh()
expect(
    has("Plainstrider Menace") and not has("Letter to Jin'Zil"),
    "Here keeps only this zone's quests (" .. lines() .. ")"
)
addon.settings.trackerFilter = "all"

addon.settings.shouldGroupTrackerByZone = true
Tracker.refresh()
expect(has("The Barrens") and has("Stonetalon Mountains"), "switched on again, the zones are back")
