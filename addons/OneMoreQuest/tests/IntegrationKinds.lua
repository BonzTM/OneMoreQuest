-- Tests: the kinds other addons give through the public API beyond quest texts and prices: a nameplate addon's own
-- plates ("nameplates"), and an addon's own things in the tracker ("tracker").

---Runs one module's create, as the login does
local function createModule(ns, name)
    for _, module in ipairs(ns.getModules()) do
        if module.name == name and module.create then
            module.create()
        end
    end
end

---A stand-in for one of the game's widgets: a frame (it can hold others) or a region (a texture, a text)
local function createRegion(isFrame, extra)
    local region = {
        GetObjectType = function()
            return isFrame and "Frame" or "Texture"
        end,
        IsForbidden = function()
            return false
        end,
    }
    if isFrame then
        region.GetFrameLevel = function()
            return 5
        end
        region.CreateTexture = function() end
    end
    for key, value in pairs(extra or {}) do
        region[key] = value
    end
    return region
end

local WANT = { kind = "kill", questId = 10, label = "Bandit", fulfilled = 2, required = 8, isDone = false }

---@return table options What the plates show, as Nameplates.composeOptions gives it
local function composePlateOptions(look, side)
    return {
        look = look,
        side = side,
        scale = 0.8,
        max = 3,
        isDetailed = true,
        isCountShown = true,
        isChanceShown = false,
        areNamesShown = false,
        isColored = false,
        isDoneShown = false,
    }
end

test("a nameplate addon's own plate: the parts stand on it, checked, the game's plate where it draws none", function()
    local ns = createAddon()
    local hostFrame, hostBar, hostName = createRegion(true), createRegion(false), createRegion(false)
    local forbidden = createRegion(true, {
        IsForbidden = function()
            return true
        end,
    })
    local redraw
    local registered = OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "FancyPlates",
        by = "FancyPlates",
        label = "Fancy Plates",
        providers = {
            nameplates = {
                start = function(askRedraw)
                    redraw = askRedraw
                end,
                getPlate = function(unit)
                    if unit == "nameplate1" then
                        return { frame = hostFrame, bar = hostBar, name = hostName, left = "not a region" }
                    elseif unit == "nameplate2" then
                        return { frame = forbidden, bar = hostBar }
                    elseif unit == "nameplate3" then
                        return { frame = {}, bar = hostBar }
                    end
                    return nil
                end,
            },
        },
    })
    expectEqual(registered, true, "registered")
    local Anchors = ns.NameplateAnchors
    local gamePlate = { UnitFrame = { healthBar = createRegion(false), name = createRegion(false) } }
    local found = Anchors.find(gamePlate, "nameplate1")
    expectEqual(found.isHost and found.frame == hostFrame, true, "its own frame")
    expectEqual(found.bar == hostBar and found.name == hostName, true, "its bar and its name")
    expectEqual(Anchors.getLeft(found) == hostBar, true, "a left that is no region: the bar")
    for _, unit in ipairs({ "nameplate2", "nameplate3", "nameplate4" }) do
        found = Anchors.find(gamePlate, unit)
        expectEqual(found.isHost == false and found.frame == gamePlate.UnitFrame, true, "the game's plate: " .. unit)
        expectEqual(found.bar == gamePlate.UnitFrame.healthBar, true, "and its bar: " .. unit)
    end
    -- Drawn: the lines start at its bar's left edge, the icons beside its bar
    local plate = { UnitFrame = gamePlate.UnitFrame }
    ns.NameplateParts.draw(plate, "nameplate1", { WANT }, composePlateOptions("lines", "bottom"))
    local glyph = plate.oneMoreQuestParts.lines[1].glyph
    expectEqual(glyph.points[1][2] == hostBar, true, "a line under its bar")
    ns.NameplateParts.draw(plate, "nameplate1", { WANT }, composePlateOptions("icons", "right"))
    expectEqual(plate.oneMoreQuestParts.marks[1].points[1][2] == hostBar, true, "an icon beside its bar")
    -- Started once the login settled, with a way to ask for the plates again
    expectEqual(redraw, nil, "not started before the login")
    createModule(ns, "NameplateAnchors")
    expectEqual(type(redraw), "function", "started")
    local redrawn = 0
    ns.Nameplates.redraw = function()
        redrawn = redrawn + 1
    end
    redraw()
    expectEqual(redrawn, 1, "its plates drawn again when it asks")
