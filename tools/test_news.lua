-- Tests when the "what's new" window appears. Run from the repo root: lua5.1 tools/test_news.lua
local combat, instance, handler, timers, named = false, false, nil, {}, {}
local function noop() end
local function widget(name)
    local w = { shown = true, scripts = {} }
    if name then named[name] = w end
    w.CreateFontString = function() return widget() end
    w.CreateTexture = function() return widget() end
    w.SetScript = function(self, ev, fn) self.scripts[ev] = fn if ev == "OnEvent" then handler = fn end end
    w.SetText = function(self, s) self.text_ = s end
    w.Show = function(self) self.shown = true end
    w.Hide = function(self)
        local was = self.shown
        self.shown = false
        if was and self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    w.IsShown = function(self) return self.shown end
    return setmetatable(w, { __index = function(_, k) if k:match("^[A-Z]") then return noop end end })
end
StaticPopupDialogs, SlashCmdList, UISpecialFrames = {}, {}, {}
function GetLocale() return "enUS" end
function InCombatLockdown() return combat end
function IsInInstance() return instance end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
C_AddOns = { GetAddOnMetadata = function() return "1.1.0" end }
local ns = {}
local function load(f) assert(loadfile("EasiiLoot/" .. f .. ".lua"))("EasiiLoot", ns) end
load("Locale") load("Core")
local EL = ns.EL

local function session(db)
    EasiiLootDB = db
    named, timers, combat, instance = {}, {}, false, false
    CreateFrame = function(_, name) return widget(name) end
    load("WhatsNew")
    EL:InitDB()
    handler(nil, "PLAYER_LOGIN")
end
local function fire(ev) handler(nil, ev) for i = 1, #timers do timers[i]() end timers = {} end
local function open() local w = named.EasiiLootWhatsNew return w and w:IsShown() or false end

-- first installation: never, not on the second login either
session({ ui = { lang = "en" }, profiles = {} }) fire("PLAYER_ENTERING_WORLD") assert(not open())
session(EasiiLootDB) fire("PLAYER_ENTERING_WORLD") assert(not open())

-- update from 1.0.4 inside a key: waits until the player is outside
session({ ui = { lang = "en", lastVersion = "1.0.4" }, profiles = {} })
instance = true fire("PLAYER_ENTERING_WORLD") fire("PLAYER_REGEN_ENABLED") assert(not open())
instance = false combat = true fire("PLAYER_ENTERING_WORLD") assert(not open())
combat = false fire("PLAYER_REGEN_ENABLED") assert(open())
-- combat hides it, it comes back afterwards
combat = true fire("PLAYER_REGEN_DISABLED") assert(not open() and not EL.db.ui.newsSeen)
combat = false fire("PLAYER_REGEN_ENABLED") assert(open())
-- closed: never again, on no character of the account
named.EasiiLootWhatsNew:Hide()
assert(EL.db.ui.newsSeen == "1.1.0")
fire("PLAYER_ENTERING_WORLD") assert(not open())
session(EasiiLootDB) fire("PLAYER_ENTERING_WORLD") assert(not open())
EL:ShowNews() assert(open())

-- version before 1.0.4 saved no version, but has sims
session({ ui = {}, profiles = { a = { instances = {} } } }) fire("PLAYER_ENTERING_WORLD") assert(open())

-- every text exists in both languages
for lang, t in pairs(ns.Locales) do
    for _, k in ipairs({ "TITLE", "SUB", "OPEN", "CLOSE", "IMPORT", "HEAL", "BIS", "LFG", "ROLLS" }) do
        assert(t["NEWS_" .. k], lang .. " " .. k)
    end
end
print("ok")
