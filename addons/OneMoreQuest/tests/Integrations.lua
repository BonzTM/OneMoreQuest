-- Tests: other addons: compatibility providers, QuestieDB, TomTom, Questie, Spoken.

test("the waypoint follows the focused quest through TomTom, and goes when it is switched off", function()
    local ns, state = createAddon()
    setQuest(state, 201, false, { killObjective(5, 12) })
    local added, removed = {}, 0
    TomTom = {
        AddWaypoint = function(_, uiMapId, x, y, options)
            added[#added + 1] = options.title
            return "waypoint" .. #added
        end,
        RemoveWaypoint = function()
            removed = removed + 1
        end,
    }
    ns.settings.shouldWaypointFocused = true
    ns.Tracker.create()
    ns.Focus.set(201)
    ns.Tracker.refresh()
    expectEqual(#added, 1, "one waypoint, however often the tracker is drawn")
    expectEqual(added[1], ns.Model.compose().groups[1].entries[1].title, "named after the quest")
    ns.settings.shouldWaypointFocused = false
    ns.Tracker.refresh()
    expectEqual(removed, 1, "switched off, its waypoint is taken away")
    TomTom = nil
end)

test("with Questie running, the player is asked once whether to turn it off", function()
    local ns = createAddon()
    local shown, disabled, reloaded
    C_AddOns = {
        IsAddOnLoaded = function(name)
            return name == "Questie"
        end,
        DisableAddOn = function(name)
            disabled = name
        end,
    }
    StaticPopupDialogs, StaticPopup_Show = {}, function(name)
        shown = name
    end
    ReloadUI = function()
        reloaded = true
    end
    ns.Integrations.get("Questie").ask()
    expectEqual(shown ~= nil, true, "asked")
    StaticPopupDialogs[shown].OnAccept()
    expectEqual(disabled, "Questie", "Questie, not QuestieDB, is turned off")
    expectEqual(reloaded, true, "and the game reloads so it takes effect")
    expectEqual(ns.Integrations.get("Questie").shouldAsk(), false, "not asked again")
    C_AddOns, StaticPopupDialogs, StaticPopup_Show, ReloadUI = nil, nil, nil, nil
end)

test("Spoken's place story and its tab stand beside the docked window, not over it", function()
    local ns = createAddon()
    local isLoaded = ns.isAddOnLoaded
    ns.isAddOnLoaded = function(name)
        return name == "Spoken_Places" or isLoaded(name)
    end
    local function makeFrame(right, width)
        local frame = { points = {}, right = right, width = width or 100, isShown = true }
        function frame:ClearAllPoints()
            self.points = {}
        end
        function frame:SetPoint(point, relative)
            self.points[#self.points + 1] = { point, relative }
        end
        function frame:GetRight()
            return self.right
        end
        function frame:GetWidth()
            return self.width
        end
        function frame:GetEffectiveScale()
            return 1
        end
        function frame:IsShown()
            return self.isShown
        end
        function frame:Show()
            self.isShown = true
        end
        function frame:Hide()
            self.isShown = false
        end
        function frame:SetShown(isShown)
            self.isShown = isShown == true
        end
        return frame
    end
    local saved = { _G.OneMoreQuestLog, _G.WorldMapFrame, _G.UIParent, hooksecurefunc, _G.SpokenPlaces }
    local window, map, screen = makeFrame(1500), makeFrame(1000), makeFrame(2000)
    local panel, tab = makeFrame(nil, 380), makeFrame(nil, 40)
    _G.OneMoreQuestLog, _G.WorldMapFrame, _G.UIParent = window, map, screen
    _G.SpokenPlacesPanel, _G.SpokenPlacesPanelToggle = panel, tab
    tab.isShown = false
    -- Spoken's own folding, as its tab and close button call it: the story shows unless folded
    local places = { isCollapsed = false }
    function places:RefreshPanel()
        panel:SetShown(not self.isCollapsed)
        tab:SetShown(self.isCollapsed)
    end
    function places:SetMapPanelCollapsed(isCollapsed)
        self.isCollapsed = isCollapsed
        self:RefreshPanel()
    end
    _G.SpokenPlaces = places
    hooksecurefunc = function(target, method, after)
        local original = target[method]
        target[method] = function(...)
            original(...)
            after(...)
        end
    end
    ns.Integrations.get("Spoken_Places").providers.moments.onDockChanged(true)
    expectEqual(tab.points[1][2], window, "the tab down the window's edge")
    expectEqual(
        panel.points[1][1] .. tostring(panel.points[1][2] == window),
        "TOPLEFTtrue",
        "room on the right: the story beside the window"
    )
    -- Spoken places them on the map's edge again: moved on at once
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", map)
    expectEqual(panel.points[#panel.points][2], window, "placed again by Spoken, moved beside the window again")
    -- No room right of the window: the story waits on its tab, the map uncovered, Spoken's setting untouched
    screen.right = 1600
    ns.Integrations.get("Spoken_Places").providers.moments.onDockChanged(true)
    expectEqual(tostring(panel:IsShown()) .. " " .. tostring(tab:IsShown()), "false true", "no room: folded to its tab")
    expectEqual(places.isCollapsed, false, "Spoken's own folding choice is left as it was")
    places:RefreshPanel() -- Spoken shows it again as the map changes: folded again
    expectEqual(panel:IsShown(), false, "shown again by Spoken unasked: folded again")
    -- The player opens it with its tab: over the map's right side, never over the window
    places:SetMapPanelCollapsed(false)
    expectEqual(panel:IsShown(), true, "opened by the player: shown")
    expectEqual(
        panel.points[1][1] .. tostring(panel.points[1][2] == map),
        "TOPRIGHTtrue",
        "no room: over the map's right side"
    )
    places:RefreshPanel()
    expectEqual(panel:IsShown(), true, "and it stays open as the map changes")
    places:SetMapPanelCollapsed(true)
    expectEqual(tostring(panel:IsShown()) .. " " .. tostring(tab:IsShown()), "false true", "closed again: its tab")
    -- The window undocked: back on the map's edge
    ns.Integrations.get("Spoken_Places").providers.moments.onDockChanged(false)
    expectEqual(tab.points[1][2], map, "undocked: the tab on the map's edge again")
    -- Switched off while docked: Spoken's frames are its own again at once, and stay where Spoken puts them
    screen.right = 3000
    ns.Integrations.get("Spoken_Places").providers.moments.onDockChanged(true)
    expectEqual(tab.points[1][2], window, "docked: beside the window")
    ns.Integrations.setEnabled("Spoken_Places", false)
    expectEqual(tab.points[1][2], map, "switched off: back on the map's edge")
    panel:SetPoint("TOPLEFT", map)
    expectEqual(panel.points[#panel.points][2], map, "and left where Spoken puts it")
    ns.Integrations.setEnabled("Spoken_Places", true)
    ns.isAddOnLoaded = isLoaded
    _G.OneMoreQuestLog, _G.WorldMapFrame, _G.UIParent, hooksecurefunc, _G.SpokenPlaces =
        saved[1], saved[2], saved[3], saved[4], saved[5]
    _G.SpokenPlacesPanel, _G.SpokenPlacesPanelToggle = nil, nil
end)

---@return string status What an integration's row in the settings says of it now, by its id ("" when nothing)
local function getStatusOf(ns, id)
    return ns.Integrations.getStatus(ns.Integrations.get(id)) or ""
end

---Registers an integration giving one kind: a provider with these functions, for that addon
local function registerFake(ns, id, kind, provider, extra)
    local descriptor = { id = id, label = id, addon = id, about = id .. " helps.", providers = { [kind] = provider } }
    for key, value in pairs(extra or {}) do
        descriptor[key] = value
    end
    return ns.Integrations.register(descriptor)
end

---The game's error handler, catching what it is given; and the addons that count as loaded
local function catchErrors(loaded)
    local savedHandler, caught = geterrorhandler, {}
    geterrorhandler = function()
        return function(problem)
            caught[#caught + 1] = tostring(problem)
        end
    end
    _G.C_AddOns = _G.C_AddOns or {}
    _G.C_AddOns.IsAddOnLoaded = function(name)
        return loaded[name] == true
    end
    return caught, function()
        geterrorhandler, _G.C_AddOns.IsAddOnLoaded = savedHandler, nil
    end
end

test("integrations: each runs only while its addon is loaded, and one failing stops no other", function()
    local ns = createAddon()
    local calls = {}
    registerFake(ns, "BrokenAddon", "moments", {
        onDockChanged = function()
            error("broken")
        end,
    })
    registerFake(ns, "LoadedAddon", "moments", {
        onDockChanged = function(isDocked)
            calls.loaded = isDocked
        end,
    })
    registerFake(ns, "MissingAddon", "moments", {
        onDockChanged = function()
            calls.missing = true
        end,
    })
    local caught, restore = catchErrors({ LoadedAddon = true, BrokenAddon = true })
    ns.Integrations.notify("moments", "onDockChanged", true)
    expectEqual(calls.loaded, true, "the loaded addon's provider ran")
    expectEqual(calls.missing, nil, "the missing addon's did not")
    expectEqual(
        #caught == 1 and caught[1]:find("broken", 1, true) ~= nil,
        true,
        "the failure went to the error handler"
    )
    expectEqual(caught[1]:find("BrokenAddon", 1, true) ~= nil, true, "naming the integration")
    restore()
end)

test("integrations: switched off by the player, stopped after errors, switched on again", function()
    local ns = createAddon()
    local calls = 0
    registerFake(ns, "Flaky", "moments", {
        onLoginSettled = function()
            calls = calls + 1
            error("flaky")
        end,
    })
    local caught, restore = catchErrors({ Flaky = true })
    local flaky = ns.Integrations.get("Flaky")
    expectEqual(ns.Integrations.getState(flaky), "active", "in play while its addon is loaded")
    ns.Integrations.setEnabled("Flaky", false)
    expectEqual(ns.Integrations.getState(flaky), "off", "switched off")
    ns.Integrations.notify("moments", "onLoginSettled")
    expectEqual(calls, 0, "never called while off")
    expectEqual(ns.settings.integrations.Flaky.isOn, false, "the choice kept with the settings")
    ns.Integrations.setEnabled("Flaky", true)
    expectEqual(ns.settings.integrations.Flaky, nil, "back at its default: nothing kept")
    for _ = 1, 7 do
        ns.Integrations.notify("moments", "onLoginSettled")
    end
    expectEqual(calls, 5, "five errors, then no more calls")
    expectEqual(ns.Integrations.getState(flaky), "stopped", "stopped after its errors")
    expectEqual(#caught, 5, "each error reported")
    ns.Integrations.setEnabled("Flaky", true)
    expectEqual(ns.Integrations.getState(flaky), "active", "switched on again: another chance")
    restore()
end)

test(
    "integrations: a kind's providers in order, the player's first; a pick kind gives one; bad ones refused",
    function()
        local ns = createAddon()
        ns.Integrations.defineKind("testChain", { policy = "chain", required = { "answer" } })
        ns.Integrations.defineKind("testPick", { policy = "pick" })
        local function answer(value)
            return {
                answer = function()
                    return value
                end,
            }
        end
        registerFake(ns, "Second", "testChain", answer("second"))
        registerFake(ns, "First", "testChain", { order = 10, answer = answer("first").answer })
        registerFake(ns, "Silent", "testChain", { order = 1, answer = answer(nil).answer })
        local _, restore = catchErrors({ First = true, Second = true, Silent = true, PickA = true, PickB = true })
        expectEqual(
            ns.Integrations.ask("testChain", "answer"),
            "first",
            "the first real answer, in the providers' order"
        )
        ns.settings.integrationOrder = { testChain = { "Second" } }
        ns.Integrations.handleChange()
        expectEqual(ns.Integrations.ask("testChain", "answer"), "second", "the player's order first")
        registerFake(ns, "PickA", "testPick", {})
        registerFake(ns, "PickB", "testPick", {})
        expectEqual(#ns.Integrations.getActive("testPick"), 1, "a pick kind: one at a time")
        local printed = {}
        local print = ns.print
        ns.print = function(message)
            printed[#printed + 1] = message
        end
        expectEqual(
            registerFake(ns, "Lacking", "testChain", {}),
            false,
            "a provider lacking what its kind needs: refused"
        )
        expectEqual(registerFake(ns, "First", "testPick", {}), false, "an id taken: refused")
        expectEqual(#printed, 2, "each said once in chat")
        ns.print = print
        restore()
    end
)

test("the integrations in play are those whose addon is loaded, and each says whether it is used", function()
    local ns = createAddon()
    _G.C_AddOns = _G.C_AddOns or {}
    _G.C_AddOns.IsAddOnLoaded = function(name)
        return name == "QuestieDB" or name == "Spoken_Places" or name == "WowfCZ"
    end
    _G.WowfCZ_QuestData, _G.WowfCZ_DB = {}, {}
    ns.settings.language = "en"
    ns.QuestText.start()
    local labels = {}
    for _, integration in ipairs(ns.Integrations.getAll()) do
        local state = ns.Integrations.getState(integration)
        if integration.about and state ~= "waiting" and state ~= "absent" and state ~= "replaced" then
            labels[#labels + 1] = integration.label
        end
    end
    table.sort(labels)
    expectEqual(
        table.concat(labels, ", "),
        "Questie (party), QuestieDB, Spoken Places, WoWF.cz",
        "the loaded addons OneMoreQuest has an integration for, and no others"
    )
    expectEqual(getStatusOf(ns, "WowfCZ"):find(ns.L("In use."), 1, true), nil, "not used in English")
    expectEqual(getStatusOf(ns, "WowfCZ"):find("Čeština", 1, true) ~= nil, true, "it says when it is used: in Czech")
    ns.Locale.setLanguage("cs")
    expectEqual(getStatusOf(ns, "WowfCZ"):find(ns.L("In use."), 1, true) ~= nil, true, "in Czech: in use")
    _G.WowfCZ_DB.enabled = false
    expectEqual(
        getStatusOf(ns, "WowfCZ"):find(ns.L("Switched off in its own settings."), 1, true) ~= nil,
        true,
        "switched off in WoWF.cz: said so"
    )
    -- The page draws in both languages
    ns.Log.create()
    ns.MapDock.create()
    ns.Log.toggle()
    for index, section in ipairs(ns.SettingsPage.SECTIONS) do
        if section.kind == "about" then
            ns.Log.openSettings(index)
            ns.Log.refresh()
            ns.Locale.setLanguage("en")
            ns.Log.refresh()
        end
    end
    _G.WowfCZ_QuestData, _G.WowfCZ_DB, _G.C_AddOns.IsAddOnLoaded = nil, nil, nil
end)

test("QuestieDB's drop corrections apply on top of the Wowhead rates, up to the flavor's expansion", function()
    local ns = createAddon()
    LibQuestieDB.Support.Get = (function(original)
        return function(name)
            if name == "QuestieClassicItemDrops" then
                return { wowheadData = "return { [725] = { [98] = 40, [117] = 30 }, [4054] = { [5] = 100 } }" }
            elseif name == "QuestieItemDropCorrections" then
                return {
                    Era = { [725] = { [98] = -1, [117] = -2 }, [4054] = { [5] = 20 }, [9999] = { [7] = 50 } },
                    Tbc = { [4054] = { [5] = 60 } }, -- a later expansion's: not for Classic rules
                }
            elseif name == "DropDB" then
                return { correctionKeys = { WOWHEAD = -1, PSERVER = -2 } }
            elseif name == "Expansions" then
                return { Era = 1, Classic = 1, Tbc = 2, Wotlk = 3, Cata = 4, MoP = 5, Current = 1 }
            end
            return original(name)
        end
    end)(LibQuestieDB.Support.Get)
    expectEqual(ns.Database.getItemDropChance(4054, 5), 0.2, "a rate checked by hand replaces Wowhead's")
    expectEqual(ns.Database.getItemDropChance(725, 98), 0.4, "marked as Wowhead's: Wowhead's rate stays")
    expectEqual(
        ns.Database.getItemDropChance(725, 117),
        0.3,
        "marked as the server's: Wowhead's rate stays (no server table here)"
    )
    expectEqual(ns.Database.getItemDropChance(9999, 7), 0.5, "a drop only the corrections know is added")
end)

test(
    "a QuestieDB with GetLibQuestieDB is asked for its library once, by name and contract, and its global never read",
    function()
        local asked = {}
        GetLibQuestieDB = function(contract, addonName)
            asked[#asked + 1] = { contract = contract, addonName = addonName }
            return LibQuestieDB -- (the fake game's, made just before the addon's files load)
        end
        local isFine, problem = pcall(function()
            local ns = createAddon()
            expectEqual(#asked, 1, "asked once")
            expectEqual(asked[1].contract, 6, "for contract 6")
            expectEqual(asked[1].addonName, "OneMoreQuest", "naming the addon")
            LibQuestieDB = nil -- the global gone: what the addon was given still answers
            expectEqual(ns.Database.isAvailable(), true, "the library it was given is used")
            expectEqual(ns.Database.getQuestField(101, "name") ~= nil, true, "and read from")
            expectEqual(ns.Database.checkContract(), true, "given the library: the contract is supported")
        end)
        GetLibQuestieDB = nil
        if not isFine then
            error(problem, 0)
        end
    end
)

test("a QuestieDB that refuses the contract says why, and OneMoreQuest reads nothing of it", function()
    GetLibQuestieDB = function()
        return nil, "OneMoreQuest needs QuestieDB contract 6; this QuestieDB supports 7 to 9."
    end
    local isFine, problem = pcall(function()
        local ns = createAddon()
        expectEqual(ns.Database.isAvailable(), false, "no library: nothing read")
        local isSupported, reason = ns.Database.checkContract()
        expectEqual(isSupported, false, "refused")
        expectEqual(reason:find("supports 7 to 9", 1, true) ~= nil, true, "in QuestieDB's own words")
    end)
    GetLibQuestieDB = nil
    if not isFine then
        error(problem, 0)
    end
end)

test("QuestieDB's contract is checked, and its source mode shown, on the About line and once in chat", function()
    local ns = createAddon()
    local printed = {}
    ns.print = function(message)
        printed[#printed + 1] = message
    end
    _G.C_AddOns = _G.C_AddOns or {}
    _G.C_AddOns.IsAddOnLoaded = function(name)
        return name == "QuestieDB"
    end
    LibQuestieDB.RequireContract = function(version)
        return version <= 4, version > 4 and "needs contract " .. version or nil
    end
    LibQuestieDB.readMode = "baked"
    expectEqual(ns.Database.checkContract(), true, "contract 4 supported")
    ns.Integrations.notify("moments", "onLoginSettled")
    expectEqual(#printed, 0, "all well: nothing said")
    LibQuestieDB.RequireContract = function()
        return false, "contract 4 is newer than 3"
    end
    ns.Integrations.notify("moments", "onLoginSettled")
    expectEqual(#printed, 1, "too old: said once in chat")
    expectEqual(
        getStatusOf(ns, "QuestieDB"):find("Too old for OneMoreQuest", 1, true) ~= nil,
        true,
        "and on its row in the settings"
    )
    LibQuestieDB.RequireContract = function()
        return true
    end
    LibQuestieDB.readMode = "source"
    LibQuestieDB.ModeIndicator = {
        GetText = function()
            return "QuestieDB: SOURCE MODE (Classic)"
        end,
    }
    expectEqual(
        getStatusOf(ns, "QuestieDB"):find("SOURCE MODE (Classic)", 1, true) ~= nil,
        true,
        "source mode shown in its own words"
    )
    LibQuestieDB.RequireContract, LibQuestieDB.readMode, LibQuestieDB.ModeIndicator, _G.C_AddOns.IsAddOnLoaded =
        nil, nil, nil, nil
end)

test(
    "with Leatrix Maps keeping the map where it was moved, opening the window beside it leaves the map there",
    function()
        local ns = createAddon()
        local savedUpdate, savedAttribute, savedLoaded, savedHook =
            UpdateUIPanelPositions, SetUIPanelAttribute, ns.isAddOnLoaded, hooksecurefunc
        -- The game's window layout puts the map in its usual spot (on opening the map, and when asked)
        local function layOut(frame)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
        end
        UpdateUIPanelPositions, SetUIPanelAttribute = layOut, function() end
        hooksecurefunc = function(target, name, after)
            if type(target) == "string" then -- (a global function: hooksecurefunc("Name", fn))
                target, name, after = _G, target, name
            end
            local original = target[name]
            rawset(target, name, function(...)
                original(...)
                after(...)
            end)
        end
        local function where()
            local _, _, _, x, y = WorldMapFrame:GetPoint(1)
            return x .. "," .. y
        end
        ns.MapDock.create()
        -- Without it: the game's layout places the map, as before
        layOut(WorldMapFrame)
        ns.MapDock.apply()
        expectEqual(where(), "16,-116", "without Leatrix Maps, the game's spot")
        -- With it: the player drags the map; Leatrix Maps anchors it there
        ns.isAddOnLoaded = function(name)
            return name == "Leatrix_Maps" or savedLoaded(name)
        end
        _G.LeaMapsDB = { UnlockMap = "On" }
        ns.Integrations.notify("moments", "onLoginSettled")
        WorldMapFrame:ClearAllPoints()
        WorldMapFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 400, -90)
        WorldMapFrame:StopMovingOrSizing()
        -- Closed and opened again: the game's layout moves it to its spot, and the game's own quest panel (which would
        -- have Leatrix Maps put it back) stays closed
        layOut(WorldMapFrame)
        ns.MapDock.apply()
        expectEqual(where(), "400,-90", "back where the player dragged it")
        UpdateUIPanelPositions, SetUIPanelAttribute, ns.isAddOnLoaded, hooksecurefunc, _G.LeaMapsDB =
            savedUpdate, savedAttribute, savedLoaded, savedHook, nil
        rawset(WorldMapFrame, "StopMovingOrSizing", nil)
        rawset(WorldMapFrame, "SynchronizeDisplayState", nil)
        rawset(WorldMapFrame, "OnFrameSizeChanged", nil)
    end
)

---@return string? plate The plate an integration is listed under, with the page's filter; nil when it is not listed
local function findOnPage(ns, filter, id)
    for _, plate in ipairs(ns.LogSettingsIntegrations.getPlates(filter)) do
        for _, integration in ipairs(plate.integrations) do
            if integration.id == id then
                return plate.title
            end
        end
    end
    return nil
end

test(
    "the Integrations page: plates by what they give, a filter by where they stand, a switch, which is first",
    function()
        local ns = createAddon()
        local Page = ns.LogSettingsIntegrations
        local function pricer(price)
            return {
                getPrice = function()
                    return price
                end,
            }
        end
        registerFake(ns, "PricerA", "prices", pricer(100))
        registerFake(ns, "PricerB", "prices", pricer(200))
        registerFake(ns, "Absent", "prices", pricer(300))
        local loaded = { PricerA = true, PricerB = true }
        local _, restore = catchErrors(loaded)
        expectEqual(findOnPage(ns, "all", "PricerA"), "Quest data and worth", "under the plate of what it gives")
        expectEqual(findOnPage(ns, "active", "PricerA") ~= nil, true, "among those on")
        -- One whose addon is not enabled: in the folder alone, off, until the addon is enabled
        expectEqual(ns.Integrations.getState(ns.Integrations.get("Absent")), "absent", "its addon not enabled")
        expectEqual(findOnPage(ns, "all", "Absent"), nil, "not among the rest")
        local function isInFolder(id)
            for _, integration in ipairs(Page.getAbsent()) do
                if integration.id == id then
                    return true
                end
            end
            return false
        end
        expectEqual(isInFolder("Absent"), true, "in the folder")
        expectEqual(isInFolder("TomTom"), true, "as OneMoreQuest's own are, their addons not enabled here")
        expectEqual(Page.countStates().absent, #Page.getAbsent(), "counted apart")
        expectEqual(
            Page.describe(ns.Integrations.get("Absent")),
            "Its addon is not enabled. It switches on by itself once you enable the addon.",
            "its row says so"
        )
        expectEqual(ns.Prices.getAuctionPrice(1), 100, "and it answers nothing")
        loaded.Absent = true
        ns.Integrations.handleChange()
        expectEqual(findOnPage(ns, "active", "Absent") ~= nil, true, "its addon enabled: on by itself")
        expectEqual(isInFolder("Absent"), false, "and out of the folder")
        loaded.Absent = nil
        ns.Integrations.handleChange()
        expectEqual(findOnPage(ns, "all", "OneMoreQuest:Chronicle"), nil, "OneMoreQuest's own sources not listed")
        expectEqual(
            Page.getBadge(ns.Integrations.get("TomTom")),
            "Built in",
            "OneMoreQuest's own, though through the API"
        )
        expectEqual(Page.describe(ns.Integrations.get("PricerA")), "On.", "where it stands")
        -- Several give auction prices: the order shows, and Change asks the other first
        local shared = ns.Integrations.getSharedKinds()[1]
        expectEqual(shared and shared.label, "Auction prices", "two give auction prices")
        expectEqual(Page.describeOrder(shared), "1 PricerA · 2 PricerB", "asked in order")
        Page.changeFirst(shared)
        shared = ns.Integrations.getSharedKinds()[1]
        expectEqual(Page.describeOrder(shared), "1 PricerB · 2 PricerA", "Change: the other first")
        expectEqual(ns.Prices.getAuctionPrice(1), 200, "and asked first")
        -- The row's click switches it off: it moves to Off, and nothing is left to choose between
        Page.switch(ns.Integrations.get("PricerA"))
        expectEqual(findOnPage(ns, "off", "PricerA") ~= nil, true, "switched off")
        expectEqual(Page.describe(ns.Integrations.get("PricerA")), "Switched off.", "its row says so")
        expectEqual(#ns.Integrations.getSharedKinds(), 0, "one left: nothing to choose")
        local counts = Page.countStates()
        expectEqual(
            Page.summarize(),
            counts.active .. " on, 1 off",
            "the overview counts those whose addon is enabled, not the folder's"
        )
        restore()
    end
)

test("the public API: an outside addon's prices are taken checked and copied, a bad descriptor refused", function()
    local ns = createAddon()
    expectEqual(OneMoreQuestAPI.GetInterface(2), nil, "no version 2 yet")
    local api = OneMoreQuestAPI.GetInterface(1)
    api.GetQuest = nil
    expectEqual(type(OneMoreQuestAPI.GetInterface(1).GetQuest), "function", "each caller has its own interface")
    local given = {
        id = "Bridge:Pricer",
        by = "OMQ_Pricer",
        addon = "Pricer",
        label = "Pricer",
        about = "Prices from |cffff0000somewhere|r.",
        providers = {
            prices = {
                getPrice = function(itemId)
                    return itemId == 1 and 123.7 or "a lot"
                end,
            },
        },
    }
    local _, restore = catchErrors({ Pricer = true })
    expectEqual(api.RegisterIntegration(given), true, "registered")
    expectEqual(ns.Prices.getAuctionPrice(1), 123, "a price in whole copper")
    expectEqual(ns.Prices.getAuctionPrice(2), nil, "an answer that is no price counts as none")
    given.providers.prices.getPrice = function()
        return 5
    end
    expectEqual(ns.Prices.getAuctionPrice(1), 123, "what was given is a copy: changing it later changes nothing")
    local bridge = ns.Integrations.get("Bridge:Pricer")
    expectEqual(ns.LogSettingsIntegrations.getBadge(bridge), "Bridge", "a third addon's: a bridge")
    local about = ns.Integrations.getAbout(bridge)
    expectEqual(about:find("||cffff0000", 1, true) ~= nil, true, "its words shown as text, no colour codes")
    -- Refused: a kind OneMoreQuest takes nothing of from outside, no "by", quest texts without a title
    local isTaken, why = api.RegisterIntegration({ id = "X", by = "X", providers = { mapView = {} } })
    expectEqual(isTaken, false, "map view")
    expectEqual(why, "X: OneMoreQuest takes no mapView from other addons", "the reason answered")
    expectEqual(api.GetIntegrationState("X").problem, why, "and kept for its author")
    -- No "by": an addon registering itself; "by = OneMoreQuest" is OneMoreQuest's own alone
    expectEqual(api.RegisterIntegration({ id = "Y", providers = { prices = given.providers.prices } }), true, "no by")
    expectEqual(ns.Integrations.get("Y").by, "Y", "by: its own id")
    local fake = { id = "Fake", by = "OneMoreQuest", providers = { prices = given.providers.prices } }
    expectEqual(api.RegisterIntegration(fake), false, "not built in")
    -- A kind this OneMoreQuest does not know (written for a newer one): left out, the rest taken
    local isTakenNewer, note = api.RegisterIntegration({
        id = "Newer",
        providers = { prices = given.providers.prices, hologram = {} },
    })
    expectEqual(isTakenNewer, true, "taken without the kind it does not know")
    expectEqual(note, "Newer: OneMoreQuest takes no hologram from other addons", "and told what was left out")
    expectEqual(api.GetIntegrationState("Newer").state ~= nil, true, "its state for its author")
    local kinds = table.concat(api.GetKinds(), ",")
    expectEqual(kinds:find("prices", 1, true) ~= nil and kinds:find("mapView", 1, true) == nil, true, kinds)
    local noTitle = { language = "en", isOn = function() end }
    expectEqual(api.RegisterIntegration({ id = "Z", by = "Z", providers = { translation = noTitle } }), false, "title")
    expectEqual(api.RegisterIntegration("Pricer"), false, "not a table")
    expectEqual(ns.Integrations.get("Z"), nil, "nothing of a refused one kept")
    restore()
end)

test("an addon registering itself takes over from OneMoreQuest's own integration with it", function()
    local ns = createAddon()
    local _, restore = catchErrors({ TomTom = true })
    local own = ns.Integrations.get("TomTom")
    local api = OneMoreQuestAPI.GetInterface(1)
    api.RegisterIntegration({
        id = "TomTom",
        by = "TomTom",
        label = "TomTom",
        providers = { waypoints = { set = function() end, clear = function() end } },
    })
    -- Under the same id, as the guide says (its folder name): the addon's own takes the id, OneMoreQuest's moves aside
    local takeover = ns.Integrations.get("TomTom")
    expectEqual(takeover ~= own and takeover.by == "TomTom", true, "the addon's own holds its folder's id")
    expectEqual(own.id, "OneMoreQuest:TomTom", "OneMoreQuest's own keeps an id of its own")
    expectEqual(ns.Integrations.getState(own), "replaced", "and stands aside")
    ns.Integrations.setEnabled("TomTom", false)
    expectEqual(ns.Integrations.getState(own) ~= "replaced", true, "its own switched off: OneMoreQuest's comes back")
    -- Under an id of its own: the same
    api.RegisterIntegration({
        id = "TomTom:Own",
        by = "TomTom",
        label = "TomTom",
        providers = {
            waypoints = {
                menuLabel = "Set a |TInterface\\Icons\\X:0|t waypoint",
                set = function()
                    return "handle"
                end,
                clear = function() end,
            },
        },
    })
    expectEqual(ns.Integrations.getState(own), "replaced", "OneMoreQuest's own stands aside")
    expectEqual(findOnPage(ns, "all", "OneMoreQuest:TomTom"), nil, "OneMoreQuest's own not listed")
    expectEqual(findOnPage(ns, "all", "TomTom:Own") ~= nil, true, "the addon's own listed")
    expectEqual(ns.LogSettingsIntegrations.getBadge(ns.Integrations.get("TomTom:Own")), "Its own", "badged its own")
    expectEqual(ns.Waypoints.getMenuLabel(), "Set a ||TInterface\\Icons\\X:0||t waypoint", "the addon's own words")
    ns.Integrations.setEnabled("TomTom:Own", false)
    expectEqual(ns.Integrations.getState(own) ~= "replaced", true, "its own switched off: OneMoreQuest's comes back")
    -- Its own in place but not in play (waiting, stopped): OneMoreQuest's carries on rather than leave no arrow
    ns.Integrations.setEnabled("TomTom:Own", true)
    ns.Integrations.get("TomTom:Own").detect = function()
        return false
    end
    ns.Integrations.handleChange()
    expectEqual(ns.Integrations.getState(own) ~= "replaced", true, "its own waiting: OneMoreQuest's carries on")
    restore()
end)

test("an outside translation and its narration: started when they come late, their answers checked", function()
    local ns = createAddon()
    ns.QuestText.start()
    local started, played = 0, nil
    OneMoreQuestAPI.GetInterface(1).RegisterIntegration({
        id = "EnglishPlus",
        by = "EnglishPlus",
        label = "English Plus",
        providers = {
            translation = {
                language = "en",
                start = function()
                    started = started + 1
                end,
                isOn = function()
                    return true
                end,
                getTitle = function(questId, english)
                    return questId == 1 and ("Better " .. english) or { "not a title" }
                end,
            },
            voice = {
                isOn = function()
                    return true
                end,
                hasRecording = function()
                    return true
                end,
                getState = function()
                    return "shouting", 1.5
                end,
                play = function(questId)
                    played = questId
                end,
                queue = function() end,
                stop = function() end,
            },
        },
    })
    expectEqual(started, 1, "started as it came, after login")
    expectEqual(ns.QuestText.getTitle(1, "Hello"), "Better Hello", "its title")
    expectEqual(ns.QuestText.getTitle(2, "Hello"), "Hello", "an answer that is no text: the game's own")
    local voice, owner = ns.QuestText.getVoice()
    expectEqual(voice ~= nil and owner.label, "English Plus", "its narration, under its name")
    expectEqual(ns.QuestText.getVoiceState(7), "idle", "a state it does not know is taken as idle")
    voice.play(7)
    expectEqual(played, 7, "the narration plays as asked")
end)

test("the public API's readings are copies, its news comes after the change, a failing listener is let go", function()
    local _, state = createAddon()
    setQuest(state, 201, false, { killObjective(5, 12) })
    local api = OneMoreQuestAPI.GetInterface(1)
    local quest = api.GetQuest(201)
    expectEqual(quest.objectives[1].have .. "/" .. quest.objectives[1].need, "5/12", "the objective's counts")
    quest.objectives[1].have = 99
    expectEqual(api.GetQuest(201).objectives[1].have, 5, "a copy: OneMoreQuest's own unchanged")
    expectEqual(api.GetQuest(999), nil, "a quest not in the log")
    expectEqual(api.GetTrackedQuests()[1], 201, "tracked")
    expectEqual(select("#", api.GetQuestColor(201)), 3, "its colour")
    local heard, failures = {}, 0
    api.On("FOCUS_CHANGED", function(questId)
        heard[#heard + 1] = questId or "none"
    end)
    local handle = api.On("FOCUS_CHANGED", function()
        failures = failures + 1
        error("broken listener")
    end)
    local isFine, problem = pcall(api.On, "NOT_AN_EVENT", print)
    expectEqual(isFine, false, "an event OneMoreQuest does not tell: an error at the caller's line")
    expectEqual(tostring(problem):find("FOCUS_CHANGED", 1, true) ~= nil, true, "naming those it tells")
    local _, restore = catchErrors({})
    expectEqual(api.FocusQuest(999), false, "only a quest of the log is focused")
    for _ = 1, 3 do
        api.FocusQuest(201)
        api.FocusQuest(nil)
    end
    expectEqual(table.concat(heard, ","), "201,none,201,none,201,none", "each change told")
    expectEqual(failures, 5, "a listener failing five times is no longer called")
    api.Off(handle)
    restore()
end)

---Runs the public API's redraw, as each redraw of everything does
local function refreshPublicAPI(ns)
    for _, module in ipairs(ns.getModules()) do
        if module.name == "PublicAPI" then
            module.refresh()
        end
    end
end

test(
    "the public API's other calls: what a creature is wanted for, where a quest leads, a waypoint, tracked news",
    function()
        local ns, state = createAddon()
        setQuest(state, 201, false, { killObjective(5, 12) })
        local api = OneMoreQuestAPI.GetInterface(1)
        ns.UnitTooltip.compose = function()
            return {
                {
                    questId = 201,
                    lines = {
                        { kind = "kill", label = "Roadside Bandit", fulfilled = 5, required = 12, isDone = false },
                    },
                },
            }
        end
        local wants = api.GetCreatureWants(1)
        expectEqual(#wants == 1 and wants[1].have .. "/" .. wants[1].need, "5/12", "the kill it counts for")
        wants[1].have = 99
        expectEqual(api.GetCreatureWants(1)[1].have, 5, "a copy: OneMoreQuest's own unchanged")
        expectEqual(#api.GetCreatureWants("a bandit"), 0, "no creature: nothing")
        local places = api.GetQuestPlaces(201)
        local first = places[1]
        expectEqual(first ~= nil and type(first.uiMapId) == "number", true, "where it leads, on a map")
        expectEqual(first.x >= 0 and first.x <= 1 and first.y >= 0 and first.y <= 1, true, "in the map's own fractions")
        expectEqual(#api.GetQuestPlaces(999), 0, "a quest not in the log leads nowhere")
        local added = {}
        TomTom = {
            AddWaypoint = function(_, _, _, _, options)
                added[#added + 1] = options.title
                return "waypoint"
            end,
            RemoveWaypoint = function() end,
        }
        expectEqual(api.SetWaypoint(201), true, "a waypoint set")
        expectEqual(#added, 1, "on the arrow addon in play")
        expectEqual(api.SetWaypoint(999), false, "none for a quest not in the log")
        expectEqual(api.ShowQuestOnMap(999), false, "no map for a quest not in the log")
        TomTom = nil
        local heard = 0
        api.On("TRACKED_CHANGED", function()
            heard = heard + 1
        end)
        refreshPublicAPI(ns)
        refreshPublicAPI(ns)
        expectEqual(heard, 1, "told once for what is tracked, not again at every redraw")
        setQuest(state, 202, false, { killObjective(1, 3) })
        refreshPublicAPI(ns)
        expectEqual(heard, 2, "told again when another quest is tracked")
    end
)

test("other addons' quest history, group news and window moments: taken checked, read and told", function()
    local ns = createAddon()
    local api = OneMoreQuestAPI.GetInterface(1)
    local docked
    local isRegistered = api.RegisterIntegration({
        id = "Diary",
        by = "Diary",
        label = "Diary",
        providers = {
            history = {
                getCompletions = function()
                    return {
                        { questId = 201, turnedInAt = 1000, playerLevel = 12, secret = "kept out" },
                        { questId = "not a quest" },
                        "not a record",
                    }
                end,
                getLevelUps = function()
                    return { { level = 12, at = 900 }, { level = "twelve" } }
                end,
            },
            announce = {
                announces = function(kind)
                    return kind == "ready"
                end,
            },
            moments = {
                placesMap = function()
                    return 1
                end,
                onDockChanged = function(isDocked)
                    docked = isDocked
                end,
            },
        },
    })
    expectEqual(isRegistered, true, "registered")
    ns.History.invalidate()
    local found
    for _, entry in ipairs(ns.Chronicle.getEntries()) do
        found = entry.questId == 201 and entry or found
    end
    expectEqual(
        found ~= nil and found.turnedInAt == 1000 and found.playerLevel == 12,
        true,
        "its hand-in, in the history"
    )
    expectEqual(found.secret, nil, "only what a record holds")
    expectEqual(ns.History.getLevelUps()[1].level, 12, "its level-ups, the bad one left out")
    expectEqual(ns.Compatibility.isAnnouncedByAddOn("ready"), true, "it announces quests ready to hand in")
    expectEqual(ns.Compatibility.isAnnouncedByAddOn("objective"), false, "and not objectives")
    expectEqual(ns.Compatibility.isMapPlacedByAddOn(), true, "any answer Lua reads as yes is a yes (1)")
    ns.Integrations.notify("moments", "onDockChanged", true)
    expectEqual(docked, true, "told of the window docking beside the map")
    local noRecords = { id = "Empty", by = "Empty", providers = { history = {} } }
    expectEqual(api.RegisterIntegration(noRecords), false, "a history without its completions is refused")
end)
