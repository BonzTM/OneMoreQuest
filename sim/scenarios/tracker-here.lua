-- The tracker marks the quests whose area the player stands in (the game's word, C_Minimap.IsInsideQuestBlob): a
-- bar beside each one's lines, there within a second of walking in, gone on walking out, and never with the
-- setting off.
setProfile({ level = 14, race = "Scourge", class = "MAGE" })
moveTo(1413, 0.52, 0.31)
accept(844)
accept(869)
wait(1)
local addon = require("addons").byName["onemorequest"].private
local Tracker = addon.Tracker

local insideById = {}
local savedIsInside = G.C_Minimap.IsInsideQuestBlob
G.C_Minimap.IsInsideQuestBlob = function(questId)
    return insideById[questId] == true
end

local function marked()
    return table.concat(Tracker.getQuestsMarkedHere(), ",")
end

wait(2)
expect(marked() == "", "outside every area no quest is marked (" .. marked() .. ")")

insideById[869] = true
wait(2)
expect(marked() == "869", "walking into a quest's area marks it, without anything else changing (" .. marked() .. ")")

insideById[844] = true
wait(2)
local both = Tracker.getQuestsMarkedHere()
expect(#both == 2, "two areas at once mark both quests (" .. marked() .. ")")

insideById[869] = nil
wait(2)
expect(marked() == "844", "walking out takes the mark away (" .. marked() .. ")")

addon.settings.shouldMarkQuestsHere = false
Tracker.refresh()
expect(marked() == "", "switched off, nothing is marked (" .. marked() .. ")")
addon.settings.shouldMarkQuestsHere = true
Tracker.refresh()
expect(marked() == "844", "and on again it is back (" .. marked() .. ")")

G.C_Minimap.IsInsideQuestBlob = savedIsInside
