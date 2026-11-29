--@login race=Troll,class=HUNTER,level=36
-- The quest menus in the game's own menu: groups split by lines, and a picture before every entry, the words to its
-- right, the party's greyed while the player is in no group.
setProfile({ level = 36 })
moveTo(1434, 0.325, 0.29) -- Stranglethorn Vale
local addon = require("addons").byName["onemorequest"].private
accept(185)
wait(1.5)

---@return table? button The open menu's button that says the text
local function findButton(frame, text)
    for _, child in ipairs({ frame:GetChildren() }) do
        local words = child.fontString
        if words and words.GetText and words:GetText() and words:GetText():find(text, 1, true) then
            return child
        end
        local found = findButton(child, text)
        if found then
            return found
        end
    end
    return nil
end

---@return table? picture The shown texture before a button's words, and the words
local function findPicture(button)
    local words = button.fontString
    for _, region in ipairs({ button:GetRegions() }) do
        if region ~= words and region:GetObjectType() == "Texture" and region:IsShown() then
            local left, right = region:GetLeft(), region:GetRight()
            -- (in its box: a texture the menu used before for a line kept its anchors and ran across the entry)
            local isInBox = left and right and right - left <= 17 and right <= words:GetLeft() + 0.5
            if isInBox and left >= button:GetLeft() - 0.5 then
                return region
            end
        end
    end
    return nil
end

local entry
for _, group in ipairs(addon.Model.compose(nil).groups) do
    for _, candidate in ipairs(group.entries) do
        entry = candidate.questId == 185 and candidate or entry
    end
end
addon.Tracker.openQuestMenu(entry, G.UIParent)
wait(0.3)
local menu = G.Menu.GetManager():GetOpenMenu()
expect(menu ~= nil, "the tracker's quest menu is open")
for _, text in ipairs({ "ocus", "Open in the quest log", "Wowhead link", "Share to chat", "Untrack", "Abandon" }) do
    local button = menu and findButton(menu, text)
    expect(button ~= nil, text .. ": in the menu")
    local picture = button and findPicture(button)
    expect(picture ~= nil, text .. ": a picture before its words")
end
local party = menu and findButton(menu, "Share with the party")
local partyPicture = party and findPicture(party)
expect(partyPicture and partyPicture:IsDesaturated(), "in no group: the party's picture greyed")
G.Menu.GetManager():CloseMenus()
wait(0.3)

-- The quest log's menu has them too
key("L")
wait(1)
addon.Log.openLogQuestMenu(185)
wait(0.3)
menu = G.Menu.GetManager():GetOpenMenu()
local abandon = menu and findButton(menu, "Abandon")
expect(abandon and findPicture(abandon) ~= nil, "the quest log's Abandon has its picture")
G.Menu.GetManager():CloseMenus()
