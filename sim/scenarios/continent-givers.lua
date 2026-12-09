--@login race=Tauren,class=WARRIOR,level=14
-- A continent's map shows each zone's quests to pick up as one "!" with a count, bare on the map (no frame, no name):
-- pointed at, it lists the zone's quests; clicked, the map turns to the zone, where the givers' own "!" are
-- (issue #21: the game itself shows no quest offers on a continent).
setProfile({ level = 14 })
moveTo(1413, 0.52, 0.31) -- The Barrens
key("M")
wait(1)
G.WorldMapFrame:SetMapID(1414) -- Kalimdor
wait(3) -- (a few zones' lists worked out a frame, then drawn once with all)

---@return table[] badges The zones' "!" shown on the map now
local function findBadges()
    local badges = {}
    local function walk(frame)
        if frame.mark and frame.mark.isGiverBadge and frame:IsVisible() then
            badges[#badges + 1] = frame
        end
        for _, child in ipairs({ frame:GetChildren() }) do
            walk(child)
        end
    end
    walk(G.WorldMapFrame)
    return badges
end

local badges = findBadges()
print("BADGES", #badges)
expect(#badges >= 5, 'several zones of Kalimdor have their "!"')
expect(#badges <= 40, "one for each zone at most")
local barrens
for _, badge in ipairs(badges) do
    print("ZONE", badge.mark.name, badge.mark.giverCount)
    expect(badge.mark.giverCount > 0, "a badge counts its zone's quests")
    if badge.mark.zoneMapId == 1413 then
        barrens = badge
    end
end
expect(barrens ~= nil, 'the Barrens has its "!"')
expect(not barrens.name:IsShown(), "bare: no zone name")
local _, _, _, fillAlpha = barrens:GetBackdropColor()
expect(fillAlpha == 0, "bare: no background")

hover(barrens)
wait(0.1)
expect(G.GameTooltip:IsShown(), "pointed at, it lists the zone's quests")
local tooltipText = {}
for index = 1, G.GameTooltip:NumLines() do
    local line = G["GameTooltipTextLeft" .. index]
    tooltipText[#tooltipText + 1] = line and line:GetText() or ""
end
print("TOOLTIP", table.concat(tooltipText, " / "))
expect(tooltipText[1] == "The Barrens", "headed by the zone")
expect(tooltipText[#tooltipText] == "Click to show the zone", "and says what a click does")

click(barrens)
wait(0.5)
expect(G.WorldMapFrame:GetMapID() == 1413, "clicked, the map shows the Barrens")
expect(#findBadges() == 0, "a zone's map has the givers' own \"!\", no badges")
