-- A quest that asks for a profession waits ("not yet") until the skill is there, and is offered as soon as it is: the
-- skill's own news draws the lists again, with nothing else happening.
setProfile({ level = 45, race = "Orc", class = "HUNTER" })
moveTo(1444, 0.74, 0.43)
wait(6)
local addon = require("addons").byName["onemorequest"].private
local QUEST_ID = 5145 -- Dragonscale Leatherworking: Leatherworking 225
local zoneId = addon.Availability.getStartZoneId(QUEST_ID)
local function find(quests)
    for _, quest in ipairs(quests) do
        if quest.questId == QUEST_ID then
            return true
        end
    end
    return false
end
local function isOffered()
    return find((addon.Availability.getQuests(zoneId, { shouldShowLowLevel = true })))
end
expect(not isOffered(), "without the profession the quest is not offered")
expect(find((addon.Availability.getBlockedQuests(zoneId, { shouldShowLowLevel = true }))), "it waits among the not yet")

local rank = 224
local saved = G.C_SkillInfo.GetSkillLineInfoByID
G.C_SkillInfo.GetSkillLineInfoByID = function(skillId)
    if skillId == 165 then
        return { skillID = 165, rank = rank, maxRank = 300 }
    end
    return saved and saved(skillId)
end
fire("SKILL_LINES_CHANGED")
wait(1)
expect(not isOffered(), "a point short, it still waits")
rank = 225
fire("SKILL_LINES_CHANGED")
wait(1)
expect(isOffered(), "at the skill it asks for it is offered, on the skill's own news")
G.C_SkillInfo.GetSkillLineInfoByID = saved
