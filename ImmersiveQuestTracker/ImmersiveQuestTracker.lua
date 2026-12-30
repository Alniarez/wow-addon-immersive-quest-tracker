local ADDON_NAME = ...

local DEBUG = AlniDev and AlniDev.debug[ADDON_NAME] or false

local CHECK_INTERVAL = 0.05
local FADE_TIME = 0.2

local tracker
local headerAlphas = {}
local originalHeaderHeights = {}
local collapsedHeaders = {}
local extraHeaders = {}
local hookedModules = {}
local isMovingFirstSection = false
local sinceLastCheck = 0

local function DebugPrint(...)
    if DEBUG then print("|cff33ff99" .. ADDON_NAME .. ":|r", ...) end
end

ImmersiveQuestTracker = {}
function ImmersiveQuestTracker.RegisterHeader(header, isCollapsed)
    extraHeaders[header] = isCollapsed
end

local function ForEachHeader(callback)
    if tracker.Header then
        callback(tracker.Header, nil, tracker.isCollapsed)
    end
    for _, module in ipairs(tracker.modules or {}) do
        if module.Header then
            callback(module.Header, module, module.isCollapsed)
        end
    end
    for header, isCollapsed in pairs(extraHeaders) do
        callback(header, nil, isCollapsed(), true)
    end
end

local function GetTopFrameUnderMouse()
    if GetMouseFoci then
        return GetMouseFoci()[1]
    end
    return GetMouseFocus and GetMouseFocus()
end

local function IsFrameInside(frame, ancestor)
    while frame do
        if frame == ancestor then
            return true
        end
        if frame:IsForbidden() then
            return false
        end
        frame = frame:GetParent()
    end
    return false
end

local function IsMouseOverTrackerArea()
    if tracker:IsVisible() and tracker:IsMouseOver() then
        return true
    end
    for header in pairs(extraHeaders) do
        local section = header:GetParent()
        if section and section:IsVisible() and section:IsMouseOver() then
            return true
        end
    end
    return false
end

local function IsTrackerTopmostUnderMouse()
    local topFrame = GetTopFrameUnderMouse()
    if not topFrame or topFrame == WorldFrame or IsFrameInside(topFrame, tracker) then
        return true
    end
    for header in pairs(extraHeaders) do
        if IsFrameInside(topFrame, header:GetParent()) then
            return true
        end
    end
    return false
end

local function IsMouseOverTracker()
    return IsMouseOverTrackerArea() and IsTrackerTopmostUnderMouse()
end

local function IsEditModeOpen()
    return EditModeManagerFrame and EditModeManagerFrame:IsShown()
end

-- the same sum as ObjectiveTrackerModuleMixin:UpdateHeight
local function GetBlizzardSectionHeight(module)
    local height = (module.contentsHeight or 0) + (module.bottomSpacing or 0)
    for _, modifier in pairs(module.heightModifiers or {}) do
        height = height + modifier
    end
    return height
end

local function ShrinkSectionsWithCollapsedHeaders()
    for _, module in ipairs(tracker.modules or {}) do
        local header = module.Header
        if header and originalHeaderHeights[header] then
            local wantedHeight = GetBlizzardSectionHeight(module)
            if collapsedHeaders[header] then
                wantedHeight = wantedHeight - (originalHeaderHeights[header] - 1)
            end
            if module:IsShown() and wantedHeight > 0 and math.abs(module:GetHeight() - wantedHeight) > 0.5 then
                DebugPrint("section height", module.headerText, module:GetHeight(), "->", wantedHeight)
                module:SetHeight(wantedHeight)
            end
        end
    end
end

local function MoveFirstSectionIntoTrackerHeaderSpace()
    local header = tracker.Header
    local padding = tracker.topModulePadding
    if isMovingFirstSection or not (header and padding) then
        return
    end
    local shift = collapsedHeaders[header] and header:GetHeight() or 0
    for _, module in ipairs(tracker.modules or {}) do
        local point, relativeTo, relativePoint, x, y = module:GetPoint(1)
        if point == "TOP" and relativeTo == tracker and y then
            local wantedY = -(padding - shift)
            if math.abs(y - wantedY) > 0.5 then
                DebugPrint("first section y", y, "->", wantedY)
                isMovingFirstSection = true
                module:SetPoint(point, relativeTo, relativePoint, x, wantedY)
                isMovingFirstSection = false
            end
        end
    end
end

local function HookSectionLayoutUpdates()
    for _, module in ipairs(tracker.modules or {}) do
        if not hookedModules[module] and module.UpdateHeight then
            hookedModules[module] = true
            hooksecurefunc(module, "UpdateHeight", ShrinkSectionsWithCollapsedHeaders)
            hooksecurefunc(module, "SetPoint", MoveFirstSectionIntoTrackerHeaderSpace)
        end
    end
end

local function ApplyCollapsedHeaderSpace()
    HookSectionLayoutUpdates()
    ShrinkSectionsWithCollapsedHeaders()
    MoveFirstSectionIntoTrackerHeaderSpace()
end

local function SetHeaderSpaceCollapsed(header, module, isExtra, collapsed)
    if (collapsedHeaders[header] or false) == collapsed then
        return
    end
    collapsedHeaders[header] = collapsed or nil
    if module or isExtra then
        originalHeaderHeights[header] = originalHeaderHeights[header] or header:GetHeight()
        header:SetHeight(collapsed and 1 or originalHeaderHeights[header])
    end
    ApplyCollapsedHeaderSpace()
end

local function StepHeaderAlpha(header, targetAlpha, step)
    local alpha = headerAlphas[header] or 1
    if alpha == targetAlpha then
        return alpha
    end
    if alpha < targetAlpha then
        alpha = math.min(targetAlpha, alpha + step)
    else
        alpha = math.max(targetAlpha, alpha - step)
    end
    headerAlphas[header] = alpha
    header:SetAlpha(alpha)
    return alpha
end

local function UpdateHeaders(_, elapsed)
    sinceLastCheck = sinceLastCheck + elapsed
    if sinceLastCheck < CHECK_INTERVAL then
        return
    end
    local step = sinceLastCheck / FADE_TIME
    sinceLastCheck = 0

    local showHeaders = IsMouseOverTracker() or IsEditModeOpen()
    ForEachHeader(function(header, module, mustStayVisible, isExtra)
        local targetAlpha = (showHeaders or mustStayVisible) and 1 or 0
        if targetAlpha == 1 then
            SetHeaderSpaceCollapsed(header, module, isExtra, false)
        end
        local alpha = StepHeaderAlpha(header, targetAlpha, step)
        if targetAlpha == 0 and alpha == 0 then
            SetHeaderSpaceCollapsed(header, module, isExtra, true)
        end
    end)
    ApplyCollapsedHeaderSpace()
end

local function SetupTracker()
    if tracker or not ObjectiveTrackerFrame then
        return
    end
    tracker = ObjectiveTrackerFrame
    local ticker = CreateFrame("Frame")
    ticker:SetScript("OnUpdate", UpdateHeaders)
    if tracker.Update then
        hooksecurefunc(tracker, "Update", ApplyCollapsedHeaderSpace)
    end
    DebugPrint("objective tracker hooked")
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" or name == "Blizzard_ObjectiveTracker" then
        SetupTracker()
        if tracker then
            self:UnregisterAllEvents()
        end
    end
end)
