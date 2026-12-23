-- EasiiLoot: Fenster mit den Neuerungen, einmal pro Account nach einem Update.
-- Für die nächste größere Version NEWS_VERSION erhöhen und NEWS mit den Texten in Locale.lua anpassen.
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

local NEWS_VERSION = "1.1.0"
local NEWS = {
    { icon = "Interface\\Icons\\INV_Inscription_Scroll",                key = "IMPORT" },
    { icon = "Interface\\Icons\\Spell_Holy_FlashHeal",                  key = "HEAL" },
    { icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01",               key = "BIS" },
    { icon = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend", key = "LFG" },
    { icon = "Interface\\Icons\\INV_Misc_Coin_02",                      key = "ROLLS" },
}

local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local WIDTH, PAD, ROW_H, TOP, BOTTOM = 470, 20, 54, 78, 62

local frame, pending, paused

------------------------------------------------------------------------
-- Wann anzeigen
------------------------------------------------------------------------

-- Bei einer Erstinstallation ist alles neu, dann gibt es kein Fenster.
function EL:NeedsNews()
    local ui = self.db.ui
    if ui.newsSeen == NEWS_VERSION then return false end
    if not ui.lastVersion and next(self.db.profiles) == nil then
        ui.newsSeen = NEWS_VERSION
        return false
    end
    return true
end

-- Nicht im Kampf und nicht in Instanzen (Key, Raid, PvP)
local function goodMoment()
    return not (InCombatLockdown and InCombatLockdown()) and not (IsInInstance and IsInInstance())
end

------------------------------------------------------------------------
-- Fenster
------------------------------------------------------------------------

local function text(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FONT, size, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
    fs:SetTextColor(r, g, b)
    fs:SetJustifyH("LEFT")
    return fs
end

local function box(f, bg, border)
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    f:SetBackdropBorderColor(border[1], border[2], border[3], 1)
end

local function button(parent, primary)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    local a = ns.accent
    b:SetSize(150, 30)
    box(b, { 0.10, 0.10, 0.115 }, primary and a or { 0.20, 0.20, 0.23 })
    b.text = text(b, 12, primary and a[1] or 0.92, primary and a[2] or 0.92, primary and a[3] or 0.94)
    b.text:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self) self:SetBackdropColor(0.15, 0.15, 0.17, 1) end)
    b:SetScript("OnLeave", function(self) self:SetBackdropColor(0.10, 0.10, 0.115, 1) end)
    return b
end

local function create()
    local a = ns.accent
    local f = CreateFrame("Frame", "EasiiLootWhatsNew", UIParent, "BackdropTemplate")
    f:SetSize(WIDTH, TOP + #NEWS * ROW_H + BOTTOM)
    f:SetPoint("CENTER", 0, 60)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    box(f, { 0.075, 0.075, 0.085, 0.98 }, { 0.20, 0.20, 0.23 })

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(34, 34)
    logo:SetPoint("TOPLEFT", PAD, -18)
    logo:SetTexture(ns.logo)
    f.title = text(f, 18, 0.92, 0.92, 0.94)
    f.title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 12, -1)
    f.sub = text(f, 12, 0.58, 0.58, 0.62)
    f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetTexture(WHITE)
    line:SetVertexColor(a[1], a[2], a[3], 1)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", PAD, -64)
    line:SetPoint("TOPRIGHT", -PAD, -64)

    f.rows = {}
    for i, n in ipairs(NEWS) do
        local y = -(TOP + (i - 1) * ROW_H)
        local icon = f:CreateTexture(nil, "ARTWORK")
        icon:SetSize(32, 32)
        icon:SetPoint("TOPLEFT", PAD, y - 3)
        icon:SetTexture(n.icon)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local head = text(f, 13, a[1], a[2], a[3])
        head:SetPoint("TOPLEFT", PAD + 46, y)
        local desc = text(f, 12, 0.92, 0.92, 0.94)
        desc:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -3)
        desc:SetWidth(WIDTH - 2 * PAD - 46)
        desc:SetWordWrap(true)
        f.rows[i] = { key = n.key, head = head, desc = desc }
    end

    f.close = button(f)
    f.close:SetPoint("BOTTOMRIGHT", -PAD, 16)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.open = button(f, true)
    f.open:SetPoint("RIGHT", f.close, "LEFT", -10, 0)
    f.open:SetScript("OnClick", function() f:Hide() EL:ShowUI("import") end)

    f:Hide() -- vor OnHide, sonst gälte es schon als gesehen
    -- Gesehen ist es erst, wenn der Spieler es schließt. Blendet der Kampf es aus, kommt es wieder.
    f:SetScript("OnHide", function(self)
        if paused or self:IsShown() then return end
        pending = false
        EL.db.ui.newsSeen = NEWS_VERSION
    end)
    if UISpecialFrames then table.insert(UISpecialFrames, "EasiiLootWhatsNew") end
    return f
end

function EL:ShowNews()
    if not self.db then self:InitDB() end
    frame = frame or create()
    frame.title:SetText(L.NEWS_TITLE:format(NEWS_VERSION:gsub("%.0$", "")))
    frame.sub:SetText(L.NEWS_SUB)
    frame.open.text:SetText(L.NEWS_OPEN)
    frame.close.text:SetText(L.NEWS_CLOSE)
    for _, r in ipairs(frame.rows) do
        r.head:SetText(L["NEWS_" .. r.key])
        r.desc:SetText(L["NEWS_" .. r.key .. "_DESC"])
    end
    frame:Show()
end

------------------------------------------------------------------------
-- Ereignisse
------------------------------------------------------------------------

local function try()
    if pending and goodMoment() then EL:ShowNews() end
end

if CreateFrame then
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("PLAYER_REGEN_DISABLED")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then
            if not EL.db then EL:InitDB() end
            pending = EL:NeedsNews()
            local v = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")
            EL.db.ui.lastVersion = v or EL.db.ui.lastVersion
        elseif event == "PLAYER_REGEN_DISABLED" then
            if frame and frame:IsShown() then
                paused = true
                frame:Hide()
                paused = false
            end
        elseif pending then
            C_Timer.After(event == "PLAYER_ENTERING_WORLD" and 6 or 2, try)
        end
    end)
end
