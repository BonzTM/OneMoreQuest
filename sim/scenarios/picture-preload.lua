--@addons QuestieDB, OneMoreQuest
--@login race=Orc,class=WARRIOR,level=20
-- The quest window's pictures, asked for while the game loads: its first opening of a session notes what it showed,
-- and at the next login an unseen frame shows them all until the window opens, so they are read from the disk in the
-- loading screen instead of at the first opening.
local addon = require("addons").byName["onemorequest"].private
moveTo(1413, 0.47, 0.6)
accept(870)
wait(8) -- (past the warm-up: it is no first opening)
expect(#addon.settings.preloadPictures == 0, "nothing noted before the window opens for real")
key("M")
wait(4)
local noted = #addon.settings.preloadPictures
expect(noted > 10, "the first opening's pictures noted")
key("M")
reload()
wait(1)
local holders = 0
for _, frame in ipairs({ G.UIParent:GetChildren() }) do
    if frame.textures and #frame.textures == noted and frame:GetAlpha() == 0 then
        holders = holders + 1
    end
end
expect(holders == 1, "at login, one unseen frame shows them all")
key("M")
wait(1)
local stillHeld = 0
for _, frame in ipairs({ G.UIParent:GetChildren() }) do
    if frame.textures and frame:IsShown() and frame:GetAlpha() == 0 and #frame.textures == noted then
        stillHeld = stillHeld + 1
    end
end
expect(stillHeld == 0, "let go of once the window opens")
