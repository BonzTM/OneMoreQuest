--@addons QuestieDB, OneMoreQuest, ForeverDungeonJournal
--@login race=Orc,class=WARRIOR,level=41
-- A dungeon's page as the runs it takes. Uldaman for an Orc warrior with Solution to Doom and Necklace Recovery in the
-- log. The necklace is found out in the dig (the DungeonJournal addon's word, and it is the word on its dungeons) and
-- handed in in Orgrimmar before going in; its next step goes to the paladin's remains inside, whose journal is
-- translated in Kargath, so the gems wait for a second run.
-- Each run's Before you go is a checklist; the rewards of every run are added up at the end.
setProfile({ level = 41 })
moveTo(1418, 0.45, 0.20) -- the Badlands, by the dig
local addon = require("addons").byName["onemorequest"].private
for _, questId in ipairs({ 709, 2283 }) do -- Solution to Doom, Necklace Recovery
    accept(questId)
end
-- A party: Garra has the necklace too, Tazlo (a mage) has his own quest here
joinParty({ name = "Garra", class = "DRUID", level = 42 }) -- runs OneMoreQuest
joinParty({ name = "Tazlo", class = "MAGE", level = 41 })
memberAccept("Garra", 2283)
memberAccept("Tazlo", 1956) -- Power in Uldaman, a mage's
wait(1.5)
key("M")
wait(0.5)
addon.Log.showDungeon(1337) -- (the journal's first-run window covers the list)
wait(0.5)

local run = addon.Availability.getDungeonRun(1337)
local plan = addon.DungeonRuns.compose(run, { dungeonId = 1337, minLevel = 41, maxLevel = 47 })
expect(#plan.runs == 2, "two runs: the journal's translation leads out and back in (" .. #plan.runs .. ")")
local firstRun = plan.runs[1]
local isChecked = {}
for _, step in ipairs(firstRun and firstRun.checklist or {}) do
    isChecked[step.text] = step.isDone
end
expect(isChecked["[40] Solution to Doom"] == true, "Solution to Doom is ticked: it is in the log")
expect(isChecked["[41] Necklace Recovery"] == nil, "Necklace Recovery is done out in the dig: not one to bring in")
expect(
    plan.runs[2] and plan.runs[2].afterTitle == "Translating the Journal",
    "run 2 opens once the journal is translated"
)

expectText("Run 1")
expectText("Rewards") -- what every run left gives, in the Rewards block a quest's own page has
-- The run as a quest tree: the Platinum Discs' next step hangs under the first, found inside
local discs
for _, node in ipairs(firstRun.tree) do
    discs = node.questId == 2278 and node or discs
end
expect(discs ~= nil, "the Platinum Discs at the top of the tree")
expect(discs and discs.stepCount == 2, "its next step of the same name in its row: 2 steps")
expect(discs and #discs.children == 0, "and not the step after, outside for good (Bena Winterhoof)")
expect(discs and discs.path[1] and discs.path[1].isInside, "given inside the dungeon: its path says so")
expectText("Your party")
local partyQuestIds = {}
for _, step in ipairs(firstRun.checklist) do
    if step.questId and not step.isShare then
        partyQuestIds[#partyQuestIds + 1] = step.questId
    end
end
local party = addon.DungeonRuns.composeParty(1337, partyQuestIds)
expect(party and #party.members == 2, "both members on the page")
local isGarraOnNecklace = false
for _, quest in ipairs(party and party.quests or {}) do
    if quest.questId == 2283 then
        isGarraOnNecklace = quest.states.has[1] == "Garra"
    end
end
expect(isGarraOnNecklace, "Garra has Necklace Recovery")
local isTazloOwn = false
for _, entry in ipairs(party and party.own or {}) do
    isTazloOwn = isTazloOwn or (entry.member.name == "Tazlo" and entry.questId == 1956)
end
expect(isTazloOwn, "Tazlo's own quest here: Power in Uldaman")
local rewards = addon.DungeonRuns.composeRewards(plan)
expect(rewards.experience > 0, "the runs give experience")
expect(#rewards.factionOrder > 0, "and reputation")
saveScene("uldaman-runs", { only = { "OneMoreQuestLog" } })

-- Inside, a chain is one row: the Platinum Discs, given and handed in at the Discs, once
local discsRows = 0
for _, step in ipairs(firstRun.inside) do
    discsRows = discsRows + (step.text:find("The Platinum Discs", 1, true) and 1 or 0)
end
expect(discsRows == 1, "the Platinum Discs' steps are one row inside (" .. discsRows .. ")")

-- The page's Diagram button: the runs as a diagram, every quest once
expectText("Diagram")
click("Diagram")
wait(0.5)
local diagram = addon.LogDiagram.getWindow()
expect(diagram and diagram:IsShown(), "the Diagram button opens the dungeon's diagram")
local seenIds, isTwice = {}, false
for _, box in ipairs(diagram and diagram.boxes or {}) do
    isTwice = isTwice or seenIds[box.questId] == true
    seenIds[box.questId] = true
end
expect(diagram and #diagram.boxes > 0 and not isTwice, "every quest of the runs once")
saveScene("uldaman-diagram", { only = { "OneMoreQuestDiagram" } })

-- A quest done outside that only leads into the dungeon's chain is marked as the dungeon's (a player's report: the
-- lead-in in the zone had the plain quest's colour)
local dungeonSetting = addon.MapMarks.ICON_SETTINGS.dungeon
local savedColour = addon.settings[dungeonSetting]
addon.settings[dungeonSetting] = "purple"
local BADLANDS_REAGENT_RUN = 2258 -- before Uldaman Reagent Run
local _, isLeadIn = addon.Availability.getQuestDungeon(BADLANDS_REAGENT_RUN)
expect(isLeadIn, "the Badlands Reagent Run leads into Uldaman's chain")
expect(
    addon.MapMarks.getQuestIconColour(BADLANDS_REAGENT_RUN) == "purple",
    "and has the dungeon quests' colour (" .. tostring(addon.MapMarks.getQuestIconColour(BADLANDS_REAGENT_RUN)) .. ")"
)
addon.settings[dungeonSetting] = savedColour
