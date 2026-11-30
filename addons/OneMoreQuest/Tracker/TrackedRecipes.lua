local _, ns = ...

-- The recipes the player tracks in a profession window ("Track recipe"), in the tracker under the quests, as the
-- game's own tracker shows them: each recipe a section titled by its name, each reagent it takes a line with how many
-- the player has of how many it needs. The game's tracker is hidden while this one is shown, so without this a
-- tracked recipe showed nowhere. It is OneMoreQuest's own source of the kind "tracker" (TrackerSections): drawn as
-- another addon's sections are, asked again only when the game says the recipes or the bags changed.
local TrackedRecipes = {}
ns.TrackedRecipes = TrackedRecipes

local IS_RECRAFT = false -- (the recipes to make, not those remaking an item: Forever's professions have none)

local onChange -- tells the tracker the recipes changed: given when the source is started
local pendingItemIds = {} -- [itemId] = true: a reagent whose name was asked of the server, drawn again once it comes

---@return boolean hasApi The game has recipe tracking
local function hasApi()
    return type(C_TradeSkillUI) == "table"
        and type(C_TradeSkillUI.GetRecipesTracked) == "function"
        and type(C_TradeSkillUI.GetRecipeSchematic) == "function"
end

---@return number[] recipeIds The recipes the player tracks, as the game lists them
local function getTrackedIds()
    if not hasApi() then
        return {}
    end
    local isFine, recipeIds = pcall(C_TradeSkillUI.GetRecipesTracked, IS_RECRAFT)
    return isFine and type(recipeIds) == "table" and recipeIds or {}
end

---@return string name An item's name; while the server has not sent it, the game's "Retrieving item information"
local function getItemName(itemId)
    local name = C_Item.GetItemNameByID(itemId)
    if name then
        return name
    end
    pendingItemIds[itemId] = true
    C_Item.RequestLoadItemDataByID(itemId)
    return RETRIEVING_ITEM_INFO or "..."
end

---@return number count How many of an item the player has for crafting, counted as the game's profession window does
local function countReagent(itemId)
    if ItemUtil and ItemUtil.GetCraftingReagentCount then
        local isFine, count = pcall(ItemUtil.GetCraftingReagentCount, itemId)
        if isFine and type(count) == "number" then
            return count
        end
    end
    return C_Item.GetItemCount(itemId, true) or 0
end

---@return table? line A reagent slot's line: an item's (its name, its icon, its tooltip), or a currency's
local function readReagentSlot(slot)
    local reagents = type(slot.reagents) == "table" and slot.reagents or {}
    local first = reagents[1]
    if not (slot.required and first) then
        return nil
    end
    if first.itemID then
        -- (a slot may take any of several items, such as one in different qualities: every one counts)
        local have = 0
        for _, reagent in ipairs(reagents) do
            have = have + (reagent.itemID and countReagent(reagent.itemID) or 0)
        end
        local itemId = first.itemID
        return { id = itemId, text = getItemName(itemId), have = have, need = slot.quantityRequired, itemId = itemId }
    end
    local currency = first.currencyID and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(first.currencyID)
    if currency then
        return {
            id = "currency:" .. first.currencyID,
            text = currency.name,
            have = currency.quantity,
            need = slot.quantityRequired,
            icon = currency.iconFileID,
        }
    end
    return nil
end

---@return table? section A tracked recipe's section: its name, its reagents; nil while the game has no recipe of it
local function readRecipe(recipeId)
    local isFine, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeId, IS_RECRAFT)
    if not (isFine and type(schematic) == "table" and schematic.name) then
        return nil
    end
    local lines = {}
    for _, slot in ipairs(type(schematic.reagentSlotSchematics) == "table" and schematic.reagentSlotSchematics or {}) do
        lines[#lines + 1] = readReagentSlot(slot)
    end
    return { id = recipeId, title = schematic.name, lines = lines }
end

---@return TrackerSection[] sections Every tracked recipe, in the game's order, checked as another addon's are
function TrackedRecipes.getSections()
    local sections = {}
    for _, recipeId in ipairs(getTrackedIds()) do
        local isFine, section = pcall(readRecipe, recipeId) -- (one recipe the game answers oddly for stops no other)
        if isFine and section then
            sections[#sections + 1] = section
        end
    end
    return ns.TrackerSections.cleanSections(sections)
end

-- Clicks, as on the game's tracker ----------------------------------------------------------------------------------

---Opens the recipe in its profession's window, where the player knows its profession.
local function openRecipe(recipeId)
    if C_TradeSkillUI.IsRecipeProfessionLearned(recipeId) then
        C_TradeSkillUI.OpenRecipe(recipeId)
    end
end

---Puts the recipe's link in the chat: into the message being typed, or a newly opened one.
local function linkRecipe(recipeId)
    local link = C_TradeSkillUI.GetRecipeLink(recipeId)
    if not link then
        return
    end
    if not (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) and ChatFrame_OpenChat then
        ChatFrame_OpenChat(link)
    end
end

---The recipe's actions on a right click: open it, stop tracking it.
local function openRecipeMenu(recipeId)
    local section = readRecipe(recipeId)
    ns.openMenu(ns.TrackerSections.getMenuOwner(), function(_, root)
        ns.Widgets.setMenuFonts(root) -- Czech letters in the game's menu
        root:CreateTitle(section and section.title or "")
        if C_TradeSkillUI.IsRecipeProfessionLearned(recipeId) then
            ns.Widgets.setMenuIcon(
                root:CreateButton(ns.L("Open recipe"), function()
                    openRecipe(recipeId)
                end),
                "questLog"
            )
        end
        ns.Widgets.setMenuIcon(
            root:CreateButton(ns.L("Untrack"), function()
                C_TradeSkillUI.SetRecipeTracked(recipeId, false, IS_RECRAFT)
            end),
            "untrack"
        )
    end)
end

---A click on a recipe's line, or a right click on its heading: a plain click opens the recipe, shift-click links it in
---the chat, a right click offers its actions (as the game's tracker does).
function TrackedRecipes.click(recipeId, _, mouseButton)
    if type(recipeId) ~= "number" then
        return
    end
    if mouseButton == "RightButton" then
        openRecipeMenu(recipeId)
    elseif IsModifiedClick("CHATLINK") then
        linkRecipe(recipeId)
    else
        openRecipe(recipeId)
    end
end

-- Keeping it current --------------------------------------------------------------------------------------------------

local function handleChange()
    if onChange and #getTrackedIds() > 0 then
        onChange()
    end
end

ns.Integrations.register({
    id = "OneMoreQuest:TrackedRecipes",
    label = "Tracked recipes",
    isInternal = true, -- (the game's own feature: not listed with the addons OneMoreQuest works with)
    providers = {
        tracker = {
            group = "Professions", -- (under its heading, as on the game's tracker)
            start = function(notify)
                onChange = notify
            end,
            getSections = TrackedRecipes.getSections,
            onClick = TrackedRecipes.click,
        },
    },
})

ns.registerModule({
    name = "TrackedRecipes",
    events = {
        -- (a recipe tracked or no longer: told even when it was the last one)
        TRACKED_RECIPE_UPDATE = function()
            if onChange then
                onChange()
            end
        end,
        BAG_UPDATE_DELAYED = handleChange,
        CURRENCY_DISPLAY_UPDATE = handleChange,
        ITEM_DATA_LOAD_RESULT = function(itemId)
            if pendingItemIds[itemId] then
                pendingItemIds[itemId] = nil
                handleChange()
            end
        end,
    },
})
