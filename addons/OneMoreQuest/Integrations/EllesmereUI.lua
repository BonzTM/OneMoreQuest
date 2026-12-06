local addonName, ns = ...

-- EllesmereUI's nameplates (folder EllesmereUINameplates): it draws plates of its own over the game's and hides the
-- game's unit frame, so OneMoreQuest's quest lines and icons, on the game's plate, would never show. As a
-- "nameplates" provider (NameplateAnchors.lua) it says where its own plate's parts are: the plate, its health bar
-- (a StatusBar), its name, and its cast bar (plate.cast, which it shows under the health bar while the creature
-- casts: the quest lines under the bar make way for it). It keeps its enemy plates by unit in EllesmereNameplates_NS.plates; a friendly or
-- name-only plate it does not keep there stays the game's. Registered through OneMoreQuest's public API, as
-- EllesmereUI itself could (docs/API.md).

local answer = {} -- one table, filled again for each plate asked about (read at once by OneMoreQuest)

---@return table? plates EllesmereUI's enemy plates by unit, while it is loaded and keeps them
local function getPlates()
    local shared = _G.EllesmereNameplates_NS
    return type(shared) == "table" and type(shared.plates) == "table" and shared.plates or nil
end

---Asks for every plate to be drawn again when EllesmereUI may have made a plate of its own: a plate added (its own
---comes in the same moment), or a unit turned hostile (a plate it held back becomes one of its own).
local function watchPlates(redraw)
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    watcher:RegisterEvent("UNIT_FACTION")
    watcher:SetScript("OnEvent", function()
        redraw() -- (drawn on the next frame, once for a burst of plates)
    end)
end

ns.PublicAPI.getOwnInterface().RegisterIntegration({
    id = "EllesmereUINameplates",
    by = addonName,
    addon = "EllesmereUINameplates",
    label = "EllesmereUI Nameplates",
    about = "Quest lines and icons on its own nameplates, which stand in place of the game's.",
    detect = function()
        return getPlates() ~= nil
    end,
    providers = {
        nameplates = {
            getPlate = function(unit)
                local plates = getPlates()
                local plate = plates and plates[unit]
                if type(plate) ~= "table" or not plate:IsShown() then
                    return nil
                end
                answer.frame, answer.bar, answer.name, answer.under = plate, plate.health, plate.name, plate.cast
                return answer
            end,
            start = watchPlates,
        },
    },
})
