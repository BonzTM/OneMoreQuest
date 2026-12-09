--@login race=Tauren,class=WARRIOR,level=14
-- The tracker's tooltips open toward the screen's middle: to its left where the game keeps its tracker (the right),
-- to its right once it is moved to the screen's left, instead of over itself (issue #23).
setProfile({ level = 14 })
moveTo(1413, 0.52, 0.31) -- The Barrens
local addon = require("addons").byName["onemorequest"].private
accept(870) -- The Forgotten Pools
wait(1.5)
local tracker = addon.Tracker.getFrame()

---@return number left, number right The frame's edges on the screen
local function getScreenEdges(frame)
    local scale = frame:GetEffectiveScale() / G.UIParent:GetEffectiveScale()
    return frame:GetLeft() * scale, frame:GetRight() * scale
end

local function hoverQuest()
    hover(G.WorldFrame) -- off the row first, so that hovering it again is a new hover
    G.GameTooltip:Hide()
    local rows, count = addon.Tracker.getRows()
    for index = 1, count do
        local row = rows[index]
        if row.entry and row.entry.questId == 870 and not row.zoneId then
            hover(row)
            wait(0.1)
            return
        end
    end
    error("no row of The Forgotten Pools in the tracker")
end

hoverQuest()
local trackerLeft, trackerRight = getScreenEdges(tracker)
local tipLeft, tipRight = getScreenEdges(G.GameTooltip)
print("AT THE RIGHT", trackerLeft, trackerRight, "tooltip", tipLeft, tipRight)
expect(G.GameTooltip:IsShown(), "the quest's tooltip shows")
expect(tipRight <= trackerLeft + 1, "at the screen's right, the tooltip opens to the tracker's left")

tracker:ClearAllPoints()
tracker:SetPoint("TOPLEFT", G.UIParent, "TOPLEFT", 20, -200)
hoverQuest()
trackerLeft, trackerRight = getScreenEdges(tracker)
tipLeft, tipRight = getScreenEdges(G.GameTooltip)
print("AT THE LEFT", trackerLeft, trackerRight, "tooltip", tipLeft, tipRight)
expect(G.GameTooltip:IsShown(), "the quest's tooltip shows")
expect(tipLeft >= trackerRight - 1, "at the screen's left, the tooltip opens to the tracker's right, not over it")
