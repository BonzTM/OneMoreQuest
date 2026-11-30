--@login race=Orc,class=WARRIOR,level=40
-- A recipe tracked in a profession window ("Track recipe") shows in the tracker, as on the game's own tracker: its
-- name, then each reagent it takes with how many the player has of how many it needs, ticking as reagents are looted;
-- untracked, it goes. (The simulated character has no profession: the game's recipe tracking is played here.)
setProfile({ level = 40, race = "Orc", class = "WARRIOR" })
moveTo(1411, 0.43, 0.68)
local addon = require("addons").byName["onemorequest"].private
local JUSTICARS_PAULDRONS, MITHRIL_BAR, SOLID_GRINDING_STONE = 16664, 3860, 7966

local tracked = { JUSTICARS_PAULDRONS }
local opened = {}
local trade = G.C_TradeSkillUI
trade.GetRecipesTracked = function(isRecraft)
    return isRecraft and {} or tracked
end
trade.GetRecipeSchematic = function(recipeId)
    return {
        recipeID = recipeId,
        name = "Justicar's Pauldrons",
        reagentSlotSchematics = {
            { required = true, quantityRequired = 20, reagents = { { itemID = MITHRIL_BAR } } },
            { required = true, quantityRequired = 2, reagents = { { itemID = SOLID_GRINDING_STONE } } },
        },
    }
end
trade.IsRecipeProfessionLearned = function()
    return true
end
trade.OpenRecipe = function(recipeId)
    opened[#opened + 1] = recipeId
end
trade.SetRecipeTracked = function(recipeId, isTracked)
    tracked = isTracked and { recipeId } or {}
    fire("TRACKED_RECIPE_UPDATE", recipeId, isTracked)
end

-- Tracked: in the tracker
trade.SetRecipeTracked(JUSTICARS_PAULDRONS, true)
wait(0.5)
expectText("Justicar's Pauldrons")
expectText("0/20 Mithril Bar")
expectText("0/2 Solid Grinding Stone")

-- Reagents looted: the counts follow
loot(MITHRIL_BAR, 20)
loot(SOLID_GRINDING_STONE, 1)
wait(0.5)
expectText("20/20 Mithril Bar")
expectText("1/2 Solid Grinding Stone")
saveScene("tracked-recipes")

-- A click on a reagent opens the recipe
for _, line in ipairs(addon.Tracker.getDrawnLines()) do
    if line.left:find("Mithril Bar", 1, true) then
        line.row:GetScript("OnClick")(line.row, "LeftButton")
    end
end
expect(opened[1] == JUSTICARS_PAULDRONS, "the recipe opened: " .. tostring(opened[1]))

-- Untracked from its heading's menu: gone
for _, line in ipairs(addon.Tracker.getDrawnLines()) do
    if line.left == "Justicar's Pauldrons" then
        click(line.row, "RightButton")
    end
end
wait(0.2)
click("Untrack")
wait(0.5)
expectNoText("Justicar's Pauldrons", "untracked: gone from the tracker")
