--@login race=Orc,class=WARRIOR,level=14
-- The focused quest handed in: the nearest quest the player tracks takes the focus a moment later (the setting, on
-- unless switched off; a player's wish). Off, nothing takes it.
setProfile({ level = 14, race = "Scourge", class = "MAGE" })
moveTo(1413, 0.52, 0.31) -- the Barrens, by the Crossroads
local addon = require("addons").byName["onemorequest"].private
local Focus = addon.Focus
accept(844)
accept(869)
accept(870)
wait(1.5)

local function nearestOf(questIds)
    local nearestId, nearestDistance
    for _, questId in ipairs(questIds) do
        local entry = addon.Model.composeEntry(questId, addon.Model.getPlayer())
        if type(entry.distance) == "number" and (not nearestDistance or entry.distance < nearestDistance) then
            nearestId, nearestDistance = questId, entry.distance
        end
    end
    return nearestId
end

Focus.set(844)
wait(0.5)
expect(Focus.get() == 844, "the quest is in focus")
local expected = nearestOf({ 869, 870 })
expect(expected ~= nil, "another tracked quest has a place to go to")
complete(844)
turnIn(844)
wait(0.2)
expect(Focus.get() == nil, "handed in, the focus is let go at once")
wait(1)
expect(Focus.get() == expected, "and the nearest tracked quest takes it (" .. tostring(Focus.get()) .. ")")

-- Switched off: the focus stays empty
addon.settings.shouldFocusNearestNext = false
local other = expected == 869 and 870 or 869
complete(expected)
turnIn(expected)
wait(1.5)
expect(Focus.get() == nil, "off, nothing takes the focus (" .. tostring(Focus.get()) .. ")")
expect(addon.QuestState.isInLog(other), "the other quest is still in the log")
addon.settings.shouldFocusNearestNext = true
