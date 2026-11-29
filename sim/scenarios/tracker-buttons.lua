--@login race=Orc,class=WARRIOR,level=6
-- Other addons' things in the tracker's rows ("trackerButtons", docs/API.md): an addon like Next! wants a slot on
-- every quest's title row, for a button that targets a creature the quest wants; a crafting addon wants one on its
-- own recipe lines. The tracker keeps room for them right of the text, before its own marks (the chain's step), and
-- shortens the title to end before them; each addon is given its slots a frame later: a frame of the row's for its
-- plain UI, and the screen place a protected button goes to.
setProfile({ level = 6, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68) -- Durotar, the Valley of Trials
local addon = require("addons").byName["onemorequest"].private
local api = G.OneMoreQuestAPI.GetInterface(1, "Compass")
local CUTTING_TEETH = 788
accept(CUTTING_TEETH)
accept(4641) -- Your Place In The World: a second quest
wait(1)

-- The Next!-like addon: a compass icon on every quest's title, and a button placed by screen position (as a protected
-- one must be)
local compass = { slots = {}, icons = {}, buttons = {}, told = 0 }
api.RegisterIntegration({
    id = "Compass",
    providers = {
        trackerButtons = {
            width = 16,
            place = function(slots)
                compass.told, compass.slots = compass.told + 1, slots
                for index, slot in ipairs(slots) do
                    local icon = compass.icons[index] or slot.frame:CreateTexture(nil, "OVERLAY")
                    compass.icons[index] = icon
                    icon:SetParent(slot.frame)
                    icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_02")
                    icon:SetAllPoints(slot.frame)
                    icon:Show()
                    local button = compass.buttons[index] or G.CreateFrame("Button", nil, G.UIParent)
                    compass.buttons[index] = button
                    button:SetScale(slot.scale)
                    button:SetSize(slot.width, slot.height)
                    button:ClearAllPoints()
                    button:SetPoint("TOPLEFT", G.UIParent, "BOTTOMLEFT", slot.x, slot.y)
                    button:Show()
                end
                for index = #slots + 1, #compass.icons do
                    compass.icons[index]:Hide()
                    compass.buttons[index]:Hide()
                end
            end,
        },
    },
})

-- The crafting addon: its reagents' lines in the tracker, and a slot on each of them
local crafter = { slots = {} }
api.RegisterIntegration({
    id = "Crafter",
    providers = {
        tracker = {
            getSections = function()
                return {
                    {
                        id = "smelting",
                        title = "Smelting: Copper Bar",
                        lines = { { id = 2770, text = "Copper Ore", have = 3, need = 10, itemId = 2770 } },
                    },
                }
            end,
        },
        trackerButtons = {
            width = 14,
            wants = function(row)
                return row.kind == "line" and row.integration == "Crafter"
            end,
            place = function(slots)
                crafter.slots = slots
            end,
        },
    },
})
addon.Tracker.queueRefresh()
wait(1)

---@return table? row The tracker's row of a quest's title
local function getTitleRow(questId)
    local rows, count = addon.Tracker.getRows()
    for index = 1, count do
        local row = rows[index]
        if row.isTitle and row.entry and row.entry.questId == questId then
            return row
        end
    end
    return nil
end

expect(#compass.slots == 2, "a slot on each quest's title (" .. #compass.slots .. ")")
local slot
for _, given in ipairs(compass.slots) do
    if given.questId == CUTTING_TEETH then
        slot = given
    end
end
expect(slot ~= nil and slot.kind == "quest", "naming its quest")
-- Cutting Teeth opens three quests: its mark and "+3" right of its title, the slot before them
local row = getTitleRow(CUTTING_TEETH)
if row and slot then
    expect(row.chainIcon:IsShown(), "the mark of the quests it opens shows")
    expect(slot.frame:GetRight() <= row.chainIcon:GetLeft() + 0.5, "the slot before that mark")
    expect(row.leftText:GetRight() <= slot.frame:GetLeft() + 0.5, "the title ends before the slot")
end
if slot then
    local button = compass.buttons[1]
    local frameLeft = slot.frame:GetLeft() * slot.frame:GetEffectiveScale()
    local buttonLeft = button:GetLeft() * button:GetEffectiveScale()
    expect(math.abs(frameLeft - buttonLeft) < 0.5, "a button placed by the slot's screen place stands on it")
end
expect(#crafter.slots == 1 and crafter.slots[1].line == 2770, "the crafting addon's slot on its line")
expect(crafter.slots[1] and crafter.slots[1].section == "smelting", "naming its section")

-- Drawn again for nothing new: nobody is told again
local told = compass.told
addon.Tracker.queueRefresh()
wait(1)
expect(compass.told == told, "nothing moved: not told again")
saveScene("tracker-buttons", { only = { "OneMoreQuestTracker" } })

-- Switched off: its things go
addon.Integrations.setEnabled("Compass", false)
wait(1)
expect(#compass.slots == 0, "switched off: given no slots")
