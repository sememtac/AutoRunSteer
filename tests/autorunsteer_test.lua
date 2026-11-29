-- Stub test for AutoRunSteer.lua and Options.lua, loaded the way the game loads them (the TOC's order).
-- Run from anywhere: tests/run.sh, luajit tests/autorunsteer_test.lua, or nvim -l <path to this file>
local root = (debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/.."
-- AUTORUNSTEER_DIR=<folder> tests another copy (a mutated one, say).
local addonDir = (os.getenv("AUTORUNSTEER_DIR") or root):gsub("[/\\]?$", "/")

-- WoW stand-ins -------------------------------------------------------------------------------
-- C_CVar as the API docs describe it: SetTempCVar / RemoveTempCVar refuse a setting that doesn't
-- exist, is secure or is read-only; a temp value shows through GetCVar and is never saved.
local saved = { GamePadTurnWithCamera = "0", GamePadTankTurnSpeed = "0" }
local flags = { GamePadTurnWithCamera = {}, GamePadTankTurnSpeed = {} }
local temp = {}
local function checkWritable(n)
	assert(saved[n] ~= nil and flags[n] ~= nil, "no such CVar: " .. n)
	assert(not flags[n].secure, "secure CVar: " .. n)
	assert(not flags[n].readOnly and not flags[n].infoErrors, "read-only or unknown CVar: " .. n)
end
C_CVar = {
	GetCVar = function(n) return temp[n] or saved[n] end,
	GetCVarInfo = function(n)
		if flags[n] and flags[n].infoErrors then error("unknown CVar " .. n) end
		if saved[n] and flags[n] then return saved[n], "0", false, false, false, flags[n].secure == true, flags[n].readOnly == true end
	end,
	SetTempCVar = function(n, v) checkWritable(n); assert(type(v) == "string", "SetTempCVar value is a string"); temp[n] = v end,
	RemoveTempCVar = function(n) checkWritable(n); temp[n] = nil end,
}
local now = 100
function GetTime() return now end
local world = { moving = false, keysDown = {} }
local bindings = { plain = { TOGGLEAUTORUN = { "PADLSTICK" } }, withArg = { TOGGLEAUTORUN = { "PADLSTICK" } } }
function GetBindingKey(b, arg2)
	local set = (arg2 == 1) and bindings.withArg or bindings.plain
	return unpack(set[b] or {})
end
function IsKeyDown(k) return world.keysDown[k] == true end
function IsPlayerMoving() return world.moving end
local rumbles, messages = {}, {}
C_GamePad = { GetActiveDeviceID = function() return 1 end, GetDeviceMappedState = function() local b = {} for i = 1, 20 do b[i] = false end; if world.keysDown.PADLSTICK then b[8] = true end; return { buttons = b } end, SetVibration = function(t, i) rumbles[#rumbles + 1] = t .. ":" .. i end, StopVibration = function() rumbles[#rumbles + 1] = "stop" end }
UIErrorsFrame = { AddMessage = function(_, m) messages[#messages + 1] = m end }
C_Timer = { After = function(_, fn) fn() end }
local cast = { casting = nil, channel = nil }
function UnitCastingInfo(u) assert(u == "player"); return cast.casting end
function UnitChannelInfo(u) assert(u == "player"); return cast.channel end
local validEvents = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true }
C_EventUtils = { IsEventValid = function(e) return validEvents[e] == true end }
function hooksecurefunc(name, hook) local orig = assert(_G[name]); _G[name] = function(...) orig(...); hook(...) end end
local combat = false
function InCombatLockdown() return combat end

local eventFrame
local autorun = false
local function setMoving(m)
	if m ~= world.moving then world.moving = m; eventFrame.OnEvent(eventFrame, m and "PLAYER_STARTED_MOVING" or "PLAYER_STOPPED_MOVING") end
end
function ToggleAutoRun() autorun = not autorun; setMoving(autorun) end
function StartAutoRun() autorun = true; setMoving(true) end
function StopAutoRun() autorun = false; setMoving(false) end
function MoveForwardStart() autorun = false end
function MoveBackwardStart() autorun = false end

-- Frames and the widgets the options page uses. SetScript keeps the handler as a field too (f.OnUpdate).
local frames = {}
local function newFontString()
	local fs = {}
	function fs:SetPoint(...) self.point = { ... } end
	function fs:SetText(text) self.text = text end
	function fs:GetText() return self.text end
	return fs
end
function CreateFrame(kind, name, parent, template)
	local f = { kind = kind, template = template, parent = parent, events = {}, scripts = {}, hooks = {}, shown = true, fontStrings = {} }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:RegisterUnitEvent(e, u) assert(u == "player"); self.events[e] = true end
	function f:SetScript(k, fn) self.scripts[k] = fn; self[k] = fn end
	function f:HookScript(k, fn) self.hooks[k] = fn end
	function f:Show() self.shown = true end
	function f:Hide() self.shown = false end
	function f:IsShown() return self.shown end
	function f:SetPoint(...) self.point = { ... } end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:SetText(text) self.text = text end
	function f:CreateFontString() local fs = newFontString(); self.fontStrings[#self.fontStrings + 1] = fs; return fs end
	function f:SetChecked(v) self.checked = not not v end
	function f:GetChecked() return self.checked end
	function f:Click()
		if self.template == "UICheckButtonTemplate" then self.checked = not self.checked end
		if self.scripts.OnClick then self.scripts.OnClick(self) end
	end
	frames[#frames + 1] = f
	return f
end
local categories = {}
Settings = {
	RegisterCanvasLayoutCategory = function(frame, name) return { frame = frame, name = name } end,
	RegisterAddOnCategory = function(category) categories[#categories + 1] = category end,
}
local tooltip = {}
GameTooltip = {
	SetOwner = function(_, owner) tooltip.owner = owner end,
	SetText = function(_, text) tooltip.text = text end,
	Show = function() tooltip.shown = true end,
	Hide = function() tooltip.shown = false end,
}
local navRefreshes = 0
SmartNavigation = { RefreshButtonGroups = function(self) assert(self == SmartNavigation); navRefreshes = navRefreshes + 1 end }

local printed = {}
function print(s) printed[#printed + 1] = s end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
SlashCmdList = {}

local failures = 0
local function check(cond, msg) io.write((cond and "PASS " or "FAIL ") .. msg .. "\n"); if not cond then failures = failures + 1 end end

-- Load the TOC's files with one addon table, as the game does.
local ns = {}
local tocFiles = {}
for line in io.lines(addonDir .. "AutoRunSteer.toc") do
	line = line:gsub("\r$", "")
	if line ~= "" and not line:match("^#") then tocFiles[#tocFiles + 1] = line end
end
check(#tocFiles == 2 and tocFiles[1] == "AutoRunSteer.lua" and tocFiles[2] == "Options.lua", "TOC loads AutoRunSteer.lua then Options.lua")
for _, file in ipairs(tocFiles) do
	assert(loadfile(addonDir .. file))("AutoRunSteer", ns)
end

local watcher, castWatcher
for _, f in ipairs(frames) do
	if f.events.ADDON_LOADED then eventFrame = f
	elseif f.events.UNIT_SPELLCAST_START then castWatcher = f
	elseif f.OnUpdate then watcher = f end
end
assert(watcher and castWatcher and eventFrame and #frames == 3, "no frames made before login except the addon's three")
local function fire(e, ...) eventFrame.OnEvent(eventFrame, e, ...) end
local function advance(seconds)
	local t = 0
	while t < seconds - 1e-9 do
		now = now + 0.05
		if watcher.shown then watcher.OnUpdate(watcher, 0.05) end
		if castWatcher.shown then castWatcher.OnUpdate(castWatcher, 0.05) end
		t = t + 0.05
	end
end
local function eff() return C_CVar.GetCVar("GamePadTurnWithCamera") end
local function tank() return C_CVar.GetCVar("GamePadTankTurnSpeed") end
local function stopAll() StopAutoRun(); setMoving(false); advance(0.5) end
-- Press the autorun button: `action` is what the press does in the game (hooked function or engine).
local function press(holdFor, key, action)
	world.keysDown[key or "PADLSTICK"] = true; (action or ToggleAutoRun)(); advance(holdFor)
	world.keysDown[key or "PADLSTICK"] = false; advance(0.1)
end
local function slash(msg) SlashCmdList.AUTORUNSTEER(msg) end
local function lastPrint() return printed[#printed] or "" end

fire("ADDON_LOADED", "AutoRunSteer"); fire("PLAYER_LOGIN"); fire("PLAYER_ENTERING_WORLD")
slash("debug")

press(0.2)
check(autorun and eff() == "0", "quick tap: plain autorun")
stopAll()
press(0.6)
check(eff() == "2" and messages[1] == "Autorun steering on" and rumbles[1] == "Low:0.5", "hold: steering on with message + rumble")
check(temp.GamePadTankTurnSpeed == nil, "camera stick steering: no tank turning")
stopAll()
check(eff() == "0", "stopping ends steering")

-- Binding lookup returns nothing in either form: the held pad button is used instead.
bindings.plain.TOGGLEAUTORUN, bindings.withArg.TOGGLEAUTORUN = nil, nil
press(0.6)
check(eff() == "2", "empty key lookup: falls back to the held pad button")
stopAll()
press(0.2)
check(eff() == "0", "empty key lookup: a quick tap is still plain")
stopAll()

-- Autorun handled by the engine (no hook fires): movement starts while L3 is held.
local function engineAutorun() autorun = true; setMoving(true) end
press(0.6, "PADLSTICK", engineAutorun)
check(eff() == "2", "no autorun hook: L3 held as movement starts -> steering after the hold")
stopAll()
press(0.2, "PADLSTICK", engineAutorun)
check(eff() == "0", "no autorun hook: quick L3 tap stays plain")
stopAll()

-- Ordinary stick walking (no button held) must never arm the hold check.
setMoving(true); advance(1)
check(eff() == "0" and not watcher.shown, "walking with the stick never triggers steering")
setMoving(false)

-- Holding while turning autorun OFF.
bindings.plain.TOGGLEAUTORUN = { "PADLSTICK" }
press(0.2); press(0.6)
check(not autorun and eff() == "0", "holding while stopping autorun does not steer")

slash("status")
check(lastPrint():find("autorun keys=%[PADLSTICK%]"), "status: " .. lastPrint())
local sawDebug = false
for _, line in ipairs(printed) do if line:find("padDown=%[PADLSTICK%] rawButtonsDown=1") then sawDebug = true end end
check(sawDebug, "debug output reports the pad buttons held at the autorun press")

-- Turning while casting.
stopAll()
check(eventFrame.events.UNIT_SPELLCAST_START == nil and castWatcher.events.UNIT_SPELLCAST_START and castWatcher.events.UNIT_SPELLCAST_CHANNEL_START
	and castWatcher.events.UNIT_SPELLCAST_EMPOWER_START == nil, "cast start events registered (invalid empower event skipped)")
local function startCast(kind) cast[kind or "casting"] = "Frostbolt"; castWatcher.OnEvent(castWatcher, kind == "channel" and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START", "player") end
local function endCast() cast.casting, cast.channel = nil, nil; advance(0.1) end
local nMessages, nRumbles = #messages, #rumbles
startCast(); advance(0.5)
check(eff() == "2", "casting: turns with the camera")
check(#messages == nMessages and #rumbles == nRumbles, "casting: no message or rumble")
endCast()
check(eff() == "0" and not castWatcher.shown, "cast ends: back to the saved value, watcher idle")
startCast("channel"); advance(0.5)
check(eff() == "2", "channeling: turns with the camera")
endCast()
check(eff() == "0", "channel ends: back to the saved value")
-- A failed second cast attempt (FAILED fires, no START) mid-cast doesn't end the first one.
startCast(); advance(0.2); fire("UNIT_SPELLCAST_FAILED", "player")
check(eff() == "2", "other spellcast events don't end the cast")
-- Steering ending (stopped/forward) during a cast keeps the cast override.
fire("PLAYER_STOPPED_MOVING"); MoveForwardStart(); StopAutoRun()
check(eff() == "2", "steering ending mid-cast keeps the override")
endCast()
check(eff() == "0", "...until the cast ends")
-- A cast ending while steering keeps the steering override.
press(0.6)
check(eff() == "2", "steering on")
startCast(); endCast()
check(eff() == "2", "cast ending mid-steering keeps the steering override")
stopAll()
check(eff() == "0", "steering ends")
-- Chained casts: the next cast starts before the watcher sees the gap.
startCast(); advance(0.2); cast.casting = nil; startCast(); advance(0.2)
check(eff() == "2", "chained casts stay on")
endCast()
-- cast off / on.
slash("cast off")
startCast(); advance(0.2)
check(eff() == "0", "cast off: casting doesn't turn")
slash("cast")
check(eff() == "2", "cast toggled on mid-cast: turns right away")
slash("cast off")
check(eff() == "0", "cast off mid-cast: override removed")
slash("cast on")
check(eff() == "2", "cast on mid-cast: turns again")
slash("off")
check(eff() == "0", "addon off: no cast turning")
slash("on")
check(eff() == "2", "addon on mid-cast: turns again")
slash("status")
check(lastPrint():find("castTurn=true, casting=true"), "status shows cast state: " .. lastPrint())
endCast()
check(saved.GamePadTurnWithCamera == "0", "saved value never touched")
-- Logout mid-cast clears the override.
startCast()
check(eff() == "2", "cast before logout")
fire("PLAYER_LOGOUT")
check(eff() == "0" and saved.GamePadTurnWithCamera == "0", "logout: override cleared, saved value still 0")
cast.casting = nil
advance(0.1)

-- Steering with the left stick --------------------------------------------------------------
check(AutoRunSteerDB.leftStick == nil and ns.Setting("leftStick") == false, "left stick steering is off by default")
slash("leftstick")
check(AutoRunSteerDB.leftStick == true and lastPrint():find("left stick steers"), "leftstick: flips it on: " .. lastPrint())
check(temp.GamePadTankTurnSpeed == nil and temp.GamePadTurnWithCamera == nil, "turning it on while not steering overrides nothing")
nMessages, nRumbles = #messages, #rumbles
press(0.6)
check(tank() == "1" and eff() == "0", "left stick: steering tank-turns at the default speed, the camera stick stays a camera")
check(messages[#messages] == "Autorun steering on (left stick)" and #messages == nMessages + 1 and rumbles[nRumbles + 1] == "Low:0.5",
	"left stick: steering message + rumble")
slash("status")
check(lastPrint():find("leftStick=true, turnSpeed=1,") and lastPrint():find("steering=true")
	and lastPrint():find("GamePadTankTurnSpeed=1,"), "status shows the stick, the speed and the live value: " .. lastPrint())
slash("turnspeed 2.5")
check(tank() == "2.5" and AutoRunSteerDB.tankTurnSpeed == 2.5, "turnspeed mid-steer: applied at once")
for _, bad in ipairs({ "0.05", "21", "0", "1.2.3" }) do
	slash("turnspeed " .. bad)
	check(tank() == "2.5" and AutoRunSteerDB.tankTurnSpeed == 2.5 and lastPrint():find("between 0.1 and 20"), "turnspeed " .. bad .. " refused")
end
slash("turnspeed 0.1")
check(tank() == "0.1", "turnspeed 0.1 (the lowest) accepted")
slash("turnspeed 20")
check(tank() == "20", "turnspeed 20 (the highest) accepted")
slash("turnspeed 2")
-- A cast while steering with the left stick: the camera stick turns for the cast, the tank turn stays.
startCast(); advance(0.2)
check(eff() == "2" and tank() == "2", "cast while left-stick steering: both overrides")
endCast()
check(eff() == "0" and tank() == "2", "cast ends: back to left-stick steering only")
-- Switching the stick mid-steer swaps the overrides.
slash("leftstick off")
check(eff() == "2" and temp.GamePadTankTurnSpeed == nil and lastPrint():find("camera stick steers"), "leftstick off mid-steer: camera stick steers")
slash("leftstick on")
check(eff() == "0" and tank() == "2", "leftstick on mid-steer: left stick steers")
stopAll()
check(temp.GamePadTankTurnSpeed == nil and temp.GamePadTurnWithCamera == nil, "stopping ends left-stick steering")
-- A cast alone never tank-turns: forward/back on the left stick would interrupt it.
startCast(); advance(0.2)
check(eff() == "2" and temp.GamePadTankTurnSpeed == nil, "casting in left-stick mode: camera stick turns, no tank turning")
endCast()
-- Every way steering ends clears the tank turn.
local exits = {
	{ "StopAutoRun", function() StopAutoRun() end },
	{ "forward", function() MoveForwardStart() end },
	{ "back", function() MoveBackwardStart() end },
	{ "stopped moving", function() fire("PLAYER_STOPPED_MOVING") end },
	{ "loading screen", function() fire("PLAYER_ENTERING_WORLD") end },
	{ "/autorunsteer off", function() slash("off") end },
	{ "logout", function() fire("PLAYER_LOGOUT") end },
}
for _, exit in ipairs(exits) do
	press(0.6)
	local on = tank() == "2"
	exit[2]()
	check(on and temp.GamePadTankTurnSpeed == nil and temp.GamePadTurnWithCamera == nil, "left-stick steering ends on " .. exit[1])
	slash("on"); stopAll()
end
check(saved.GamePadTankTurnSpeed == "0" and saved.GamePadTurnWithCamera == "0", "saved values never touched")

-- A client that won't let the tank-turn setting be overridden: the camera stick steers.
local function relogin() printed = {}; fire("PLAYER_LOGIN") end
for _, case in ipairs({
	{ "missing", function() flags.GamePadTankTurnSpeed = nil end },
	{ "secure", function() flags.GamePadTankTurnSpeed = { secure = true } end },
	{ "read-only", function() flags.GamePadTankTurnSpeed = { readOnly = true } end },
	{ "lookup raises an error", function() flags.GamePadTankTurnSpeed = { infoErrors = true } end },
}) do
	case[2]()
	relogin()
	check(printed[1] and printed[1]:find("can't override GamePadTankTurnSpeed") and #printed == 1, case[1] .. ": login says so (left stick on)")
	check(ns.CanTankTurn() == false, case[1] .. ": tank turning unavailable")
	nMessages = #messages
	press(0.6)
	check(eff() == "2" and temp.GamePadTankTurnSpeed == nil and messages[#messages] == "Autorun steering on" and #messages == nMessages + 1,
		case[1] .. ": the camera stick steers instead")
	stopAll()
end
slash("leftstick off")
relogin()
check(#printed == 0, "unavailable but left stick off: login says nothing")
slash("leftstick on")
check(lastPrint():find("can't override GamePadTankTurnSpeed") and AutoRunSteerDB.leftStick == true, "picking the left stick when unavailable says why")
flags.GamePadTankTurnSpeed = {}
relogin()
check(#printed == 0 and ns.CanTankTurn() == true, "available again: login says nothing")
slash("leftstick off")
check(AutoRunSteerDB.leftStick == false, "leftstick off")
slash("hold 0.8")
check(AutoRunSteerDB.holdTime == 0.8, "hold 0.8 saved")
slash("hold 3")
check(AutoRunSteerDB.holdTime == 0.8 and lastPrint():find("between 0.2 and 2.0"), "hold 3 refused")
-- A bare word flips its setting either way.
for _, toggle in ipairs({ { "cast", "castTurn" }, { "leftstick", "leftStick" }, { "", "enabled" } }) do
	local before = ns.Setting(toggle[2])
	slash(toggle[1])
	local once = ns.Setting(toggle[2])
	slash(toggle[1])
	check(once == not before and ns.Setting(toggle[2]) == before, "/autorunsteer " .. toggle[1] .. " flips " .. toggle[2] .. " both ways")
end

-- The options page ----------------------------------------------------------------------------
check(#categories == 1 and categories[1].name == "AutoRunSteer", "options page registered once, under the addon's name")
local panel = categories[1].frame
check(panel and panel.OnRefresh and panel.OnDefault, "canvas page with refresh and defaults")
check(panel.scripts.OnShow == nil and panel.scripts.OnHide == nil, "page has no OnShow / OnHide")
local checks, steppers = panel.Checks, panel.Steppers
check(checks.enabled and checks.leftStick and checks.castTurn and steppers.holdTime and steppers.tankTurnSpeed,
	"page has the enabled / left stick / cast checkboxes and the hold / turn speed steppers")
panel:OnRefresh()
check(checks.enabled:GetChecked() == true and checks.leftStick:GetChecked() == false and checks.castTurn:GetChecked() == true,
	"checkboxes show the settings")
check(steppers.holdTime.Value:GetText() == "0.8 s" and steppers.tankTurnSpeed.Value:GetText() == "2", "steppers show the settings")
check(panel.LeftStickNote:GetText() == "", "no 'not available' note when the client allows it")
checks.leftStick:Click()
check(AutoRunSteerDB.leftStick == true, "left stick checkbox turns it on")
press(1)
check(tank() == "2" and eff() == "0", "...and steering uses it")
checks.leftStick:Click()
check(AutoRunSteerDB.leftStick == false and eff() == "2" and temp.GamePadTankTurnSpeed == nil, "unchecking mid-steer swaps to the camera stick")
slash("leftstick on")
check(checks.leftStick:GetChecked() == true, "a slash change shows on the page")
slash("turnspeed 3")
check(steppers.tankTurnSpeed.Value:GetText() == "3" and tank() == "3", "turnspeed shows on the page, applied live")
-- Turn speed steps.
local function stepTo(stepper, which, n) for _ = 1, n or 1 do stepper[which]:Click() end end
stepTo(steppers.tankTurnSpeed, "Plus")
check(AutoRunSteerDB.tankTurnSpeed == 4 and tank() == "4" and steppers.tankTurnSpeed.Value:GetText() == "4", "turn speed +: next step, live")
slash("turnspeed 2.5")
stepTo(steppers.tankTurnSpeed, "Minus")
check(AutoRunSteerDB.tankTurnSpeed == 2, "turn speed -: from between steps to the one below")
slash("turnspeed 2.5")
stepTo(steppers.tankTurnSpeed, "Plus")
check(AutoRunSteerDB.tankTurnSpeed == 3, "turn speed +: from between steps to the one above")
stepTo(steppers.tankTurnSpeed, "Plus", 20)
check(AutoRunSteerDB.tankTurnSpeed == 20, "turn speed stops at 20")
stepTo(steppers.tankTurnSpeed, "Minus", 30)
check(AutoRunSteerDB.tankTurnSpeed == 0.1 and tank() == "0.1", "turn speed stops at 0.1")
-- Hold time steps.
slash("hold 0.5")
stepTo(steppers.holdTime, "Plus")
check(AutoRunSteerDB.holdTime == 0.6 and steppers.holdTime.Value:GetText() == "0.6 s", "hold +: 0.6 exactly")
stepTo(steppers.holdTime, "Plus", 30)
check(AutoRunSteerDB.holdTime == 2, "hold stops at 2")
stepTo(steppers.holdTime, "Minus", 30)
check(AutoRunSteerDB.holdTime == 0.2, "hold stops at 0.2")
checks.castTurn:Click()
check(AutoRunSteerDB.castTurn == false, "cast checkbox turns it off")
checks.enabled:Click()
check(AutoRunSteerDB.enabled == false and temp.GamePadTankTurnSpeed == nil and temp.GamePadTurnWithCamera == nil, "enabled checkbox off mid-steer: overrides cleared")
-- Defaults.
panel:OnDefault()
check(AutoRunSteerDB.enabled == true and AutoRunSteerDB.holdTime == 0.5 and AutoRunSteerDB.leftStick == false
	and AutoRunSteerDB.tankTurnSpeed == 1 and AutoRunSteerDB.castTurn == true, "defaults")
check(checks.enabled:GetChecked() and not checks.leftStick:GetChecked() and checks.castTurn:GetChecked()
	and steppers.holdTime.Value:GetText() == "0.5 s" and steppers.tankTurnSpeed.Value:GetText() == "1", "page shows the defaults")
stopAll()
-- Tooltips.
checks.leftStick.hooks.OnEnter(checks.leftStick)
check(tooltip.shown and tooltip.owner == checks.leftStick and tooltip.text:find("left stick"), "checkbox tooltip")
checks.leftStick.hooks.OnLeave(checks.leftStick)
check(not tooltip.shown, "tooltip hides")
-- Unavailable on this client: the page says so.
flags.GamePadTankTurnSpeed = nil
relogin(); panel:OnRefresh()
check(panel.LeftStickNote:GetText():find("Not available"), "page notes when the left stick can't steer")
flags.GamePadTankTurnSpeed = {}
relogin(); panel:OnRefresh()
check(panel.LeftStickNote:GetText() == "", "note goes when it can")
-- D-pad navigation: a fresh button list each time the page comes into view, never in combat.
navRefreshes = 0
panel.OnUpdate(panel)
check(navRefreshes == 1, "page in view: buttons re-listed")
now = now + 0.05; panel.OnUpdate(panel)
check(navRefreshes == 1, "still in view: not again")
now = now + 1; combat = true; panel.OnUpdate(panel)
check(navRefreshes == 1, "back in view in combat: waits")
combat = false; now = now + 0.05; panel.OnUpdate(panel)
check(navRefreshes == 2, "combat over: re-listed")
check(#categories == 1, "logging in again doesn't register a second page")

io.write(failures == 0 and "ALL PASSED\n" or (failures .. " FAILURE(S)\n"))
os.exit(failures == 0 and 0 or 1)
