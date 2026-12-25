-- EasiiLoot – Benutzeroberfläche (dunkles Flat-Design, rote Akzentfarbe)
local ADDON_NAME, ns = ...
local EL = ns.EL
local L = ns.L

------------------------------------------------------------------------
-- Theme
------------------------------------------------------------------------

local T = {
    accent      = ns.accent,              -- Akzentfarbe (Farbthema)
    bg          = { 0.075, 0.075, 0.085, 0.97 },
    sidebar     = { 0.05, 0.05, 0.058, 1 },
    panel       = { 0.11, 0.11, 0.125, 1 },
    panelHover  = { 0.15, 0.15, 0.17, 1 },
    itemRow     = { 0.085, 0.085, 0.095, 1 },
    border      = { 0.20, 0.20, 0.23, 1 },
    text        = { 0.92, 0.92, 0.94 },
    textDim     = { 0.58, 0.58, 0.62 },
    good        = { 0.35, 0.90, 0.45 },
}
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local WHITE = "Interface\\Buttons\\WHITE8X8"

local FRAME_W, FRAME_H = 860, 560
local SIDEBAR_W = 210
local HEADER_H, ITEM_H = 34, 26
local NAV_TOP, NAV_STEP, NAV_H = 90, 37, 35

local TABS = {
    { key = "import",  label = "NAV_IMPORT",   sub = "SUB_IMPORT",   icon = "Interface\\Icons\\INV_Inscription_Scroll" },
    { key = "dungeon", label = "NAV_DUNGEONS", sub = "SUB_DUNGEONS", icon = "Interface\\Icons\\INV_Relics_Hourglass" },
    { key = "raid",    label = "NAV_RAIDS",    sub = "SUB_RAIDS",    icon = "Interface\\Icons\\Achievement_Boss_Ragnaros" },
    { key = "bonus",   label = "NAV_BONUS",    sub = "SUB_BONUS",    icon = "Interface\\Icons\\INV_Misc_Coin_02", optional = "bonus" },
    { key = "bis",     label = "NAV_BIS",      sub = "SUB_BIS",      icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01" },
    { key = "plan",    label = "NAV_PLAN",     sub = "SUB_PLAN",     icon = "Interface\\Icons\\INV_Misc_Note_06" },
    { key = "group",   label = "NAV_GROUP",    sub = "SUB_GROUP",    icon = "Interface\\Icons\\Achievement_GuildPerk_EverybodysFriend" },
    { key = "settings", label = "NAV_SETTINGS", sub = "SUB_SETTINGS", icon = "Interface\\Icons\\Trade_Engineering", hidden = true },
}

local function tabVisible(tab)
    if tab.hidden then return false end
    if tab.optional == "bonus" then return EL:IsBonusEnabled() end
    return true
end

------------------------------------------------------------------------
-- Bausteine
------------------------------------------------------------------------

local function Tex(parent, layer, color)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(WHITE)
    if color then t:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
    return t
end

local function Fill(frame, color, layer)
    local t = Tex(frame, layer or "BACKGROUND", color)
    t:SetAllPoints()
    return t
end

-- 1px-Rahmen aus vier Texturen
local function Border(frame, color)
    local b = { edges = {} }
    local function edge(p1, p2, w, h)
        local t = Tex(frame, "BORDER", color)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        b.edges[#b.edges + 1] = t
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    function b:SetColor(c)
        for _, t in ipairs(self.edges) do t:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end
    end
    return b
end

local function Text(parent, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(FONT, size, "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
    local c = color or T.text
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- Registrierte Texte werden beim Sprachwechsel neu gesetzt
local locTexts = {}
local function LT(fs, fn)
    locTexts[#locTexts + 1] = { fs = fs, fn = fn }
    fs:SetText(fn())
    return fs
end

local function SectionLabel(parent, key)
    local fs = Text(parent, 11, T.textDim)
    return LT(fs, function() return L[key]:upper() end)
end

-- Flacher Button; style = "primary" (roter Rahmen + rote Schrift) | "secondary"
local function FlatButton(parent, label, w, h, style)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 30)
    local base = { 0.10, 0.10, 0.115, 1 }
    b.bg = Fill(b, base)
    local borderColor = style == "primary" and T.accent or T.border
    b.border = Border(b, borderColor)
    b.text = Text(b, 12, style == "primary" and T.accent or T.text)
    b.text:SetPoint("CENTER")
    b.text:SetJustifyH("CENTER")
    b.text:SetText(label)
    b:SetScript("OnEnter", function(self)
        self.bg:SetVertexColor(T.panelHover[1], T.panelHover[2], T.panelHover[3], 1)
        if style ~= "primary" and not self.active then self.border:SetColor(T.textDim) end
    end)
    b:SetScript("OnLeave", function(self)
        self.bg:SetVertexColor(base[1], base[2], base[3], 1)
        self.border:SetColor(self.active and T.accent or borderColor)
    end)
    b:SetScript("OnMouseDown", function(self) self.text:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.text:SetPoint("CENTER", 0, 0) end)
    return b
end

-- Scrollbereich mit Mausrad und schmaler roter Scrollleiste
local function ScrollArea(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)

    local track = CreateFrame("Frame", nil, parent)
    track:SetWidth(4)
    track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0)
    track:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 0)
    Fill(track, { 1, 1, 1, 0.06 })
    local thumb = Tex(track, "ARTWORK", T.accent)
    thumb:SetWidth(4)
    track:Hide()

    function scroll:UpdateBar()
        local view = self:GetHeight()
        local total = content:GetHeight()
        local max = math.max(0, total - view)
        if self:GetVerticalScroll() > max then self:SetVerticalScroll(max) end
        if max <= 0 or view <= 0 then
            track:Hide()
            return
        end
        track:Show()
        local th = math.max(24, view * view / total)
        local pos = (self:GetVerticalScroll() / max) * (view - th)
        thumb:ClearAllPoints()
        thumb:SetHeight(th)
        thumb:SetPoint("TOP", track, "TOP", 0, -pos)
    end

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, content:GetHeight() - self:GetHeight(), self:GetVerticalScrollRange() or 0)
        self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - delta * 90)))
        self:UpdateBar()
    end)
    scroll:SetScript("OnSizeChanged", function(self, w)
        content:SetWidth(w)
        if self.onResize then self.onResize() end
        self:UpdateBar()
    end)
    return scroll, content
end

------------------------------------------------------------------------
-- Formatierung
------------------------------------------------------------------------

local function fmtNumber(n)
    n = math.floor((n or 0) + 0.5)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    return tostring(n)
end

local function pctColor(p)
    if p >= 3 then return "ff5ce672" end
    if p >= 1 then return "ff9be65c" end
    if p > 0 then return "ffe6d35c" end
    return "ff8a8a90"
end

EL.FormatNumber = function(n) return fmtNumber(n) end

local function fmtPct(p)
    p = p or 0
    return string.format("|c%s+%.2f%%|r", pctColor(p), p)
end

local function fmtDate(ts)
    if not ts or ts == 0 or not date then return "-" end
    return date(ns.lang == "de" and "%d.%m.%Y %H:%M" or "%Y-%m-%d %H:%M", ts)
end

local function fmtDay(ts)
    if not ts or ts == 0 or not date then return "-" end
    return date(ns.lang == "de" and "%d.%m.%Y" or "%Y-%m-%d", ts)
end

