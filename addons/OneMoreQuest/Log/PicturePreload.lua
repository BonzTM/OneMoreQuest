local _, ns = ...

-- The quest window's pictures, asked for while the game loads. The game reads a picture from the disk only while a
-- region showing it is shown (its own map keeps its tiles shown at alpha 0 until each is loaded); the window, drawn at
-- its first opening, waited on every one of them. So the window notes the pictures it showed at its first opening
-- of a session, and at the next login a tiny unseen frame shows them all from the loading screen on, until the window
-- first opens and holds them itself.
local PicturePreload = {}
ns.LogPicturePreload = PicturePreload

local State = ns.LogState
local MAX_PICTURES = 120 -- (the window's own art and the pictures of a page: a few dozen; a guard)
local NOTE_DELAY_SECONDS = 3 -- after the first opening: its page drawn and its pictures loaded

local holder -- the unseen frame that shows the pictures to load; let go of once the window has opened
local isHeld, isHooked, isNoted = false, false, false -- done once each: pictures asked for, window watched, noted

---@return number|string|nil picture A texture's picture: its file's number, else its path
local function readPicture(texture)
    local fileId = texture.GetTextureFileID and texture:GetTextureFileID()
    if type(fileId) == "number" and fileId > 0 then
        return fileId
    end
    local picture = texture:GetTexture()
    return (type(picture) == "number" and picture > 0 or type(picture) == "string" and picture ~= "") and picture or nil
end

---Adds the pictures a frame's shown textures show, and its children's, each once.
local function collectPictures(frame, pictures, isListed)
    for _, region in ipairs({ frame:GetRegions() }) do
        if #pictures >= MAX_PICTURES then
            return
        end
        if region:GetObjectType() == "Texture" and region:IsShown() then
            local picture = readPicture(region)
            if picture and not isListed[picture] then
                isListed[picture] = true
                pictures[#pictures + 1] = picture
            end
        end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child:IsShown() then
            collectPictures(child, pictures, isListed)
        end
    end
end

---Notes what the window shows now, for the next login: the pictures of its first opening this session.
function PicturePreload.noteWindow()
    local frame = State.frame
    if not frame or not frame:IsShown() then
        return
    end
    local pictures = {}
    collectPictures(frame, pictures, {})
    if #pictures > 0 then
        ns.settings.preloadPictures = pictures
    end
end

---Lets go of the pictures asked for at login: the window, open, shows (and so holds) what it needs.
local function releaseHolder()
    if not holder then
        return
    end
    holder:Hide()
    for _, texture in ipairs(holder.textures) do
        texture:SetTexture(nil)
    end
    holder = nil
end

---The window opened: what it shows is noted a moment later (once, the first opening of the session), and the
---pictures held since login are let go.
local function handleWindowShown()
    if State.isWarming then
        return -- (the warm-up's unseen opening)
    end
    releaseHolder()
    if isNoted or not C_Timer then
        return
    end
    isNoted = true
    C_Timer.After(NOTE_DELAY_SECONDS, PicturePreload.noteWindow)
end

---Shows every picture the window showed at its last first opening, unseen: a 1 pixel frame at alpha 0 in the
---screen's corner, one texture each, shown from now (the loading screen) until the window opens.
local function holdPictures()
    local pictures = ns.settings.preloadPictures
    if isHeld or type(pictures) ~= "table" or #pictures == 0 or not UIParent then
        return
    end
    isHeld = true
    holder = CreateFrame("Frame", nil, UIParent)
    holder:SetFrameStrata("BACKGROUND")
    holder:SetSize(1, 1)
    holder:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    holder:SetAlpha(0)
    holder:EnableMouse(false)
    holder.textures = {}
    for index = 1, math.min(#pictures, MAX_PICTURES) do
        local picture = pictures[index]
        if type(picture) == "number" or type(picture) == "string" then
            local texture = holder:CreateTexture(nil, "BACKGROUND")
            texture:SetAllPoints(holder)
            texture:SetTexture(picture)
            holder.textures[#holder.textures + 1] = texture
        end
    end
    holder:Show()
end

ns.registerModule({
    name = "PicturePreload",
    -- At login, and again once the game's map has loaded, where the window is made with it
    create = function()
        holdPictures()
        if State.frame and not isHooked then
            isHooked = true
            State.frame:HookScript("OnShow", handleWindowShown)
        end
    end,
    needsWorldMap = true,
})