end)

test("a nameplate addon that errors is counted, and the game's plate is used meanwhile", function()
    local ns = createAddon()
    local savedHandler, caught = geterrorhandler, 0
    geterrorhandler = function()
        return function()
            caught = caught + 1
        end
    end
    OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "BrokenPlates",
        by = "BrokenPlates",
        providers = {
            nameplates = {
                getPlate = function()
                    error("broken")
                end,
            },
        },
    })
    local plate = { UnitFrame = { healthBar = createRegion(false) } }
    expectEqual(ns.NameplateAnchors.find(plate, "nameplate1").frame == plate.UnitFrame, true, "the game's plate")
    expectEqual(caught, 1, "the error said")
    geterrorhandler = savedHandler
end)

---An addon tracking reagents to gather: its sections, how often it was asked, the clicks it got
local function registerGatherer(sections)
    local gatherer = { asked = 0, clicks = {} }
    gatherer.sections = sections
    OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "Gatherer",
        by = "Gatherer",
        label = "Gatherer",
        providers = {
            tracker = {
                start = function(onChange)
                    gatherer.onChange = onChange
                end,
                getSections = function()
                    gatherer.asked = gatherer.asked + 1
                    return gatherer.sections
                end,
                onClick = function(sectionId, lineId, mouseButton)
                    gatherer.clicks[#gatherer.clicks + 1] = tostring(sectionId)
                        .. ","
                        .. tostring(lineId)
                        .. ","
                        .. mouseButton
                end,
            },
        },
    })
    return gatherer
end

