-- EasiiLoot – Minimap-Button (ohne externe Libraries)
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local DEFAULT_ANGLE = 215 -- Grad, links unten an der Minimap

local button

-- Viertel der Minimap, die eckig sind (für eckige Minimap-Formen)
local SHAPES = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function settings()
    EL.db.ui.minimap = EL.db.ui.minimap or { angle = DEFAULT_ANGLE, hide = false }
    return EL.db.ui.minimap
end

local function updatePosition()
    local angle = math.rad(settings().angle or DEFAULT_ANGLE)
    local x, y = math.cos(angle), math.sin(angle)
    local q = 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local round = (SHAPES[shape] or SHAPES.ROUND)[q]
    local w = (Minimap:GetWidth() / 2) + 5
    local h = (Minimap:GetHeight() / 2) + 5
    if round then
        x, y = x * w, y * h
    else
        local dw = math.sqrt(2 * w * w) - 10
        local dh = math.sqrt(2 * h * h) - 10
        x = math.max(-w, math.min(x * dw, w))
        y = math.max(-h, math.min(y * dh, h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function onDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    settings().angle = math.deg(math.atan2(py - my, px - mx)) % 360
    updatePosition()
end

-- Bevorzugt LibDBIcon (falls ein anderes Addon es mitbringt): dann verwalten
-- Minimap-Skins und Button-Sammler (z.B. von UI-Paketen) den Button wie alle anderen.
local ldbObject
local function getDBIcon()
    if not LibStub then return end
    local ldb = LibStub("LibDataBroker-1.1", true)
    local icon = LibStub("LibDBIcon-1.0", true)
    if ldb and icon then return ldb, icon end
end

local function onClick(_, mouse)
    if mouse == "RightButton" then EL:ShowUI("import") else EL:ToggleUI() end
end

local function onTooltip(tt)
    tt:AddLine("Easii|c" .. ns.accentHex .. "Loot|r")
    tt:AddLine(L.MM_LEFT, 1, 1, 1)
    tt:AddLine(L.MM_RIGHT, 1, 1, 1)
    tt:AddLine(L.MM_DRAG, 0.6, 0.6, 0.6)
end

local function createButton()
    button = CreateFrame("Button", "EasiiLootMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetMovable(true)

    local shadow = button:CreateTexture(nil, "BACKGROUND")
    shadow:SetSize(30, 30)
    shadow:SetPoint("CENTER", 0, -1)
    shadow:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    shadow:SetVertexColor(0, 0, 0, 0.6)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("CENTER")
    icon:SetTexture(ns.logo)
    button.icon = icon

    local hl = button:CreateTexture(nil, "HIGHLIGHT")
    hl:SetSize(28, 28)
    hl:SetPoint("CENTER")
    hl:SetTexture(ns.logo)
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.35)

    button:SetScript("OnClick", onClick)
    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        self:SetScript("OnUpdate", onDragUpdate)
        GameTooltip:Hide()
    end)
    button:SetScript("OnDragStop", function(self)
        self.dragging = false
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnMouseDown", function(self) self.icon:SetSize(26, 26) end)
    button:SetScript("OnMouseUp", function(self) self.icon:SetSize(28, 28) end)
    button:SetScript("OnEnter", function(self)
        if self.dragging then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        onTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    updatePosition()
end

function EL:UpdateMinimapButton()
    if not Minimap then return end
    local s = settings()
    local ldb, dbicon = getDBIcon()
    if ldb then
        if not ldbObject then
            ldbObject = ldb:GetDataObjectByName(ADDON_NAME) or ldb:NewDataObject(ADDON_NAME, {
                type = "launcher",
                label = "EasiiLoot",
                icon = ns.logo,
                OnClick = onClick,
                OnTooltipShow = onTooltip,
            })
            if not dbicon:IsRegistered(ADDON_NAME) then dbicon:Register(ADDON_NAME, ldbObject, s) end
        end
        if s.hide then dbicon:Hide(ADDON_NAME) else dbicon:Show(ADDON_NAME) end
        return
    end
    if not button then createButton() end
    button:SetShown(not s.hide)
    updatePosition()
end

function EL:ToggleMinimapButton()
    local s = settings()
    s.hide = not s.hide
    self:UpdateMinimapButton()
    print(EL:Tag() .. (s.hide and L.MM_HIDDEN or L.MM_SHOWN))
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    if not EL.db then EL:InitDB() end
    EL:UpdateMinimapButton()
end)