local function buildItemString(it)
    local bonus = it.bonusIds
    if type(bonus) == "string" and bonus ~= "" then
        local t = {}
        for b in bonus:gmatch("%d+") do t[#t + 1] = b end
        bonus = t
    end
    if (type(bonus) ~= "table" or #bonus == 0) and EL.BonusForIlvl then
        bonus = EL.BonusForIlvl(it.itemId, it.ilvl)
    end
    local n = type(bonus) == "table" and #bonus or 0
    if n == 0 and not it.sourceId then return "item:" .. it.itemId end
    local text = string.format("item:%d%s", it.itemId, string.rep(":", 12))
    if n > 0 then text = text .. n .. ":" .. table.concat(bonus, ":") end
    -- Setteil vom Katalysator: mit den Sekundärwerten des Ausgangsitems zeigen
    if it.sourceId then text = string.format("%s:1:%d:%d", text, EL.MOD_SOURCE, it.sourceId) end
    return text
end

EL.BuildItemString = buildItemString

local function getItemDisplay(it)
    local name, link, quality
    if C_Item and C_Item.GetItemInfo then
        name, link, quality = C_Item.GetItemInfo(buildItemString(it))
        if not name then name, link, quality = C_Item.GetItemInfo(it.itemId) end
    elseif GetItemInfo then
        name, link, quality = GetItemInfo(it.itemId)
    end
    local icon
    if C_Item and C_Item.GetItemIconByID then icon = C_Item.GetItemIconByID(it.itemId) end
    return name or it.name, link, quality, icon or 134400
end

------------------------------------------------------------------------
-- Hauptfenster
------------------------------------------------------------------------

local UI = {}
EL.UI = UI

local function SavePosition(f)
    local point, _, relPoint, x, y = f:GetPoint()
    EL.db.ui.pos = { point, relPoint, x, y }
end

local function MakeDraggable(region, f)
    region:EnableMouse(true)
    region:RegisterForDrag("LeftButton")
    region:SetScript("OnDragStart", function() f:StartMoving() end)
    region:SetScript("OnDragStop", function() f:StopMovingOrSizing() SavePosition(f) end)
end

local function CreateNavButton(parent, tab, index)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SIDEBAR_W - 1, NAV_H)
    b:SetPoint("TOPLEFT", 0, -NAV_TOP - (index - 1) * NAV_STEP)
    b.sel = Fill(b, { T.accent[1], T.accent[2], T.accent[3], 0.14 })
    b.hover = Fill(b, { 1, 1, 1, 0.04 })
    b.hover:Hide()
    b.bar = Tex(b, "ARTWORK", T.accent)
    b.bar:SetPoint("TOPLEFT")
    b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetWidth(3)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(22, 22)
    b.icon:SetPoint("LEFT", 22, 0)
    b.icon:SetTexture(tab.icon)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.label = Text(b, 13, T.text)
    b.label:SetPoint("LEFT", b.icon, "RIGHT", 12, 0)
    LT(b.label, function() return L[tab.label] end)
    b.badge = Text(b, 11, T.textDim)
    b.badge:SetPoint("RIGHT", -16, 0)
    b.key = tab.key
    b.tab = tab
    b:SetScript("OnEnter", function(self) if not self.active then self.hover:Show() end end)
    b:SetScript("OnLeave", function(self) self.hover:Hide() end)
    b:SetScript("OnClick", function() UI:SelectTab(tab.key) end)
    function b:SetActive(on)
        self.active = on
        self.sel:SetShown(on)
        self.bar:SetShown(on)
        self.hover:Hide()
        self.icon:SetDesaturated(not on)
        self.icon:SetAlpha(on and 1 or 0.7)
        local c = on and T.text or T.textDim
        self.label:SetTextColor(c[1], c[2], c[3])
    end
    return b
end

local function CreateMainFrame()
    local f = CreateFrame("Frame", "EasiiLootFrame", UIParent)
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    tinsert(UISpecialFrames, "EasiiLootFrame") -- ESC schließt
    Fill(f, T.bg)
    Border(f, T.border)

    local pos = EL.db and EL.db.ui and EL.db.ui.pos
    if pos then
        f:ClearAllPoints()
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    end

    -- Seitenleiste ------------------------------------------------------
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", 1, -1)
    side:SetPoint("BOTTOMLEFT", 1, 1)
    side:SetWidth(SIDEBAR_W)
    Fill(side, T.sidebar)
    local sep = Tex(side, "BORDER", T.border)
    sep:SetPoint("TOPRIGHT")
    sep:SetPoint("BOTTOMRIGHT")
    sep:SetWidth(1)
    MakeDraggable(side, f)

    local logo = CreateFrame("Frame", nil, side)
    logo:SetSize(38, 38)
    logo:SetPoint("TOPLEFT", 20, -24)
    local logoIcon = logo:CreateTexture(nil, "ARTWORK")
    logoIcon:SetAllPoints()
    logoIcon:SetTexture(ns.logo)

    local brand = Text(side, 21, T.text)
    brand:SetPoint("TOPLEFT", logo, "TOPRIGHT", 11, -1)
    brand:SetText("Easii|c" .. ns.accentHex .. "Loot|r")
    local brandSub = Text(side, 10, T.textDim)
    brandSub:SetPoint("TOPLEFT", brand, "BOTTOMLEFT", 1, -4)
    LT(brandSub, function() return L.TAGLINE end)

    local line = Tex(side, "ARTWORK", T.border)
    line:SetPoint("TOPLEFT", 16, -80)
    line:SetPoint("TOPRIGHT", -16, -80)
    line:SetHeight(1)

    f.navButtons = {}
    for i, tab in ipairs(TABS) do
        f.navButtons[i] = CreateNavButton(side, tab, i)
    end

    -- Sprachauswahl (DE / EN)
    local langLabel = Text(side, 10, T.accent)
    langLabel:SetPoint("BOTTOMLEFT", 20, 196)
    LT(langLabel, function() return L.LANGUAGE:upper() end)
    f.langButtons = {}
    local prevLang
    for _, code in ipairs({ "de", "en" }) do
        local lb = FlatButton(side, code:upper(), 44, 24, "secondary")
        if prevLang then lb:SetPoint("LEFT", prevLang, "RIGHT", 6, 0)
        else lb:SetPoint("TOPLEFT", langLabel, "BOTTOMLEFT", 0, -8) end
        lb.code = code
        lb:SetScript("OnClick", function() EL:SetLanguage(code) end)
        f.langButtons[#f.langButtons + 1] = lb
        prevLang = lb
    end

    local profLabel = Text(side, 10, T.accent)
    profLabel:SetPoint("BOTTOMLEFT", 20, 134)
    LT(profLabel, function() return L.PROFILE:upper() end)
    f.profArrow = Text(side, 10, T.textDim)
    f.profArrow:SetPoint("LEFT", profLabel, "RIGHT", 6, 0)
    f.profIcon = side:CreateTexture(nil, "ARTWORK")
    f.profIcon:SetSize(30, 30)
    f.profIcon:SetPoint("TOPLEFT", profLabel, "BOTTOMLEFT", 0, -6)
    f.profIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local iconFrame = CreateFrame("Frame", nil, side)
    iconFrame:SetPoint("TOPLEFT", f.profIcon, -1, 1)
    iconFrame:SetPoint("BOTTOMRIGHT", f.profIcon, 1, -1)
    f.profIconBorder = Border(iconFrame, T.accent)
    f.profName = Text(side, 12, T.text)
    f.profName:SetPoint("TOPLEFT", f.profIcon, "TOPRIGHT", 8, -1)
    f.profName:SetWidth(SIDEBAR_W - 76)
    f.profName:SetWordWrap(true)
    if f.profName.SetMaxLines then f.profName:SetMaxLines(2) end
    f.profDate = Text(side, 10, T.textDim)
    f.profDate:SetPoint("TOPLEFT", f.profName, "BOTTOMLEFT", 0, -4)
    f.profWarn = Text(side, 10, T.accent)
    f.profWarn:SetPoint("TOPLEFT", f.profDate, "BOTTOMLEFT", -38, -8)
    f.profWarn:SetWidth(SIDEBAR_W - 36)
    f.profWarn:SetWordWrap(true)
    -- Klick auf den Profilblock: Profil wechseln
    local profBtn = CreateFrame("Button", nil, side)
    profBtn:SetPoint("TOPLEFT", profLabel, "TOPLEFT", -8, 6)
    profBtn:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -8, 34)
    local profHl = Fill(profBtn, { 1, 1, 1, 0.04 })
    profHl:Hide()
    profBtn:SetScript("OnEnter", function(b)
        profHl:Show()
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.PROFILES)
        GameTooltip:AddLine(L.PROFILE_HINT, 0.7, 0.7, 0.72, true)
        local w = EL:GetDataWarnings()
        if w and #w.changed > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L.WARN_GEAR_SLOTS:format(table.concat(w.changed, ", ")), T.accent[1], T.accent[2], T.accent[3], true)
        end
        GameTooltip:Show()
    end)
    profBtn:SetScript("OnLeave", function() profHl:Hide() GameTooltip:Hide() end)
    profBtn:SetScript("OnClick", function(b) UI:ShowProfileMenu(b) end)
    local ver = Text(side, 10, T.textDim)
    ver:SetPoint("BOTTOMLEFT", 20, 12)
    local v = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")
    ver:SetText(v and ("v" .. v) or "")
    -- Zahnrad neben der Version öffnet die Einstellungen
    local gear = CreateFrame("Button", nil, side)
    gear:SetSize(110, 20)
    gear:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -14, 8)
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetSize(16, 16)
    gear.icon:SetPoint("RIGHT", 0, 0)
    gear.label = Text(gear, 11, T.textDim)
    gear.label:SetPoint("RIGHT", gear.icon, "LEFT", -5, 0)
    gear.label:SetJustifyH("RIGHT")
    LT(gear.label, function() return L.NAV_SETTINGS end)
    gear.icon:SetAtlas("GM-icon-settings")
    gear.icon:SetVertexColor(T.textDim[1], T.textDim[2], T.textDim[3])
    gear:SetScript("OnEnter", function(b)
        b.icon:SetVertexColor(T.accent[1], T.accent[2], T.accent[3])
        b.label:SetTextColor(T.text[1], T.text[2], T.text[3])
    end)
    gear:SetScript("OnLeave", function(b)
        if UI.current ~= "settings" then
            b.icon:SetVertexColor(T.textDim[1], T.textDim[2], T.textDim[3])
            b.label:SetTextColor(T.textDim[1], T.textDim[2], T.textDim[3])
        end
    end)
    gear:SetScript("OnClick", function() UI:SelectTab(UI.current == "settings" and "dungeon" or "settings") end)
    f.gear = gear

    -- Kopfbereich -------------------------------------------------------
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(92)
    MakeDraggable(header, f)
    local hl = Tex(header, "ARTWORK", T.border)
    hl:SetPoint("BOTTOMLEFT")
    hl:SetPoint("BOTTOMRIGHT")
    hl:SetHeight(1)
    f.accentLine = Tex(header, "OVERLAY", T.accent)
    f.accentLine:SetPoint("BOTTOMLEFT", 32, 0)
    f.accentLine:SetSize(60, 2)

    f.title = Text(header, 28, T.text)
    f.title:SetPoint("TOPLEFT", 32, -20)
    f.subtitle = Text(header, 12, T.textDim)
    f.subtitle:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -8)

    local close = FlatButton(header, "X", 30, 30, "secondary")
    close:SetPoint("TOPRIGHT", -14, -14)
    close.text:SetFont(FONT, 15, "")
    close:SetScript("OnClick", function() f:Hide() end)

    -- Inhaltsbereich ----------------------------------------------------
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 32, -18)
    body:SetPoint("BOTTOMRIGHT", -24, 18)
    f.body = body

    f.panels = {}
    f:SetScript("OnShow", function() UI:Refresh() end)
    return f
end

local function CreatePanel(parent)
    local p = CreateFrame("Frame", nil, parent.body)
    p:SetAllPoints()
    p:Hide()
    return p
end

-- Schreibgeschütztes Feld mit dem Discord-Link: WoW kann keine URLs öffnen,
-- daher Klick = alles markieren, kopieren mit Strg+C.
-- Feld zum Kopieren einer festen Adresse; getURL liefert den Inhalt (Standard: Discord)
local function DiscordField(parent, width, getURL)
    getURL = getURL or function() return EL.DISCORD_URL end
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(width, 26)
    Fill(box, T.itemRow)
    local boxBorder = Border(box, T.border)
    local eb = CreateFrame("EditBox", nil, box)
    eb:SetPoint("TOPLEFT", 8, 0)
    eb:SetPoint("BOTTOMRIGHT", -8, 0)
    eb:SetAutoFocus(false)
    eb:SetFont(FONT, 11, "")
    eb:SetTextColor(T.text[1], T.text[2], T.text[3])
    eb:SetText(getURL())
    eb:SetCursorPosition(0)
    eb:SetScript("OnTextChanged", function(self)
        if self:GetText() ~= getURL() then self:SetText(getURL()) self:HighlightText() end
    end)
    eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() boxBorder:SetColor(T.accent) end)
    eb:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) self:SetCursorPosition(0) boxBorder:SetColor(T.border) end)
    eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    eb:SetScript("OnEnterPressed", eb.ClearFocus)
    box.edit = eb
    return box
end