test("another addon's tracker sections: checked and copied", function()
    local ns = createAddon()
    local manyLines = {}
    for index = 1, 30 do
        manyLines[index] = { text = "Line " .. index }
    end
    registerGatherer({
        {
            id = "smelting",
            title = "Smelting |cffff0000red|r",
            lines = {
                { id = 2770, text = "Copper Ore", have = 3.7, need = 10, itemId = 2770 },
                { text = string.rep("x", 300), have = -4, need = 2 },
                { text = "Nothing needed", have = 5, need = 0 },
                { text = "Done by its addon", isDone = true, icon = "Interface\\Icons\\INV_Ore_Copper_01" },
                { text = "A bad icon", icon = "|TInterface\\Icons\\X:0|t" },
                { have = 1, need = 2 }, -- no text: left out
                "not a line",
            },
        },
        { title = "No id: its title is its id", lines = manyLines },
        { id = "untitled", lines = {} }, -- no title: left out
    })
    local shown = ns.TrackerSections.getShown()
    expectEqual(#shown, 2, "the sections with a title")
    local first = shown[1].section
    expectEqual(first.title, "Smelting ||cffff0000red||r", "its title plain text")
    expectEqual(shown[1].key, "Gatherer:smelting", "its fold kept by the addon's id and its own")
    expectEqual(#first.lines, 5, "the lines with a text")
    local ore = first.lines[1]
    expectEqual(ore.have .. "/" .. ore.need .. " " .. tostring(ore.isDone), "3/10 false", "counts whole numbers")
    expectEqual(#first.lines[2].text, 120, "a long text cut")
    expectEqual(first.lines[2].have, 0, "a count below zero is none")
    expectEqual(first.lines[3].need, nil, "nothing needed: no count")
    expectEqual(first.lines[4].isDone and first.lines[4].icon ~= nil, true, "done as its addon says, its icon")
    expectEqual(first.lines[5].icon, nil, "an escape code is no icon")
    expectEqual(shown[2].section.id, "No id: its title is its id", "a section without an id: its title")
    expectEqual(#shown[2].section.lines, 20, "at most twenty lines")
end)

test("another addon's tracker sections: drawn under the quests, asked only after a change, clicked", function()
    local ns = createAddon()
    local gatherer = registerGatherer({
        {
            id = "smelting",
            title = "Smelting",
            lines = {
                { id = 2770, text = "Copper Ore", have = 3, need = 10, icon = 135232 },
                { text = "Tin Ore", have = 4, need = 4 },
            },
        },
    })
    createModule(ns, "TrackerSections")
    expectEqual(type(gatherer.onChange), "function", "started at login")
    ns.Tracker.create()
    ns.Tracker.refresh()
    local function readLines()
        local texts = {}
        for _, line in ipairs(ns.Tracker.getDrawnLines()) do
            texts[#texts + 1] = line.left .. "|" .. line.right
        end
        return table.concat(texts, ";")
    end
    expectEqual(readLines(), "Smelting|1;|cffffd1003/10|r Copper Ore|;4/4 Tin Ore|", "a heading and its lines")
    local asked = gatherer.asked
    ns.Tracker.refresh()
    ns.Tracker.refresh()
    expectEqual(gatherer.asked, asked, "drawn again for nothing new: not asked")
    gatherer.sections[1].lines[1].have = 10
    gatherer.onChange()
    expectEqual(gatherer.asked, asked + 1, "asked again once it said something changed")
    expectEqual(readLines():find("10/10 Copper Ore", 1, true) ~= nil, true, "and drawn: " .. readLines())
    -- A line's click goes to its addon; the heading folds it
    local drawn = ns.Tracker.getDrawnLines()
    drawn[2].row:GetScript("OnClick")(drawn[2].row, "LeftButton")
    drawn[3].row:GetScript("OnClick")(drawn[3].row, "LeftButton") -- (no id: no click)
    drawn[1].row:GetScript("OnClick")(drawn[1].row, "RightButton")
    expectEqual(table.concat(gatherer.clicks, ";"), "smelting,2770,LeftButton;smelting,nil,RightButton", "clicks")
    drawn[1].row:GetScript("OnClick")(drawn[1].row, "LeftButton")
    expectEqual(readLines(), "+ Smelting|", "folded")
    expectEqual(ns.settings.collapsedTrackerSections["Gatherer:smelting"], true, "kept with the settings")
end)

test(
    "EllesmereUI's own nameplates: OneMoreQuest's parts stand on them, a unit it has no plate for stays the game's",
    function()
        local ns = createAddon()
        local isShown = true
        local plate = createRegion(true, {
            IsShown = function()
                return isShown
            end,
        })
        plate.health, plate.name = createRegion(true), createRegion(false)
        _G.EllesmereNameplates_NS = { plates = { nameplate1 = plate } }
        createModule(ns, "NameplateAnchors") -- (started: it watches for plates of its own)
        local integration = ns.Integrations.get("EllesmereUINameplates")
        expectEqual(ns.Integrations.getState(integration), "active", "in play while it keeps its plates")
        local gamePlate = { UnitFrame = { healthBar = createRegion(false), name = createRegion(false) } }
        local found = ns.NameplateAnchors.find(gamePlate, "nameplate1")
        expectEqual(found.isHost and found.frame == plate, true, "on its plate")
        expectEqual(found.bar == plate.health and found.name == plate.name, true, "its health bar and its name")
        expectEqual(
            ns.NameplateAnchors.find(gamePlate, "nameplate2").isHost,
            false,
            "a unit it has no plate for: the game's"
        )
        isShown = false
        expectEqual(ns.NameplateAnchors.find(gamePlate, "nameplate1").isHost, false, "its plate hidden: the game's")
        _G.EllesmereNameplates_NS = nil
        expectEqual(ns.Integrations.getState(integration), "absent", "without EllesmereUI: its addon not enabled")
    end
)