-- Drei Knöpfe Gesamt / M+ / Raid; get liefert die Auswahl, set übernimmt sie
local function ViewButtons(parent, w, h, get, set)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(#EL.BIS_VIEWS * (w + 6) - 6, h)
    local buttons = {}
    function box:Update()
        for _, b in ipairs(buttons) do
            b.active = b.key == get()
            local c = b.active and T.accent or T.textDim
            b.text:SetTextColor(c[1], c[2], c[3])
            b.border:SetColor(b.active and T.accent or T.border)
        end
    end
    for i, v in ipairs(EL.BIS_VIEWS) do
        local b = FlatButton(box, "", w, h)
        b.key = v.key
        b:SetPoint("LEFT", (i - 1) * (w + 6), 0)
        LT(b.text, function() return L[v.label] end)
        b:SetScript("OnClick", function() set(v.key) box:Update() end)
        buttons[i] = b
    end
    return box
end

------------------------------------------------------------------------
-- Import-Seite
------------------------------------------------------------------------

local function CreateImportPanel(parent)
    local p = CreatePanel(parent)

    local lbl = SectionLabel(p, "IMPORT_STRING")
    lbl:SetPoint("TOPLEFT", 0, 0)

    local box = CreateFrame("Frame", nil, p)
    box:SetPoint("TOPLEFT", 0, -20)
    box:SetPoint("RIGHT", 0, 0)
    box:SetHeight(140)
    Fill(box, T.itemRow)
    local boxBorder = Border(box, T.border)

    local scroll, content = ScrollArea(box)
    scroll:SetPoint("TOPLEFT", 10, -10)
    scroll:SetPoint("BOTTOMRIGHT", -18, 10)

    local edit = CreateFrame("EditBox", nil, content)
    edit:SetPoint("TOPLEFT")
    edit:SetPoint("TOPRIGHT")
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetFont(FONT, 11, "")
    edit:SetTextColor(T.text[1], T.text[2], T.text[3])
    edit:SetScript("OnEscapePressed", edit.ClearFocus)
    edit:SetScript("OnEditFocusGained", function() boxBorder:SetColor(T.accent) end)
    edit:SetScript("OnEditFocusLost", function() boxBorder:SetColor(T.border) end)
    local placeholder = Text(box, 12, T.textDim)
    placeholder:SetPoint("TOPLEFT", 12, -12)
    LT(placeholder, function() return L.PLACEHOLDER end)
    -- Vorschau statt Rohtext: lange Strings werden beim Einfügen erkannt und zusammengefasst,
    -- weil ein riesiger einzeiliger Base64-String im Textfeld leer/abgeschnitten wirkt.
    local preview = CreateFrame("Frame", nil, box)
    preview:SetPoint("TOPLEFT", 16, -16)
    preview:SetPoint("BOTTOMRIGHT", -16, 16)
    preview:Hide()
    local pvTitle = Text(preview, 15, T.good)
    pvTitle:SetPoint("TOPLEFT", 0, -6)
    local pvDetails = Text(preview, 12, T.text)
    pvDetails:SetPoint("TOPLEFT", pvTitle, "BOTTOMLEFT", 0, -10)
    pvDetails:SetPoint("RIGHT", 0, 0)
    pvDetails:SetWordWrap(true)
    local pvSnippet = Text(preview, 10, T.textDim)
    pvSnippet:SetPoint("TOPLEFT", pvDetails, "BOTTOMLEFT", 0, -10)
    pvSnippet:SetPoint("RIGHT", 0, 0)
    local pvHint = Text(preview, 12, T.accent)
    pvHint:SetPoint("TOPLEFT", pvSnippet, "BOTTOMLEFT", 0, -16)
    pvHint:SetPoint("RIGHT", 0, 0)
    pvHint:SetWordWrap(true)

    -- Raidbots-Link: Adresse der data.csv zum Kopieren anbieten
    local linkURL = ""
    local linkField = DiscordField(preview, 420, function() return linkURL end)
    linkField:SetPoint("TOPLEFT", pvTitle, "BOTTOMLEFT", 0, -8)
    linkField:Hide()
    local linkHelp = Text(preview, 11, T.text)
    linkHelp:SetPoint("TOPLEFT", linkField, "BOTTOMLEFT", 0, -8)
    linkHelp:SetPoint("RIGHT", 0, 0)
    linkHelp:SetWordWrap(true)
    linkHelp:Hide()
    -- Nach Strg+C zurück ins Eingabefeld, damit das nächste Strg+V dort landet
    linkField.edit:SetScript("OnKeyDown", function(_, key)
        if key == "C" and (IsControlKeyDown() or (IsMetaKeyDown and IsMetaKeyDown())) then
            C_Timer.After(0.1, function() if linkField:IsShown() then edit:SetFocus() end end)
        end
    end)

    local function setLinkMode(on)
        linkField:SetShown(on)
        linkHelp:SetShown(on)
        pvDetails:SetShown(not on)
        pvSnippet:SetShown(not on)
        pvHint:SetShown(not on)
    end

    local function matchLink(text)
        local id = EL.MatchReportLink(text)
        if id then return EL.CSVLink(id), L.LINK_DETECTED end
        id = EL.MatchQELink(text)
        if id then return EL.QELink(id), L.QE_LINK_DETECTED end
    end

    local function showLink(url, title)
        p.pending = nil
        linkURL = url
        linkField.edit:SetText(linkURL)
        linkHelp:SetText(L.LINK_HOWTO)
        pvTitle:SetTextColor(T.good[1], T.good[2], T.good[3])
        pvTitle:SetText(title)
        setLinkMode(true)
        preview:Show()
        placeholder:Hide()
        linkField.edit:SetFocus()
    end

    local function showPreview(text)
        p.pending = text
        setLinkMode(false)
        local data, err, state = EL:DecodeImportString(text)
        p.pendingCSV = (data and data.fromCSV) or state == "loading"
        if state == "loading" then
            C_Timer.After(0.5, function() if p.pending == text then showPreview(text) end end)
        end
        local kb = string.format("%.1f k", #text / 1000)
        if data then
            local nR, nD = 0, 0
            for _, r in ipairs(data.reports) do
                local k = r.kind == "bonus" and r.source or r.kind
                if k == "dungeon" then nD = nD + 1 else nR = nR + 1 end
            end
            local who = type(data.character) == "table" and data.character.name or (UnitName and UnitName("player")) or "?"
            pvTitle:SetTextColor(T.good[1], T.good[2], T.good[3])
            pvTitle:SetText(data.fromCSV and L.CSV_DETECTED or data.fromQE and L.QE_DETECTED or L.STR_DETECTED)
            pvDetails:SetText(L.STR_DETAILS:format(who, nR, nD, kb))
            pvHint:SetText(data.fromCSV and L.CSV_FOR_SPEC:format(data.character.spec or who)
                or data.fromQE and (data.reports[1].content == "Dungeon" and L.QE_CONTENT_DUNGEON or L.QE_CONTENT_RAID) or L.STR_READY)
        else
            pvTitle:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
            pvTitle:SetText(state == "loading" and (EL.IsQELive(text) and L.QE_DETECTED or L.CSV_DETECTED) or L.STR_INVALID)
            pvDetails:SetText(err or "")
            pvHint:SetText("")
        end
        pvSnippet:SetText((text:sub(1, 70):gsub("[\r\n]+", "  ")) .. (#text > 70 and " ..." or ""))
        preview:Show()
        placeholder:Hide()
    end

    function p:ClearInput()
        p.pending = nil
        preview:Hide()
        edit:SetText("")
        placeholder:Show()
    end

    local sync
    function sync(self, userInput)
        local text = self:GetText()
        local reportId = userInput and matchLink(text)
        if reportId and not self.checkPending then
            -- wie unten: erst im nächsten Frame, falls das Einfügen zeichenweise ankommt
            self.checkPending = true
            C_Timer.After(0, function()
                self.checkPending = nil
                local url, title = matchLink(self:GetText())
                if not url then return sync(self, true) end
                self:SetText("")
                showLink(url, title)
            end)
        end
        if userInput and #text > 200 and not self.checkPending then
            -- Einfügen kann zeichenweise ankommen: erst im nächsten Frame übernehmen,
            -- dann Feld leeren (die Vorschau zeigt den Inhalt)
            self.checkPending = true
            C_Timer.After(0, function()
                self.checkPending = nil
                local full = self:GetText()
                if #full > 200 then
                    self:SetText("")
                    self:ClearFocus()
                    showPreview((full:gsub("^%s+", ""):gsub("%s+$", "")))
                else
                    sync(self, false)
                end
            end)
        end
        if self.checkPending then return end
        if text ~= "" and preview:IsShown() then
            p.pending = nil
            preview:Hide()
        end
        content:SetHeight(math.max(self:GetHeight(), 1))
        scroll:UpdateBar()
        placeholder:SetShown(text == "" and not preview:IsShown())
    end
    edit:SetScript("OnTextChanged", sync)
    edit:SetScript("OnSizeChanged", function(self) sync(self, false) end)
    scroll:HookScript("OnSizeChanged", function(_, w) edit:SetWidth(math.max(w, 10)) end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    p.edit = edit

    local importBtn = FlatButton(p, "", 150, 32, "primary")
    LT(importBtn.text, function() return L.BTN_IMPORT end)
    importBtn:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -14)
    local clearBtn = FlatButton(p, "", 130, 32, "secondary")
    LT(clearBtn.text, function() return L.BTN_CLEAR end)
    clearBtn:SetPoint("LEFT", importBtn, "RIGHT", 10, 0)
    local wipeBtn = FlatButton(p, "", 170, 32, "secondary")
    LT(wipeBtn.text, function() return L.BTN_WIPE end)
    wipeBtn:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -14)

    local status = Text(p, 12, T.text)
    status:SetPoint("TOPLEFT", importBtn, "BOTTOMLEFT", 0, -14)
    status:SetPoint("RIGHT", 0, 0)
    status:SetWordWrap(true)
    local function setStatus(ok, msg)
        local c = ok and T.good or T.accent
        status:SetTextColor(c[1], c[2], c[3])
        status:SetText(msg)
    end

    importBtn:SetScript("OnClick", function()
        local ok, msg = EL:Import(p.pending or edit:GetText())
        setStatus(ok, msg)
        if ok then
            p:ClearInput()
            edit:ClearFocus()
            UI:Refresh()
        end
    end)
    clearBtn:SetScript("OnClick", function() p:ClearInput() status:SetText("") end)
    wipeBtn:SetScript("OnClick", function()
        StaticPopupDialogs["EASIILOOT_WIPE"].text = L.WIPE_CONFIRM
        StaticPopup_Show("EASIILOOT_WIPE")
    end)

    StaticPopupDialogs["EASIILOOT_WIPE"] = {
        text = L.WIPE_CONFIRM,
        button1 = YES or "Ja",
        button2 = NO or "Nein",
        OnAccept = function()
            EL:WipeAll()
            setStatus(true, L.WIPED)
            UI:Refresh()
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }

    -- Info-Karte
    local infoLbl = SectionLabel(p, "CURRENT_DATA")
    infoLbl:SetPoint("TOPLEFT", importBtn, "BOTTOMLEFT", 0, -40)
    local card = CreateFrame("Frame", nil, p)
    card:SetPoint("TOPLEFT", infoLbl, "BOTTOMLEFT", 0, -8)
    card:SetPoint("RIGHT", 0, 0)
    card:SetHeight(64)
    Fill(card, T.panel)
    local cardBar = Tex(card, "ARTWORK", T.accent)
    cardBar:SetPoint("TOPLEFT")
    cardBar:SetPoint("BOTTOMLEFT")
    cardBar:SetWidth(3)
    local info1 = Text(card, 13, T.text)
    info1:SetPoint("TOPLEFT", 16, -14)
    local info2 = Text(card, 11, T.textDim)
    info2:SetPoint("TOPLEFT", info1, "BOTTOMLEFT", 0, -7)

    -- Community-Karte mit Discord-Link
    local commLbl = SectionLabel(p, "SET_SEC_COMMUNITY")
    commLbl:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -18)
    local comm = CreateFrame("Frame", nil, p)
    comm:SetPoint("TOPLEFT", commLbl, "BOTTOMLEFT", 0, -8)
    comm:SetPoint("RIGHT", 0, 0)
    comm:SetHeight(50)
    Fill(comm, T.panel)
    local commBar = Tex(comm, "ARTWORK", T.accent)
    commBar:SetPoint("TOPLEFT")
    commBar:SetPoint("BOTTOMLEFT")
    commBar:SetWidth(3)
    local discord = DiscordField(comm, 230)
    discord:SetPoint("RIGHT", -12, 0)
    local commText = Text(comm, 13, T.text)
    commText:SetPoint("TOPLEFT", 16, -10)
    commText:SetPoint("RIGHT", discord, "LEFT", -12, 0)
    LT(commText, function() return L.SET_DISCORD end)
    local commDesc = Text(comm, 10, T.textDim)
    commDesc:SetPoint("TOPLEFT", commText, "BOTTOMLEFT", 0, -4)
    commDesc:SetPoint("RIGHT", discord, "LEFT", -12, 0)
    commDesc:SetWordWrap(false)
    LT(commDesc, function() return L.SET_DISCORD_DESC end)

    function p:Refresh()
        -- Raidbots-Export hängt an der aktiven Spec: Vorschau nach einem Wechsel aktualisieren
        if p.pending and p.pendingCSV then showPreview(p.pending) end
        local profile = EL:GetActiveProfile()
        if not profile then
            local others = #EL:GetProfiles() > 0
            info1:SetText(others and L.NO_CHAR_DATA:format((EL:GetPlayerKey())) or L.NOTHING_IMPORTED)
            info2:SetText(others and L.OTHER_CHARS_HINT or L.PASTE_HINT)
            return
        end
        local nR, nD = 0, 0
        for _, inst in pairs(profile.instances or {}) do
            local k = inst.kind == "bonus" and inst.source or inst.kind
            if k == "dungeon" then nD = nD + 1 else nR = nR + 1 end
        end
        info1:SetText(string.format("%s-%s%s", profile.name or "?", profile.realm or "?",
            profile.spec and ("   |cff9a9aa0" .. profile.spec .. "|r") or ""))
        local pName = EL:GetPlayerKey()
        local warn = EL.norm(profile.name) ~= EL.norm(pName)
            and ("     |c" .. ns.accentHex .. L.NOT_CURRENT_CHAR .. "|r") or ""
        info2:SetText(L.INFO_LINE:format(fmtDate(profile.updated), nR, nD) .. warn)
    end

    return p
end

------------------------------------------------------------------------
-- Listen-Seiten (Dungeons / Raids)
------------------------------------------------------------------------

-- Dungeon-Teleports (Midnight Season 2), Schlüssel = Encounter-Journal-Instance-ID
local PORTS = {
    [1311] = 1286807, -- Den of Nalorakk       (Path of the Worthy Aspirant)
    [1304] = 1286809, -- Murder Row            (Path of the Devious Smuggler)
    [1322] = 1286812, -- Altar of Fangs        (Path of Venomous Evolution)
    [1309] = 1286801, -- The Blinding Vale     (Path of the Blooming Verdure)
    [1313] = 1286804, -- Voidscar Arena        (Path of the Brutal Combatant)
    [1030] = 1286828, -- Temple of Sethraliss  (Path of the Sacred Temple)
    [1041] = 1286831, -- Kings' Rest           (Path of the Slumbering Conqueror)
    [1202] = 393256,  -- Ruby Life Pools       (Path of the Clutch Defender)
}
EL.PORTS = PORTS

-- Icons: Dungeon = Teleport-Zauber (sonst EJ-Bild), Boss = rundes Portrait aus dem Encounter Journal
local function dungeonIconTex(id)
    local spell = PORTS[id]
    local tex = spell and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spell)
    if tex then return tex end
    if EJ_GetInstanceInfo and id then
        local ok, _, _, _, _, buttonImage = pcall(EJ_GetInstanceInfo, id)
        if ok and buttonImage then return buttonImage end
    end
    return 134400
end

local bossCache = {}
local function bossPortrait(encounterId)
    if not encounterId or encounterId <= 0 or not EJ_GetCreatureInfo then return nil end
    local c = bossCache[encounterId]
    if c == nil then
        local ok, _, _, _, displayInfo, iconImage = pcall(EJ_GetCreatureInfo, 1, encounterId)
        c = ok and (displayInfo or iconImage) and { disp = displayInfo, img = iconImage } or false
        bossCache[encounterId] = c
    end
    return c or nil
end

-- spec: { dungeon = id } | { boss = encounterId } | { tex = path } | { atlas = name }
local function setIcon(tex, spec)
    tex:SetDesaturated(false)
    tex:SetAlpha(1)
    if spec and spec.boss then
        local c = bossPortrait(spec.boss)
        if c and c.disp and SetPortraitTextureFromCreatureDisplayID then
            SetPortraitTextureFromCreatureDisplayID(tex, c.disp)
            tex:SetTexCoord(0, 1, 0, 1)
            return
        elseif c and c.img then
            tex:SetTexture(c.img)
            tex:SetTexCoord(0.2, 0.8, 0, 1)
            return
        end
        tex:SetTexture("Interface\\Icons\\Achievement_Boss_Ragnaros")
    elseif spec and spec.dungeon then
        tex:SetTexture(dungeonIconTex(spec.dungeon))
    elseif spec and spec.atlas then
        tex:SetAtlas(spec.atlas)
        tex:SetTexCoord(0, 1, 0, 1)
        return
    else
        tex:SetTexture(spec and spec.tex or 134400)
    end
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
EL.SetIcon = setIcon

local function isSpellKnown(id)
    if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(id) end
    return IsSpellKnown and IsSpellKnown(id)
end

-- Boss-Reihenfolge aus dem Encounter Journal (gecacht)
local ejOrder = {}
local function getEncounterOrder(instanceId)
    if ejOrder[instanceId] then return ejOrder[instanceId] end
    local order = {}
    if not (EJ_SelectInstance and EJ_GetEncounterInfoByIndex) then return order end
    -- Das Journal liefert Bosse nur für die ausgewählte Instanz; nicht stören, wenn es offen ist
    if EncounterJournal and EncounterJournal:IsShown() then return order end
    if not pcall(EJ_SelectInstance, instanceId) then return order end
    for i = 1, 30 do
        local ok, name, _, encId = pcall(EJ_GetEncounterInfoByIndex, i)
        if not ok or not encId then break end
        order[#order + 1] = { id = encId, name = name }
    end
    if #order > 0 then ejOrder[instanceId] = order end
    return order
end

local function encounterName(id, fallback)
    if fallback and fallback ~= "" then return fallback end
    if id == 0 then return L.NO_BOSS end -- QE Live ohne Zuordnung
    if EJ_GetEncounterInfo and id and id > 0 then
        local ok, name = pcall(EJ_GetEncounterInfo, id)
        if ok and name then return name end
    end
    return L.TT_BOSS .. " " .. tostring(id or "?")
end

-- Raid in Bossgruppen aufteilen (Journal-Reihenfolge, auch Bosse ohne Upgrade)
local function buildBossGroups(inst)
    local byId, byName = {}, {}
    for _, it in ipairs(inst.items) do
        local id = it.encounterId or 0
        local g = byId[id]
        if not g then
            g = { id = id, name = encounterName(id, it.encounter), items = {} }
            byId[id] = g
            byName[EL.norm(g.name)] = g
        end
        g.items[#g.items + 1] = it
    end
    local groups, used = {}, {}
    for _, enc in ipairs(getEncounterOrder(inst.instanceId)) do
        local g = byId[enc.id] or byName[EL.norm(enc.name)]
        if g then used[g] = true else g = { id = enc.id, name = enc.name, items = {} } end
        groups[#groups + 1] = g
    end
    local rest = {}
    for _, g in pairs(byId) do if not used[g] then rest[#rest + 1] = g end end
    table.sort(rest, function(a, b) return a.items[1].dps > b.items[1].dps end)
    for _, g in ipairs(rest) do groups[#groups + 1] = g end
    for _, g in ipairs(groups) do g.best = g.items[1] and g.items[1].pct or 0 end
    return groups
end

local function CreateListPanel(parent, kind)
    local p = CreatePanel(parent)
    p.kind = kind
    p.expanded = {}
    p.headerPool, p.itemPool, p.sectionPool = {}, {}, {}

    local colInst = SectionLabel(p, kind == "raid" and "COL_BOSS" or kind == "bonus" and "COL_SOURCE" or "COL_DUNGEON")
    colInst:SetPoint("TOPLEFT", 14, 0)
    local colPct = SectionLabel(p, "COL_BEST")
    colPct:SetPoint("TOPRIGHT", -30, 0)

    -- Umschalter: vorhandene Items ausblenden
    local ownBtn = CreateFrame("Button", nil, p)
    ownBtn:SetHeight(14)
    ownBtn:SetPoint("TOPRIGHT", -150, 1)
    ownBtn.text = Text(ownBtn, 10, T.textDim)
    ownBtn.text:SetPoint("RIGHT")
    ownBtn:SetScript("OnClick", function()
        EL.db.ui.hideOwned = not EL.db.ui.hideOwned
        UI:Refresh()
    end)
    ownBtn:SetScript("OnEnter", function(b) b.text:SetTextColor(1, 1, 1) end)
    ownBtn:SetScript("OnLeave", function(b) local c = T.textDim b.text:SetTextColor(c[1], c[2], c[3]) end)
    p.ownBtn = ownBtn

    local scroll, content = ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 0, -20)
    scroll:SetPoint("BOTTOMRIGHT", -14, 0)
    p.scroll, p.content = scroll, content
    scroll.onResize = function() if p:IsVisible() then p:Refresh() end end

    local empty = Text(content, 13, T.textDim)
    empty:SetPoint("TOPLEFT", 0, -60)
    empty:SetPoint("RIGHT", scroll, "RIGHT")
    empty:SetJustifyH("CENTER")
    empty:SetWordWrap(true)
    LT(empty, function() return L.EMPTY_LIST end)
    p.empty = empty

    -- Überschrift (Raidname)
    function p:GetSection(i)
        local s = self.sectionPool[i]
        if s then return s end
        s = CreateFrame("Frame", nil, content)
        s:SetHeight(44)
        s.title = Text(s, 17, T.accent)
        s.title:SetPoint("BOTTOMLEFT", 2, 12)
        s.diff = Text(s, 11, T.textDim)
        s.diff:SetPoint("BOTTOMLEFT", s.title, "BOTTOMRIGHT", 10, 1)
        s.pct = Text(s, 11, T.textDim)
        s.pct:SetPoint("BOTTOMRIGHT", -16, 13)
        s.pct:SetJustifyH("RIGHT")
        local line = Tex(s, "ARTWORK", T.border)
        line:SetPoint("BOTTOMLEFT", 0, 4)
        line:SetPoint("BOTTOMRIGHT", 0, 4)
        line:SetHeight(1)
        self.sectionPool[i] = s
        return s
    end

    local function CreatePortButton(row)
        local b = CreateFrame("Button", nil, row, "SecureActionButtonTemplate")
        b:SetSize(HEADER_H - 8, HEADER_H - 8)
        b:SetPoint("LEFT", 30, 0)
        b:RegisterForClicks("AnyUp", "AnyDown")
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.border = Border(b, T.border)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.15)
        b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
        b.cd:SetAllPoints()
        b:SetScript("OnEnter", function(self)
            row.bg:SetVertexColor(unpack(T.panelHover))
            if not self.spellId then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(self.spellId)
            GameTooltip:AddLine(" ")
            if self.known then
                GameTooltip:AddLine(L.PORT_CLICK, T.good[1], T.good[2], T.good[3])
            else
                GameTooltip:AddLine(L.PORT_NOT_LEARNED, T.accent[1], T.accent[2], T.accent[3], true)
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function()
            row.bg:SetVertexColor(unpack(T.panel))
            GameTooltip:Hide()
        end)
        return b
    end

    local function UpdatePortButton(b, spellId)
        b.spellId = spellId
        b.known = spellId and isSpellKnown(spellId) or false
        if spellId then
            local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellId)
            b.icon:SetTexture(tex or 134400)
        else
            b.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        end
        b.icon:SetDesaturated(not b.known)
        b.icon:SetAlpha(b.known and 1 or 0.45)
        b.border:SetColor(b.known and T.accent or T.border)
        if b.known then
            b:SetAttribute("type", "spell")
            b:SetAttribute("spell", spellId)
            pcall(function()
                local cd = C_Spell.GetSpellCooldown(spellId)
                if cd and cd.duration and cd.duration > 1.5 then
                    b.cd:SetCooldown(cd.startTime, cd.duration)
                else
                    b.cd:Clear()
                end
            end)
        else
            b:SetAttribute("type", nil)
            b:SetAttribute("spell", nil)
            b.cd:Clear()
        end
    end

    function p:GetHeader(i)
        local row = self.headerPool[i]
        if row then return row end
        row = CreateFrame("Button", nil, content)
        row:SetHeight(HEADER_H)
        row.bg = Fill(row, T.panel)
        row.bar = Tex(row, "ARTWORK", T.accent)
        row.bar:SetPoint("TOPLEFT")
        row.bar:SetPoint("BOTTOMLEFT")
        row.bar:SetWidth(3)
        row.arrow = Text(row, 15, T.textDim)
        row.arrow:SetPoint("LEFT", 12, 0)
        row.arrow:SetWidth(14)
        row.name = Text(row, 13, T.text)
        if kind ~= "raid" then
            row.port = CreatePortButton(row)
            row.name:SetPoint("LEFT", row.port, "RIGHT", 10, 0)
        else
            row.name:SetPoint("LEFT", 32, 0)
        end
        row.bossIcon = row:CreateTexture(nil, "ARTWORK")
        row.bossIcon:SetSize(HEADER_H - 8, HEADER_H - 8)
        row.bossIcon:SetPoint("LEFT", 30, 0)
        row.bossIcon:Hide()
        row.diff = Text(row, 11, T.textDim)
        row.diff:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
        row.pct = Text(row, 15, T.text)
        row.pct:SetPoint("RIGHT", -16, 0)
        row.pct:SetJustifyH("RIGHT")
        row.count = Text(row, 11, T.textDim)
        row.count:SetPoint("RIGHT", -110, 0)
        row.count:SetJustifyH("RIGHT")
        row:SetScript("OnEnter", function(r) r.bg:SetVertexColor(unpack(T.panelHover)) end)
        row:SetScript("OnLeave", function(r) r.bg:SetVertexColor(unpack(T.panel)) end)
        row:SetScript("OnClick", function(r)
            if not r.hasItems then return end
            p.expanded[r.key] = not p.expanded[r.key]
            p:Refresh()
        end)
        self.headerPool[i] = row
        return row
    end

    function p:GetItemRow(i)
        local row = self.itemPool[i]
        if row then return row end
        row = CreateFrame("Button", nil, content)
        row:SetHeight(ITEM_H)
        row.bg = Fill(row, T.itemRow)
        row.hl = Fill(row, { 1, 1, 1, 0.05 }, "ARTWORK")
        row.hl:Hide()
        row.icon = row:CreateTexture(nil, "OVERLAY")
        -- goldener Streifen + Schimmer für BiS-Items
        row.bis = CreateFrame("Frame", nil, row)
        row.bis:SetAllPoints()
        local gold = Tex(row.bis, "ARTWORK", { 1, 0.82, 0, 1 })
        gold:SetPoint("TOPLEFT")
        gold:SetPoint("BOTTOMLEFT")
        gold:SetWidth(3)
        Fill(row.bis, { 1, 0.82, 0, 0.07 })
        row.bis:Hide()
        row.icon:SetSize(ITEM_H - 6, ITEM_H - 6)
        row.icon:SetPoint("LEFT", 66, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = Text(row, 12, T.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetWidth(185)
        row.ilvl = Text(row, 11, T.textDim)
        row.ilvl:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
        row.ilvl:SetWidth(34)
        row.boss = Text(row, 11, T.textDim)
        row.boss:SetPoint("LEFT", row.ilvl, "RIGHT", 8, 0)
        row.pct = Text(row, 12, T.text)
        row.pct:SetPoint("RIGHT", -16, 0)
        row.pct:SetJustifyH("RIGHT")
        row.dps = Text(row, 11, T.textDim)
        row.dps:SetPoint("RIGHT", -84, 0)
        row.dps:SetWidth(70)
        row.dps:SetJustifyH("RIGHT")
        row.boss:SetPoint("RIGHT", row.dps, "LEFT", -10, 0)
        row:SetScript("OnEnter", function(r)
            r.hl:Show()
            if not r.item then return end
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            EL.suppressTooltip = true
            pcall(GameTooltip.SetHyperlink, GameTooltip, buildItemString(r.item))
            EL.suppressTooltip = false
            GameTooltip:AddLine(" ")
            local a = T.accent
            local bis = EL:GetBiSTooltip(r.item.itemId, true, r.item.sourceId)
            if bis then GameTooltip:AddLine(bis, 1, 0.82, 0) end
            GameTooltip:AddDoubleLine(L.TT_UPGRADE,
                string.format("+%s %s (%s)", fmtNumber(r.item.dps), r.metric or "DPS", fmtPct(r.item.pct)), a[1], a[2], a[3], 1, 1, 1)
            if r.item.ilvl then
                GameTooltip:AddDoubleLine(L.TT_ILVL, tostring(r.item.ilvl), a[1], a[2], a[3], 1, 1, 1)
            end
            if r.item.sourceId then
                local from = C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(r.item.sourceId)
                GameTooltip:AddLine(L.BIS_CATALYST:format(from or ("Item " .. r.item.sourceId)), 0.6, 0.6, 0.63)
            end
            if r.item.encounter then
                GameTooltip:AddDoubleLine(L.TT_BOSS, r.item.encounter, a[1], a[2], a[3], 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(r) r.hl:Hide() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(r)
            if not r.item then return end
            local _, link = getItemDisplay(r.item)
            if not link then return end
            -- Shift: Chatlink, Strg: Anprobe (wie bei Items im Spiel)
            if HandleModifiedItemClick then
                HandleModifiedItemClick(link)
            elseif IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
                ChatEdit_InsertLink(link)
            end
        end)
        self.itemPool[i] = row
        return row
    end

    local pendingLoad = {}
    local function requestItem(itemId)
        if pendingLoad[itemId] or not Item or not Item.CreateFromItemID then return end
        pendingLoad[itemId] = true
        Item:CreateFromItemID(itemId):ContinueOnItemLoad(function()
            pendingLoad[itemId] = nil
            if p:IsVisible() then p:Refresh() end
        end)
    end

    function p:Refresh()
        -- Sichere Port-Buttons dürfen im Kampf nicht verändert werden
        if InCombatLockdown and InCombatLockdown() then return end
        for _, r in ipairs(self.headerPool) do r:Hide() end
        for _, r in ipairs(self.itemPool) do r:Hide() end
        for _, r in ipairs(self.sectionPool) do r:Hide() end

        local width = math.max(scroll:GetWidth(), 100)
        local y, nh, ni, nsec = 0, 0, 0, 0

        local hideOwned = EL.db.ui.hideOwned
        self.ownBtn.text:SetText((hideOwned and "|c" .. ns.accentHex .. "[x]|r " or "[  ] ") .. L.OPT_OWNED:upper())
        self.ownBtn:SetWidth(self.ownBtn.text:GetStringWidth() + 2)
        local metric -- "DPS" | "HPS" der gerade gezeichneten Instanz
        local function addGroup(key, title, sub, items, best, portId, showBoss, bossId)
            if hideOwned then
                local keep = {}
                for _, it in ipairs(items) do if not EL:IsCovered(it) then keep[#keep + 1] = it end end
                items = keep
                best = keep[1] and keep[1].pct or 0
            end
            nh = nh + 1
            local h = self:GetHeader(nh)
            local n = #items
            h.key = key
            h.hasItems = n > 0
            local open = h.hasItems and self.expanded[key] and true or false
            h.arrow:SetText(n == 0 and "" or (open and "-" or "+"))
            local ac = open and T.accent or T.textDim
            h.arrow:SetTextColor(ac[1], ac[2], ac[3])
            h.bar:SetShown(open)
            h.name:SetText(title)
            local nc = n > 0 and T.text or T.textDim
            h.name:SetTextColor(nc[1], nc[2], nc[3])
            local nBiS = 0
            for _, it in ipairs(items) do if EL:IsBiS(it.itemId, it.sourceId) then nBiS = nBiS + 1 end end
            h.diff:SetText((sub or "") .. (nBiS > 0 and ("  " .. EL.BIS_STAR .. " |cffffd100" .. nBiS .. " BiS|r") or ""))
            h.bossIcon:SetShown(bossId ~= nil)
            if bossId then
                setIcon(h.bossIcon, { boss = bossId })
                if h.port then h.port:Hide() h.port:SetAttribute("type", nil) end
                h.name:ClearAllPoints()
                h.name:SetPoint("LEFT", h.bossIcon, "RIGHT", 10, 0)
            elseif h.port then
                -- Bonus-Reiter: Raidbosse haben keinen Port
                h.port:SetShown(portId ~= nil or self.kind == "dungeon")
                h.name:ClearAllPoints()
                if h.port:IsShown() then
                    UpdatePortButton(h.port, portId)
                    h.name:SetPoint("LEFT", h.port, "RIGHT", 10, 0)
                else
                    h.port:SetAttribute("type", nil)
                    h.name:SetPoint("LEFT", 32, 0)
                end
            end
            if n > 0 then
                h.count:SetText(n == 1 and L.UPGRADE_ONE or L.UPGRADE_N:format(n))
                h.pct:SetFont(FONT, 15, "")
                h.pct:SetText(fmtPct(best))
            else
                h.count:SetText("")
                h.pct:SetFont(FONT, 11, "")
                h.pct:SetText("|cff8a8a90" .. L.NO_UPGRADE .. "|r")
            end
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -y)
            h:SetWidth(width)
            h:Show()
            y = y + HEADER_H

            if open then
                for idx, it in ipairs(items) do
                    ni = ni + 1
                    local r = self:GetItemRow(ni)
                    r.item = it
                    r.metric = metric
                    local name, _, quality, icon = getItemDisplay(it)
                    if not name then requestItem(it.itemId) end
                    local isBiS = EL:IsBiS(it.itemId, it.sourceId)
                    r.icon:SetTexture(icon)
                    r.name:SetText((isBiS and (EL.BIS_STAR .. " |cffffd100BiS|r  ") or "") .. (name or ("Item " .. it.itemId)))
                    r.bis:SetShown(isBiS)
                    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
                    if color then
                        r.name:SetTextColor(color.r, color.g, color.b)
                    else
                        r.name:SetTextColor(T.text[1], T.text[2], T.text[3])
                    end
                    r.ilvl:SetText(it.ilvl and tostring(it.ilvl) or "")
                    r.boss:SetText(showBoss and (it.encounter or "") or "")
                    local covered, have = EL:IsCovered(it)
                    r.icon:SetDesaturated(covered)
                    r.icon:SetAlpha(covered and 0.5 or 1)
                    if covered then
                        r.name:SetTextColor(0.5, 0.5, 0.53)
                        r.boss:SetText("")
                    end
                    r.dps:SetText(covered and ("|cff73d973" .. L.OWNED_TAG:format(have or 0) .. "|r") or ("+" .. fmtNumber(it.dps)))
                    r.pct:SetText(fmtPct(it.pct))
                    local shade = (idx % 2 == 0) and 0.095 or 0.08
                    r.bg:SetVertexColor(shade, shade, shade + 0.01, 1)
                    r:ClearAllPoints()
                    r:SetPoint("TOPLEFT", 0, -y)
                    r:SetWidth(width)
                    r:Show()
                    y = y + ITEM_H
                end
            end
            y = y + 4
        end

        local function addSection(title, diff, hasItems, best)
            nsec = nsec + 1
            local s = self:GetSection(nsec)
            s.title:SetText(title)
            s.diff:SetText(diff or "")
            s.pct:SetText(hasItems and (L.COL_BEST .. "  " .. fmtPct(best)) or "")
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", 0, -y)
            s:SetWidth(width)
            s:Show()
            y = y + 48
        end

        local list = EL:GetInstances(self.kind)
        if self.kind == "bonus" then
            -- Raids: pro Raid eine Überschrift, Bosse nach Upgrade sortiert.
            -- Dungeons: eine gemeinsame Überschrift, Dungeons mit Port-Icon.
            local dungeons = {}
            metric = EL.MetricLabel(list[1])
            for _, inst in ipairs(list) do
                if inst.source == "dungeon" then
                    dungeons[#dungeons + 1] = inst
                else
                    addSection(EL:GetInstanceName(inst), EL.DifficultyLabel(inst.difficulty), #inst.items > 0, inst.bestPct)
                    local groups = buildBossGroups(inst)
                    for i, g in ipairs(groups) do g.order = i end
                    table.sort(groups, function(a, b)
                        if a.best ~= b.best then return a.best > b.best end
                        return a.order < b.order
                    end)
                    for _, g in ipairs(groups) do
                        addGroup(inst._key .. ":" .. tostring(g.id), g.name, nil, g.items, g.best, nil, false, g.id)
                    end
                    y = y + 8
                end
            end
            if #dungeons > 0 then
                local best = dungeons[1].bestPct or 0
                addSection(L.SEC_DUNGEONS, EL.DifficultyLabel(dungeons[1].difficulty), best > 0, best)
                for _, inst in ipairs(dungeons) do
                    addGroup(inst._key, EL:GetInstanceName(inst), nil,
                        inst.items, inst.bestPct, PORTS[inst.instanceId] or false, false)
                end
            end
            self.empty:SetShown(#list == 0)
            content:SetHeight(math.max(y, 1))
            scroll:UpdateBar()
            return
        end
        for _, inst in ipairs(list) do
            metric = EL.MetricLabel(inst)
            if self.kind == "raid" then
                addSection(EL:GetInstanceName(inst), EL.DifficultyLabel(inst.difficulty), #inst.items > 0, inst.bestPct)
                for _, g in ipairs(buildBossGroups(inst)) do
                    addGroup(inst._key .. ":" .. tostring(g.id), g.name, nil, g.items, g.best, nil, false, g.id)
                end
                y = y + 8
            else
                addGroup(inst._key, EL:GetInstanceName(inst), EL.DifficultyLabel(inst.difficulty),
                    inst.items, inst.bestPct, PORTS[inst.instanceId], true)
            end
        end

        self.empty:SetShown(#list == 0)
        content:SetHeight(math.max(y, 1))
        scroll:UpdateBar()
    end

    return p
end

------------------------------------------------------------------------
-- BiS-Liste
------------------------------------------------------------------------

-- Im Reiter gewählte Ansicht, anfangs die aus den Einstellungen
function UI:GetBiSView() return self.bisView or EL:GetBiSPreference() end

local function CreateBiSPanel(parent)
    local p = CreatePanel(parent)
    p.rows = {}
    local ROW_H = 30

    -- Kopfzeile: Spec (bei mehreren Listen umschaltbar) und Fortschritt
    local specBtn = CreateFrame("Button", nil, p)
    specBtn:SetPoint("TOPLEFT", 0, 2)
    specBtn:SetSize(220, 22)
    specBtn.icon = specBtn:CreateTexture(nil, "ARTWORK")
    specBtn.icon:SetSize(20, 20)
    specBtn.icon:SetPoint("LEFT", 0, 0)
    specBtn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    specBtn.text = Text(specBtn, 14, T.text)
    specBtn.text:SetPoint("LEFT", specBtn.icon, "RIGHT", 8, 0)
    local progress = Text(p, 12, T.textDim)
    progress:SetPoint("TOPRIGHT", -14, -3)
    progress:SetJustifyH("RIGHT")
    local views = ViewButtons(p, 64, 22, function() return UI:GetBiSView() end,
        function(v) UI.bisView = v p:Refresh() end)
    views:SetPoint("TOPLEFT", 230, 2)

    local scroll, content = ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 0, -28)
    scroll:SetPoint("BOTTOMRIGHT", -14, 20)
    scroll.onResize = function() if p:IsVisible() then p:Refresh() end end
    local note = Text(p, 10, T.textDim)
    note:SetPoint("BOTTOMLEFT", 2, 0)
    note:SetPoint("RIGHT", -14, 0)

    -- Leerzustand: für diese Spec gibt es (noch) keine Liste
    local empty = CreateFrame("Frame", nil, p)
    empty:SetPoint("TOPLEFT", 0, -50)
    empty:SetPoint("BOTTOMRIGHT", 0, 0)
    local emptyTitle = Text(empty, 15, T.text)
    emptyTitle:SetPoint("TOPLEFT", 0, 0)
    local function shownSpec()
        local cur = EL:GetCurrentSpecId()
        -- Nach einem Spec-Wechsel wieder die eigene Spec zeigen
        if p.lastSpec ~= cur then p.lastSpec, p.specId = cur, nil end
        if p.specId then return p.specId end
        return cur
    end

    -- Specs zum Umschalten: alle mit Liste, dazu die aktuelle
    local function choices()
        local specs, cur = EL:GetBiSSpecs(), EL:GetCurrentSpecId()
        if cur and not tContains(specs, cur) then table.insert(specs, 1, cur) end
        return specs
    end
    specBtn:SetScript("OnClick", function(b)
        local specs = choices()
        if #specs < 2 then return end
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(b, function(_, root)
                for _, id in ipairs(specs) do
                    root:CreateRadio((EL:GetSpecLabel(id)), function() return shownSpec() == id end,
                        function() p.specId = id p:Refresh() end)
                end
            end)
        end
    end)

    local pendingLoad = {}
    local function requestItem(itemId)
        if pendingLoad[itemId] or not Item or not Item.CreateFromItemID then return end
        pendingLoad[itemId] = true
        Item:CreateFromItemID(itemId):ContinueOnItemLoad(function()
            pendingLoad[itemId] = nil
            if p:IsVisible() then p:Refresh() end
        end)
    end

    local function getRow(i)
        local r = p.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, content)
        r:SetHeight(ROW_H)
        r.bg = Fill(r, T.itemRow)
        r.hl = Fill(r, { 1, 1, 1, 0.05 }, "ARTWORK")
        r.hl:Hide()
        r.slot = Text(r, 11, T.textDim)
        r.slot:SetPoint("LEFT", 12, 0)
        r.slot:SetWidth(84)
        r.icon = r:CreateTexture(nil, "OVERLAY")
        r.icon:SetSize(ROW_H - 6, ROW_H - 6)
        r.icon:SetPoint("LEFT", 100, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.right = Text(r, 11, T.text)
        r.right:SetPoint("RIGHT", -14, 0)
        r.right:SetJustifyH("RIGHT")
        r.name = Text(r, 12, T.text)
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
        r.name:SetPoint("RIGHT", r.right, "LEFT", -10, 0)
        r.source = Text(r, 10, T.textDim)
        r.source:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, -1)
        r.source:SetPoint("RIGHT", r.right, "LEFT", -10, 0)
        r:SetScript("OnEnter", function(self)
            self.hl:Show()
            if not self.item then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, buildItemString(self.item))
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self)
            local _, link = getItemDisplay(self.item)
            if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
        end)
        p.rows[i] = r
        return r
    end

    function p:Refresh()
        for _, r in ipairs(self.rows) do r:Hide() end
        local specId = shownSpec()
        local view = UI:GetBiSView()
        local list = EL:GetBiSList(specId, view)
        -- Andere Liste: wieder oben anfangen
        local shown = tostring(specId) .. view
        if self.shownList ~= shown then
            self.shownList = shown
            scroll:SetVerticalScroll(0)
        end
        views:Update()
        local label, icon = L.NO_DATA, nil
        if specId then label, icon = EL:GetSpecLabel(specId) end
        specBtn.icon:SetTexture(icon or 134400)
        specBtn.text:SetText(label .. (#choices() > 1 and "  |cff8a8a90v|r" or ""))
        empty:SetShown(not list)
        scroll:SetShown(list ~= nil)
        note:SetShown(list ~= nil)
        progress:SetText("")
        if not list then
            emptyTitle:SetText(L.BIS_EMPTY:format(EL:GetBiSViewLabel(view), label))
            content:SetHeight(1)
            scroll:UpdateBar()
            return
        end

        local rows, state = EL:GetBiSRows(specId, view)
        local width = math.max(scroll:GetWidth(), 100)
        local y, have, total = 0, 0, 0
        for i, e in ipairs(rows) do
            local r = getRow(i)
            r.item = e
            local name, _, quality, tex = getItemDisplay(e)
            if not name then requestItem(e.itemId) end
            r.icon:SetTexture(tex)
            r.slot:SetText(e.slot)
            local extra = e.tier ~= 3 and L.BIS_ALT
            r.name:SetText((name or ("Item " .. e.itemId)) .. (extra and ("  |cff8a8a90" .. extra .. "|r") or ""))
            local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            if c then r.name:SetTextColor(c.r, c.g, c.b) else r.name:SetTextColor(T.text[1], T.text[2], T.text[3]) end
            r.source:SetText(e.source or "")
            if e.tier == 3 then
                total = total + 1
                if e.owned then have = have + 1 end
            end
            if e.owned then
                r.right:SetText("|cff73d973" .. L.OWNED_TAG:format(e.owned) .. "|r")
            elseif e.upgrade then
                r.right:SetText(fmtPct(e.upgrade.item.pct))
            else
                r.right:SetText("|cff8a8a90" .. L.BIS_MISSING .. "|r")
            end
            local shade = (i % 2 == 0) and 0.095 or 0.08
            r.bg:SetVertexColor(shade, shade, shade + 0.01, 1)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetWidth(width)
            r:Show()
            y = y + ROW_H + 1
        end
        progress:SetText(L.BIS_PROGRESS:format(have, total))
        note:SetText(state == "loading" and L.BIS_LOADING or state == "partial" and L.BIS_PARTIAL
            or EL:IsBiSListOld(list) and L.BIS_OLD:format(fmtDay(list.updated))
            or L.BIS_SOURCE:format(fmtDay(list.updated)))
        content:SetHeight(math.max(y, 1))
        scroll:UpdateBar()
        if state == "loading" and not self.retry then
            self.retry = true
            C_Timer.After(0.5, function()
                self.retry = nil
                if self:IsVisible() then self:Refresh() end
            end)
        end
    end
    return p
end

------------------------------------------------------------------------
-- Wochenplan
------------------------------------------------------------------------

local function CreatePlanPanel(parent)
    local p = CreatePanel(parent)
    p.rows, p.sections = {}, {}
    local scroll, content = ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -14, 0)
    scroll.onResize = function() if p:IsVisible() then p:Refresh() end end

    local empty = Text(content, 13, T.textDim)
    empty:SetPoint("TOPLEFT", 0, -60)
    empty:SetPoint("RIGHT", scroll, "RIGHT")
    empty:SetJustifyH("CENTER")
    LT(empty, function() return L.EMPTY_LIST end)

    local note = Text(content, 10, T.textDim)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(true)

    local function section(i)
        local sct = p.sections[i]
        if sct then return sct end
        sct = CreateFrame("Frame", nil, content)
        sct:SetHeight(40)
        sct.title = Text(sct, 15, T.accent)
        sct.title:SetPoint("BOTTOMLEFT", 2, 10)
        sct.right = Text(sct, 10, T.textDim)
        sct.right:SetPoint("BOTTOMRIGHT", -16, 11)
        local line = Tex(sct, "ARTWORK", T.border)
        line:SetPoint("BOTTOMLEFT", 0, 4)
        line:SetPoint("BOTTOMRIGHT", 0, 4)
        line:SetHeight(1)
        p.sections[i] = sct
        return sct
    end

    local function row(i)
        local r = p.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, content)
        r:SetHeight(40)
        r.bg = Fill(r, T.panel)
        r.rank = Text(r, 12, T.textDim)
        r.rank:SetPoint("LEFT", 12, 0)
        r.rank:SetWidth(20)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(28, 28)
        r.icon:SetPoint("LEFT", 34, 0)
        r.name = Text(r, 13, T.text)
        r.name:SetPoint("TOPLEFT", 72, -6)
        r.sub = Text(r, 10, T.textDim)
        r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
        r.value = Text(r, 15, T.text)
        r.value:SetPoint("RIGHT", -16, 0)
        r.value:SetJustifyH("RIGHT")
        p.rows[i] = r
        return r
    end

    function p:Refresh()
        for _, r in ipairs(self.rows) do r:Hide() end
        for _, sct in ipairs(self.sections) do sct:Hide() end
        local width = math.max(scroll:GetWidth(), 100)
        local plan = EL:BuildWeeklyPlan()
        local y, nr, nsec = 0, 0, 0
        local function addSection(title, right)
            nsec = nsec + 1
            local sct = section(nsec)
            sct.title:SetText(title)
            sct.right:SetText(right or "")
            sct:ClearAllPoints()
            sct:SetPoint("TOPLEFT", 0, -y)
            sct:SetWidth(width)
            sct:Show()
            y = y + 44
        end
        local function addRow(rank, name, sub, value, icon)
            nr = nr + 1
            local r = row(nr)
            r.rank:SetText(rank or "")
            setIcon(r.icon, icon)
            r.name:SetText(name)
            r.sub:SetText(sub or "")
            r.value:SetText(value)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetWidth(width)
            r:Show()
            y = y + 44
        end

        local any = #plan.vault > 0 or #plan.dungeons > 0 or #plan.bosses > 0 or plan.bonus
        empty:SetShown(not any)
        if any then
            if #plan.vault > 0 then
                addSection(L.PLAN_VAULT, L.PLAN_VAULT_HINT)
                for _, v in ipairs(plan.vault) do
                    addRow(nil, v.key == "dungeon" and L.PLAN_VAULT_DUNGEON or L.PLAN_VAULT_RAID,
                        L.PLAN_SLOTS:format(fmtPct(v.ev[1]), fmtPct(v.ev[2]), fmtPct(v.ev[3])),
                        fmtPct(v.ev[3]), { tex = v.key == "dungeon" and "Interface\\Icons\\INV_Relics_Hourglass"
                            or "Interface\\Icons\\Achievement_Boss_Ragnaros" })
                end
            end
            if #plan.dungeons > 0 then
                addSection(L.PLAN_DUNGEONS, L.PLAN_EV)
                for i = 1, math.min(#plan.dungeons, 8) do
                    local e = plan.dungeons[i]
                    addRow(tostring(i), EL:GetInstanceName(e.inst),
                        L.PLAN_SUB:format(EL.DifficultyLabel(e.inst.difficulty), e.n, fmtPct(e.best)), fmtPct(e.ev),
                        { dungeon = e.inst.instanceId })
                end
            end
            if #plan.bosses > 0 then
                addSection(L.PLAN_BOSSES, L.PLAN_EV)
                for i = 1, math.min(#plan.bosses, 8) do
                    local e = plan.bosses[i]
                    addRow(tostring(i), e.name or ("#" .. tostring(e.encounterId)),
                        L.PLAN_SUB:format(EL:GetInstanceName(e.inst) .. " " .. EL.DifficultyLabel(e.inst.difficulty), e.n, fmtPct(e.best)),
                        fmtPct(e.ev), { boss = e.encounterId })
                end
            end
            if plan.bonus and EL:IsBonusEnabled() then
                addSection(L.PLAN_BONUS)
                local it = plan.bonus.item
                local where = EL:GetInstanceName(plan.bonus.inst)
                if it and it.encounter and plan.bonus.inst.source ~= "dungeon" then where = it.encounter .. " · " .. where end
                local name = it and getItemDisplay(it)
                local isRaid = plan.bonus.inst.source ~= "dungeon" and it and it.encounterId and it.encounterId > 0
                addRow(nil, where, name or "", fmtPct(plan.bonus.best),
                    isRaid and { boss = it.encounterId } or { dungeon = plan.bonus.inst.instanceId })
            end
            note:ClearAllPoints()
            note:SetPoint("TOPLEFT", 4, -(y + 6))
            note:SetWidth(width - 8)
            note:SetText(L.PLAN_NOTE .. (plan.exact and "" or ("\n" .. L.PLAN_APPROX)))
            note:Show()
            y = y + 6 + note:GetStringHeight() + 10
        else
            note:Hide()
        end
        content:SetHeight(math.max(y, 1))
        scroll:UpdateBar()
    end

    return p
end

------------------------------------------------------------------------
-- Gruppen-Übersicht
------------------------------------------------------------------------

local function CreateGroupPanel(parent)
    local p = CreatePanel(parent)
    p.rows, p.sections = {}, {}
    local scroll, content = ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -14, 0)
    scroll.onResize = function() if p:IsVisible() then p:Refresh() end end

    local note = Text(content, 10, T.textDim)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(true)

    local function section(i)
        local sct = p.sections[i]
        if sct then return sct end
        sct = CreateFrame("Frame", nil, content)
        sct:SetHeight(40)
        sct.title = Text(sct, 15, T.accent)
        sct.title:SetPoint("BOTTOMLEFT", 2, 10)
        sct.right = Text(sct, 10, T.textDim)
        sct.right:SetPoint("BOTTOMRIGHT", -16, 11)
        local line = Tex(sct, "ARTWORK", T.border)
        line:SetPoint("BOTTOMLEFT", 0, 4)
        line:SetPoint("BOTTOMRIGHT", 0, 4)
        line:SetHeight(1)
        p.sections[i] = sct
        return sct
    end

    local function row(i)
        local r = p.rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, content)
        r:SetHeight(40)
        r.bg = Fill(r, T.panel)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(28, 28)
        r.icon:SetPoint("LEFT", 10, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 13, T.text)
        r.name:SetPoint("TOPLEFT", 48, -6)
        r.sub = Text(r, 10, T.textDim)
        r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
        r.sub:SetPoint("RIGHT", -110, 0)
        r.sub:SetWordWrap(false)
        r.value = Text(r, 14, T.text)
        r.value:SetPoint("RIGHT", -16, 0)
        r.value:SetJustifyH("RIGHT")
        p.rows[i] = r
        return r
    end

    local function dungeonIcon(id)
        local spell = PORTS[id]
        local tex = spell and C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spell)
        if tex then return tex end
        if EJ_GetInstanceInfo then
            local ok, _, _, _, _, buttonImage = pcall(EJ_GetInstanceInfo, id)
            if ok and buttonImage then return buttonImage end
        end
        return 134400
    end

    local function encounterInfo(id)
        if EJ_GetEncounterInfo then
            local ok, name = pcall(EJ_GetEncounterInfo, id)
            if ok and name then return name end
        end
        return "#" .. id
    end

    function p:Refresh()
        for _, r in ipairs(self.rows) do r:Hide() end
        for _, sct in ipairs(self.sections) do sct:Hide() end
        local width = math.max(scroll:GetWidth(), 100)
        local y, nr, nsec = 0, 0, 0
        local function addSection(title, right)
            nsec = nsec + 1
            local sct = section(nsec)
            sct.title:SetText(title)
            sct.right:SetText(right or "")
            sct:ClearAllPoints()
            sct:SetPoint("TOPLEFT", 0, -y)
            sct:SetWidth(width)
            sct:Show()
            y = y + 44
        end
        local function addRow(icon, name, sub, value, isAtlas)
            nr = nr + 1
            local r = row(nr)
            if type(icon) == "table" then setIcon(r.icon, icon)
            elseif isAtlas then setIcon(r.icon, { atlas = icon })
            else setIcon(r.icon, { tex = icon }) end
            r.name:SetText(name)
            r.sub:SetText(sub or "")
            r.value:SetText(value or "")
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetWidth(width)
            r:Show()
            y = y + 44
        end

        -- Teilnehmer sammeln: ich + Mitglieder mit Daten
        local me = UnitName and UnitName("player") or "?"
        local people = {}
        local mine = EL:GetShareSummary()
        if mine then people[#people + 1] = { name = me, data = mine } end
        local without = {}
        for _, n in ipairs(EL:GetGroupMembers()) do
            if EL.group[n] then people[#people + 1] = { name = n, data = EL.group[n] }
            else without[#without + 1] = n end
        end

        addSection(L.GRP_MEMBERS, L.GRP_MEMBERS_HINT:format(#people))
        for _, pe in ipairs(people) do
            local prof = { spec = pe.data.spec, class = pe.data.class, name = pe.name }
            local icon, atlas = EL:GetSpecIcon(prof)
            local spec = pe.data.spec and pe.data.spec or "?"
            local keyText = L.GRP_NO_KEY
            if pe.data.keyMap then
                local _, keyName = EL:ResolveKeystoneMap(pe.data.keyMap)
                keyText = (keyName or ("#" .. pe.data.keyMap)) .. " +" .. (pe.data.keyLevel or "?")
            end
            addRow(icon, pe.name .. (pe.name == me and ("  |cff8a8a90" .. L.GRP_YOU .. "|r") or ""),
                spec .. (pe.data.t and ("   ·   " .. L.AS_OF:format(fmtDate(pe.data.t))) or ""),
                "|cffc8c8cc" .. keyText .. "|r", atlas)
        end
        if #without > 0 then
            addRow("Interface\\Icons\\INV_Misc_QuestionMark", L.GRP_WITHOUT, table.concat(without, ", "), nil)
        end

        local function addRanking(title, field, nameFn, iconFn)
            local ids = {}
            for _, pe in ipairs(people) do
                for id in pairs(pe.data[field] or {}) do ids[id] = true end
            end
            local list = {}
            for id in pairs(ids) do
                local entries, sum = {}, 0
                for _, pe in ipairs(people) do
                    local v = pe.data[field] and pe.data[field][id]
                    if v and v > 0 then entries[#entries + 1] = { name = pe.name, v = v } sum = sum + v end
                end
                table.sort(entries, function(a, b) return a.v > b.v end)
                list[#list + 1] = { id = id, entries = entries, sum = sum }
            end
            if #list == 0 then return end
            table.sort(list, function(a, b) if a.sum ~= b.sum then return a.sum > b.sum end return a.id < b.id end)
            addSection(title, L.GRP_SUM)
            for _, e in ipairs(list) do
                local parts = {}
                for i, en in ipairs(e.entries) do
                    local col = i == 1 and ("|c" .. ns.accentHex) or "|cffc8c8cc"
                    parts[#parts + 1] = col .. en.name .. " " .. fmtPct(en.v) .. "|r"
                end
                addRow(iconFn(e.id), nameFn(e.id), #parts > 0 and table.concat(parts, "   ·   ") or ("|cff8a8a90" .. L.NO_UPGRADE .. "|r"),
                    e.sum > 0 and fmtPct(e.sum) or "")
            end
        end
        -- Keys der Gruppe, bewertet nach dem Gesamtgewinn im jeweiligen Dungeon
        local keys = {}
        for _, pe in ipairs(people) do
            if pe.data.keyMap then
                local instId, keyName = EL:ResolveKeystoneMap(pe.data.keyMap)
                local entries, sum = {}, 0
                for _, q in ipairs(people) do
                    local v = instId and q.data.d and q.data.d[instId]
                    if v and v > 0 then entries[#entries + 1] = { name = q.name, v = v } sum = sum + v end
                end
                table.sort(entries, function(a, b) return a.v > b.v end)
                keys[#keys + 1] = { owner = pe.name, name = keyName or ("#" .. pe.data.keyMap), level = pe.data.keyLevel,
                    instId = instId, entries = entries, sum = sum }
            end
        end
        if #keys > 0 then
            table.sort(keys, function(a, b) if a.sum ~= b.sum then return a.sum > b.sum end return (a.level or 0) > (b.level or 0) end)
            addSection(L.GRP_KEYS, L.GRP_SUM)
            for i, k in ipairs(keys) do
                local parts = {}
                for j, en in ipairs(k.entries) do
                    parts[#parts + 1] = (j == 1 and ("|c" .. ns.accentHex) or "|cffc8c8cc") .. en.name .. " " .. fmtPct(en.v) .. "|r"
                end
                local title = k.name .. " +" .. (k.level or "?") .. "   |cff8a8a90" .. L.GRP_KEY_OF:format(k.owner) .. "|r"
                if i == 1 and k.sum > 0 then title = title .. "   |c" .. ns.accentHex .. L.GRP_BEST_KEY .. "|r" end
                addRow(k.instId and dungeonIcon(k.instId) or "Interface\\Icons\\INV_Relics_Hourglass", title,
                    #parts > 0 and table.concat(parts, "   ·   ") or ("|cff8a8a90" .. L.NO_UPGRADE .. "|r"),
                    k.sum > 0 and fmtPct(k.sum) or "")
            end
        end

        addRanking(L.PLAN_DUNGEONS, "d", function(id) return EL:GetInstanceName({ instanceId = id }) end, dungeonIcon)
        addRanking(L.PLAN_BOSSES, "r", encounterInfo, function(id) return { boss = id } end)

        note:ClearAllPoints()
        note:SetPoint("TOPLEFT", 4, -(y + 6))
        note:SetWidth(width - 8)
        note:SetText(L.GRP_NOTE)
        y = y + 6 + note:GetStringHeight() + 10
        content:SetHeight(math.max(y, 1))
        scroll:UpdateBar()
    end

    return p
end

------------------------------------------------------------------------
-- Einstellungen
------------------------------------------------------------------------

local function CreateSettingsPanel(parent)
    local p = CreatePanel(parent)
    local scroll, content = ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -14, 0)
    local ui = function() return EL.db.ui end
    local y = 0
    local widgets = {}

    local function section(key)
        local t = Text(content, 15, T.accent)
        t:SetPoint("TOPLEFT", 2, -(y + 14))
        LT(t, function() return L[key] end)
        local line = Tex(content, "ARTWORK", T.border)
        line:SetPoint("TOPLEFT", 0, -(y + 36))
        line:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
        line:SetHeight(1)
        y = y + 46
    end

    -- Zeile mit Titel, Beschreibung und rechtem Bedienelement
    local function rowFrame(labelKey, descKey)
        local r = CreateFrame("Frame", nil, content)
        r:SetHeight(42)
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
        r.bg = Fill(r, T.panel)
        r.label = Text(r, 13, T.text)
        r.label:SetPoint("TOPLEFT", 14, -7)
        LT(r.label, function() return L[labelKey] end)
        r.desc = Text(r, 10, T.textDim)
        r.desc:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -3)
        r.desc:SetPoint("RIGHT", -150, 0)
        r.desc:SetWordWrap(false)
        LT(r.desc, function() return L[descKey] end)
        y = y + 46
        return r
    end

    local function toggle(labelKey, descKey, get, set)
        local r = rowFrame(labelKey, descKey)
        local b = FlatButton(r, "", 70, 24)
        b:SetPoint("RIGHT", -14, 0)
        function r:Update()
            local on = get()
            b.active = on
            b.text:SetText(on and L.ON or L.OFF)
            local c = on and T.accent or T.textDim
            b.text:SetTextColor(c[1], c[2], c[3])
            b.border:SetColor(on and T.accent or T.border)
        end
        b:SetScript("OnClick", function() set(not get()) r:Update() UI:UpdateChrome() end)
        widgets[#widgets + 1] = r
    end

    local function stepper(labelKey, descKey, values, get, set, fmt)
        local r = rowFrame(labelKey, descKey)
        local nextB = FlatButton(r, ">", 24, 24)
        nextB:SetPoint("RIGHT", -14, 0)
        local val = Text(r, 12, T.text)
        val:SetPoint("RIGHT", nextB, "LEFT", -8, 0)
        val:SetWidth(60)
        val:SetJustifyH("CENTER")
        local prevB = FlatButton(r, "<", 24, 24)
        prevB:SetPoint("RIGHT", val, "LEFT", -8, 0)
        local function idx()
            local cur = get()
            for i, v in ipairs(values) do if math.abs(v - cur) < 1e-6 then return i end end
            return 1
        end
        function r:Update() val:SetText(fmt(get())) end
        prevB:SetScript("OnClick", function() set(values[math.max(1, idx() - 1)]) r:Update() end)
        nextB:SetScript("OnClick", function() set(values[math.min(#values, idx() + 1)]) r:Update() end)
        widgets[#widgets + 1] = r
    end

    -- BiS-Liste: eigener Abschnitt ganz oben, weil sie am häufigsten umgestellt wird
    section("SET_SEC_BIS")
    local bisRow = rowFrame("SET_BIS", "SET_BIS_DESC")
    local bisButtons = ViewButtons(bisRow, 64, 24, function() return EL:GetBiSPreference() end,
        function(v) ui().bisView = v UI.bisView = nil end)
    bisButtons:SetPoint("RIGHT", -14, 0)
    bisRow.desc:SetPoint("RIGHT", bisButtons, "LEFT", -10, 0)
    function bisRow:Update() bisButtons:Update() end
    widgets[#widgets + 1] = bisRow

    -- Farbthema ---------------------------------------------------------
    section("SET_SEC_LOOK")
    local themeRow = CreateFrame("Frame", nil, content)
    themeRow:SetHeight(96)
    themeRow:SetPoint("TOPLEFT", 0, -y)
    themeRow:SetPoint("RIGHT", scroll, "RIGHT", 0, 0)
    Fill(themeRow, T.panel)
    local themeLabel = Text(themeRow, 13, T.text)
    themeLabel:SetPoint("TOPLEFT", 14, -8)
    LT(themeLabel, function() return L.SET_THEME end)
    local swatches = {}
    for i, th in ipairs(EL.THEMES) do
        local b = CreateFrame("Button", nil, themeRow)
        b:SetSize(64, 60)
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 72, -30)
        b.bg = Fill(b, { 0.08, 0.08, 0.09, 1 })
        b.border = Border(b, T.border)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(34, 34)
        b.icon:SetPoint("TOP", 0, -5)
        b.icon:SetTexture("Interface\\AddOns\\EasiiLoot\\media\\logo_" .. th.key)
        b.name = Text(b, 10, T.textDim)
        b.name:SetPoint("BOTTOM", 0, 5)
        LT(b.name, function() return L[th.label] end)
        b.theme = th
        local r = tonumber(th.hex:sub(1, 2), 16) / 255
        local g = tonumber(th.hex:sub(3, 4), 16) / 255
        local bl = tonumber(th.hex:sub(5, 6), 16) / 255
        b.color = { r, g, bl }
        b:SetScript("OnClick", function()
            ui().theme = th.key
            p:UpdateTheme()
        end)
        b:SetScript("OnEnter", function(self) self.bg:SetVertexColor(0.14, 0.14, 0.16, 1) end)
        b:SetScript("OnLeave", function(self) self.bg:SetVertexColor(0.08, 0.08, 0.09, 1) end)
        swatches[i] = b
    end
    local reloadBtn = FlatButton(themeRow, "", 150, 26, "primary")
    reloadBtn:SetPoint("TOPRIGHT", -14, -6)
    reloadBtn:SetScript("OnClick", function()
        if InCombatLockdown and InCombatLockdown() then return end
        ReloadUI()
    end)
    function p:UpdateTheme()
        local sel = ui().theme or "red"
        for _, b in ipairs(swatches) do
            local on = b.theme.key == sel
            b.border:SetColor(on and b.color or T.border)
            local c = on and b.color or T.textDim
            b.name:SetTextColor(c[1], c[2], c[3])
        end
        local pending = sel ~= (ns.themeKey or "red")
        reloadBtn.text:SetText(L.SET_APPLY_RELOAD)
        reloadBtn:SetShown(pending)
    end
    y = y + 100
    stepper("SET_SCALE", "SET_SCALE_DESC", { 0.8, 0.85, 0.9, 0.95, 1, 1.05, 1.1, 1.15, 1.2 },
        function() return ui().scale or 1 end,
        function(v) ui().scale = v parent:SetScale(v) end,
        function(v) return string.format("%d %%", v * 100 + 0.5) end)
    toggle("SET_MINIMAP", "SET_MINIMAP_DESC",
        function() return not (ui().minimap and ui().minimap.hide) end,
        function(v)
            ui().minimap = ui().minimap or {}
            ui().minimap.hide = not v
            if EL.UpdateMinimapButton then EL:UpdateMinimapButton() end
        end)

    -- Loot ---------------------------------------------------------------
    section("SET_SEC_LOOT")
    toggle("OPT_TOOLTIP", "SET_TOOLTIP_DESC", function() return ui().tooltip ~= false end,
        function(v) ui().tooltip = v end)
    toggle("OPT_LFG", "SET_LFG_DESC", function() return ui().lfg ~= false end,
        function(v) ui().lfg = v EL:RefreshLFG() end)
    toggle("OPT_LOOT", "SET_LOOT_DESC", function() return ui().lootPopup ~= false end,
        function(v) ui().lootPopup = v end)
    toggle("OPT_ROLLS", "SET_ROLLS_DESC", function() return ui().rolls ~= false end,
        function(v) ui().rolls = v EL:RefreshRolls() end)
    toggle("SET_SOUND", "SET_SOUND_DESC", function() return ui().lootSound ~= false end,
        function(v) ui().lootSound = v end)
    stepper("SET_MINPCT", "SET_MINPCT_DESC", { 0.05, 0.1, 0.25, 0.5, 1, 2 },
        function() return ui().lootMinPct or 0.1 end,
        function(v) ui().lootMinPct = v end,
        function(v) return fmtPct(v) end)
    toggle("OPT_OWNED", "SET_OWNED_DESC", function() return ui().hideOwned == true end,
        function(v) ui().hideOwned = v end)

    -- Daten & Gruppe ---------------------------------------------------
    section("SET_SEC_DATA")
    stepper("SET_STALE", "SET_STALE_DESC", { 3, 5, 7, 10, 14, 21 },
        function() return ui().staleDays or 7 end,
        function(v) ui().staleDays = v end,
        function(v) return L.SET_DAYS:format(v) end)
    toggle("SET_BONUS", "SET_BONUS_DESC", function() return not ui().hideBonus end,
        function(v) ui().hideBonus = not v end)
    toggle("SET_SHARE", "SET_SHARE_DESC", function() return ui().shareGroup ~= false end,
        function(v) ui().shareGroup = v if v and EL.ShareWithGroup then EL:ShareWithGroup(1) end end)

    content:SetHeight(y + 10)

    function p:Refresh()
        for _, w in ipairs(widgets) do w:Update() end
        self:UpdateTheme()
        scroll:UpdateBar()
    end
    return p
end

------------------------------------------------------------------------
-- Profilmenü
------------------------------------------------------------------------

function UI:ShowProfileMenu(owner)
    local profiles = EL:GetProfiles()
    if #profiles == 0 then return end
    local _, activeKey = EL:GetActiveProfile()
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            root:CreateTitle(L.PROFILES)
            -- Ohne eigene Daten: Eintrag, um von einem anderen Charakter wieder zurückzuwechseln
            if not profiles[1].own then
                root:CreateRadio(EL:GetPlayerKey() .. "  |cff8a8a90" .. L.NO_DATA .. "|r",
                    function() return activeKey == nil end, function() EL:SetActiveProfile(nil) end)
            end
            for _, e in ipairs(profiles) do
                local label = EL:GetSpecIconMarkup(e.profile, 16) .. EL:GetProfileLabel(e.profile) .. "  |cff8a8a90" .. (e.profile.realm or "") .. "|r"
                root:CreateRadio(label, function() return e.key == activeKey end,
                    function() EL:SetActiveProfile(e.key) end)
            end
        end)
    else
        -- Fallback: zum nächsten Profil wechseln
        local nextKey = profiles[1].key
        for i, e in ipairs(profiles) do
            if e.key == activeKey then nextKey = (profiles[i + 1] or profiles[1]).key break end
        end
        EL:SetActiveProfile(nextKey)
    end
end

------------------------------------------------------------------------
-- Öffentliche UI-Funktionen
------------------------------------------------------------------------

function UI:UpdateChrome()
    local f = self.frame
    if not f then return end
    local profile = EL:GetActiveProfile()
    local counts = { raid = 0, dungeon = 0 }
    if profile then
        f.profName:SetText(EL:GetProfileLabel(profile))
        local icon, isAtlas = EL:GetSpecIcon(profile)
        if isAtlas then f.profIcon:SetAtlas(icon) f.profIcon:SetTexCoord(0, 1, 0, 1)
        else f.profIcon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark") f.profIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
        f.profIcon:Show()
        f.profDate:SetText(L.AS_OF:format(fmtDate(profile.simmedAt or profile.updated)))
        local w = EL:GetDataWarnings(profile)
        local warn = {}
        if w and w.specMismatch then warn[#warn + 1] = L.WARN_NO_SPEC_SHORT:format(w.specMismatch) end
        if w and w.stale then warn[#warn + 1] = L.WARN_STALE_SHORT:format(w.days) end
        if w and #w.changed > 0 then warn[#warn + 1] = L.WARN_GEAR_SHORT:format(#w.changed) end
        f.profWarn:SetText(table.concat(warn, "\n"))
        local n = #EL:GetProfiles()
        f.profArrow:SetText(n > 1 and ("(" .. n .. ")  v") or "")
        for _, inst in pairs(profile.instances or {}) do
            if #inst.items > 0 then counts[inst.kind] = (counts[inst.kind] or 0) + 1 end
        end
    else
        f.profName:SetText(L.NO_DATA)
        f.profIcon:Hide()
        f.profDate:SetText("")
        f.profWarn:SetText("")
        local n = #EL:GetProfiles()
        f.profArrow:SetText(n > 0 and ("(" .. n .. ")  v") or "")
    end
    local idx = 0
    for _, b in ipairs(f.navButtons) do
        local c = counts[b.key]
        b.badge:SetText(c and c > 0 and tostring(c) or "")
        local vis = tabVisible(b.tab)
        b:SetShown(vis)
        if vis then
            idx = idx + 1
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 0, -NAV_TOP - (idx - 1) * NAV_STEP)
        end
    end
    for _, lb in ipairs(f.langButtons) do
        local on = lb.code == ns.lang
        lb.border:SetColor(on and T.accent or T.border)
        local c = on and T.accent or T.textDim
        lb.text:SetTextColor(c[1], c[2], c[3])
        lb.active = on
    end
end

function UI:Ensure()
    if self.frame then return self.frame end
    local f = CreateMainFrame()
    self.frame = f
    f.panels.import = CreateImportPanel(f)
    f.panels.dungeon = CreateListPanel(f, "dungeon")
    f.panels.raid = CreateListPanel(f, "raid")
    f.panels.bonus = CreateListPanel(f, "bonus")
    f.panels.bis = CreateBiSPanel(f)
    f.panels.plan = CreatePlanPanel(f)
    f.panels.group = CreateGroupPanel(f)
    f.panels.settings = CreateSettingsPanel(f)
    f:SetScale(EL.db.ui.scale or 1)
    self:SelectTab(EL.db.ui.lastTab or "import")
    return f
end

function UI:SelectTab(key)
    local f = self.frame
    if key == "bonus" and not EL:IsBonusEnabled() then key = "dungeon" end
    if not f or not f.panels[key] then return end
    self.current = key
    EL.db.ui.lastTab = key
    for k, panel in pairs(f.panels) do panel:SetShown(k == key) end
    for _, b in ipairs(f.navButtons) do b:SetActive(b.key == key) end
    if f.gear then
        local c = key == "settings" and T.accent or T.textDim
        f.gear.icon:SetVertexColor(c[1], c[2], c[3])
        local lc = key == "settings" and T.text or T.textDim
        f.gear.label:SetTextColor(lc[1], lc[2], lc[3])
    end
    for _, tab in ipairs(TABS) do
        if tab.key == key then
            f.title:SetText(L[tab.label])
            f.subtitle:SetText(L[tab.sub])
            f.accentLine:SetWidth(math.max(40, f.title:GetStringWidth()))
        end
    end
    self:UpdateChrome()
    f.panels[key]:Refresh()
end

-- Sprachwechsel: alle registrierten Texte neu setzen und Seite neu zeichnen
function UI:ApplyLocale()
    for _, e in ipairs(locTexts) do e.fs:SetText(e.fn()) end
    if self.frame and self.current then self:SelectTab(self.current) end
end

function UI:Refresh()
    self:UpdateChrome()
    if self.frame and self.current and self.frame.panels[self.current] then
        self.frame.panels[self.current]:Refresh()
    end
end

-- Im Kampf: Fenster ausblenden (sichere Port-Buttons), danach wieder zeigen
local combatFrame = CreateFrame("Frame")
combatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
combatFrame:SetScript("OnEvent", function(_, event)
    local f = UI.frame
    if not f then return end
    if event == "PLAYER_REGEN_DISABLED" then
        if f:IsShown() then UI.reopenAfterCombat = true f:Hide() end
    elseif UI.reopenAfterCombat then
        UI.reopenAfterCombat = nil
        f:Show()
    end
end)

local function blockedByCombat()
    if InCombatLockdown and InCombatLockdown() then
        print(EL:Tag() .. L.COMBAT_BLOCKED)
        return true
    end
end

function EL:ShowUI(tab)
    if blockedByCombat() then return end
    if not self.db then self:InitDB() end
    local f = UI:Ensure()
    if self:HasBiSDatabase() then self:PreloadBiSSources() end
    f:Show()
    if tab then UI:SelectTab(tab) end
end

function EL:ToggleUI()
    if blockedByCombat() then return end
    if not self.db then self:InitDB() end
    local f = UI:Ensure()
    f:SetShown(not f:IsShown())
end
