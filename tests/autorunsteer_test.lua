-- Stub test for AutoRunSteer.lua and Options.lua, loaded the way the game loads them (the TOC's order).
-- Run from anywhere: tests/run.sh, luajit tests/autorunsteer_test.lua, or nvim -l <path to this file>
local root = (debug.getinfo(1, "S").source:sub(2):match("^(.*)[/\\]") or ".") .. "/.."
-- AUTORUNSTEER_DIR=<folder> tests another copy (a mutated one, say).
local addonDir = (os.getenv("AUTORUNSTEER_DIR") or root):gsub("[/\\]?$", "/")

-- WoW stand-ins -------------------------------------------------------------------------------
-- C_CVar as the API docs describe it: SetTempCVar / RemoveTempCVar refuse a setting that doesn't
-- exist, is secure or is read-only; a temp value shows through GetCVar and is never saved.
local saved = { GamePadTurnWithCamera = "0", GamePadTankTurnSpeed = "0", GamePadRunThreshold = "0.5", GamePadCameraYawSpeed = "1.3",
	GamepadCameraFollowOnStick = "1" }
local flags = { GamePadTurnWithCamera = {}, GamePadTankTurnSpeed = {}, GamePadRunThreshold = {}, GamePadCameraYawSpeed = {},
	GamepadCameraFollowOnStick = {} }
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
local STICK_NAMES = { "Left", "Right", "Gyro", "Pad", "Movement", "Camera", "Look", "Cursor" }
local stickState = { Movement = { x = 0, y = 0 }, Camera = { x = 0, y = 0 } }
local stickReads = 0
C_GamePad = { GetActiveDeviceID = function() return 1 end, GetDeviceMappedState = function()
	stickReads = stickReads + 1
	local b, sticks = {}, {}
	for i = 1, 20 do b[i] = false end
	if world.keysDown.PADLSTICK then b[8] = true end
	for i, name in ipairs(STICK_NAMES) do sticks[i] = stickState[name] or { x = 0, y = 0 } end
	return { buttons = b, sticks = sticks }
end,
StickIndexToConfigName = function(i) return STICK_NAMES[i + 1] end, SetVibration = function(t, i) rumbles[#rumbles + 1] = t .. ":" .. i end, StopVibration = function() rumbles[#rumbles + 1] = "stop" end }
UIErrorsFrame = { AddMessage = function(_, m) messages[#messages + 1] = m end }
local timers = {}
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }
-- C_GamePad's controller layouts as the game keeps them (WTF\GamePadConfig_*.json): its own, the
-- player's files on top, an addon's last (saved to GamePadConfig_AddOns.json). GetConfig and
-- GetAllConfigIDs only see the saved ones (in game: "listed layouts: 0", GetConfig({}) gives nil);
-- ApplyConfigs makes the game use the top one. Off until a test turns the API on.
local DEFAULT_LAYOUT = { name = "All Devices", configID = {}, rawButtonMappings = {}, rawAxisMappings = {}, axisConfigs = {
	{ axis = "LTrigger", deadzone = 0.12, buttonThreshold = 0.5, buttonPos = "PADLTRIGGER" },
	{ axis = "RTrigger", deadzone = 0.12, buttonThreshold = 0.5, buttonPos = "PADRTRIGGER" },
}, stickConfigs = {
	{ stick = "Left", axisX = "LStickX", axisY = "LStickY", deadzone = 0.25 },
	{ stick = "Right", axisX = "RStickX", axisY = "RStickY", deadzone = 0.25 },
	{ stick = "Movement", axisX = "LStickX", axisY = "LStickY", deadzoneX = 0.05, deadzoneY = 0.05, deadzone = 0.25 },
	{ stick = "Camera", axisX = "RStickX", axisY = "RStickY", deadzoneX = 0.05, deadzoneY = 0.2, deadzone = 0.25 },
	{ stick = "Cursor", axisX = "RStickX", axisY = "RStickY" },
} }
local function deepCopy(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and deepCopy(v) or v end return c end
-- refuse = "forbidden": only Blizzard's UI may - SetConfig then does nothing. In combat the game refuses
-- SetConfig, DeleteConfig and ApplyConfigs, reporting each as blocked to a frame registered for that
-- (counted in pad.blocked).
local pad = { userLayout = nil, addonLayout = nil, inUse = deepCopy(DEFAULT_LAYOUT), refuse = nil, keepOnDelete = false, sets = 0, blocked = 0,
	deletes = 0, applies = 0, gets = 0 }
local eventFrame
local function blockedInCombat()
	if not InCombatLockdown() then return false end
	pad.blocked = pad.blocked + 1
	if eventFrame and eventFrame.events.ADDON_ACTION_BLOCKED then
		eventFrame.OnEvent(eventFrame, "ADDON_ACTION_BLOCKED", "AutoRunSteer", "UNKNOWN()")
	end
	return true
end
local layoutApi = {
	GetConfig = function(id)
		assert(type(id) == "table" and id.vendorID == nil and id.productID == nil, "the all-controllers layout")
		pad.gets = pad.gets + 1
		local saved = pad.addonLayout or pad.userLayout
		return saved and deepCopy(saved)
	end,
	GetAllConfigIDs = function() return (pad.addonLayout or pad.userLayout) and { {} } or {} end,
	SetConfig = function(layout)
		pad.sets = pad.sets + 1
		if blockedInCombat() then return end
		if pad.refuse then
			eventFrame.OnEvent(eventFrame, "ADDON_ACTION_FORBIDDEN", "AutoRunSteer", "C_GamePad.SetConfig()")
			return
		end
		assert(type(layout.configID) == "table" and type(layout.stickConfigs) == "table", "a whole layout")
		pad.addonLayout = deepCopy(layout)
		-- rejectAxisY: the game keeps the layout but not the movement stick's new up/down axis.
		for _, c in ipairs(pad.rejectAxisY and pad.addonLayout.stickConfigs or {}) do
			if c.stick == "Movement" then c.axisY = "LStickY" end
		end
	end,
	DeleteConfig = function(id)
		assert(type(id) == "table" and id.vendorID == nil and id.productID == nil)
		pad.deletes = pad.deletes + 1
		if blockedInCombat() then return end
		if not pad.keepOnDelete then pad.addonLayout = nil end
	end,
	ApplyConfigs = function()
		pad.applies = pad.applies + 1
		if blockedInCombat() then return end
		pad.inUse = deepCopy(pad.addonLayout or pad.userLayout or DEFAULT_LAYOUT)
	end,
}
local function setLayoutApi(on) for name, fn in pairs(layoutApi) do C_GamePad[name] = on and fn or nil end end
local function stickInUse(name) for _, c in ipairs(pad.inUse.stickConfigs) do if c.stick == name then return c end end end
local cast = { casting = nil, channel = nil }
function UnitCastingInfo(u) assert(u == "player"); return cast.casting end
function UnitChannelInfo(u) assert(u == "player"); return cast.channel end
function hooksecurefunc(name, hook) local orig = assert(_G[name]); _G[name] = function(...) orig(...); hook(...) end end
local combat = false
function InCombatLockdown() return combat end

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
	function fs:SetWidth(w) self.w = w end
	function fs:SetJustifyH(j) self.justify = j end
	function fs:SetFontObject(font) self.font = font end
	return fs
end
local function newTexture()
	local t = { shown = true }
	function t:SetAtlas(atlas) self.atlas = atlas end
	function t:SetSize(w, h) self.w, self.h = w, h end
	function t:SetPoint(...) self.point = { ... } end
	function t:SetShown(v) self.shown = not not v end
	function t:IsShown() return self.shown end
	return t
end
local function newFrame(kind, parent, template)
	local f = { kind = kind, template = template, parent = parent, events = {}, scripts = {}, hooks = {}, shown = true, fontStrings = {} }
	function f:RegisterEvent(e) self.events[e] = true end
	function f:UnregisterEvent(e) self.events[e] = nil end
	function f:RegisterUnitEvent(e, u) assert(u == "player"); self.events[e] = true end
	function f:SetScript(k, fn) self.scripts[k] = fn; self[k] = fn end
	function f:HookScript(k, fn) self.hooks[k] = fn end
	function f:Show()
		if not self.shown then self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
	end
	function f:Hide()
		if self.shown then self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
	end
	function f:IsShown() return self.shown end
	function f:SetFrameStrata(strata) self.strata = strata end
	function f:SetToplevel(v) self.toplevel = v end
	function f:EnableMouse(v) self.mouse = v end
	function f:SetTitle(title) self.title = title end
	function f:CreateTexture() return newTexture() end
	function f:SetEnabled(v) self.enabled = not not v end
	function f:IsEnabled() return self.enabled ~= false end
	function f:SetPoint(...) self.point = { ... } end
	function f:SetSize(w, h) self.w, self.h = w, h end
	function f:SetText(text) self.text = text end
	function f:CreateFontString(_, _, font) local fs = newFontString(); fs.font = font; self.fontStrings[#self.fontStrings + 1] = fs; return fs end
	function f:SetChecked(v) self.checked = not not v end
	function f:GetChecked() return self.checked end
	function f:Click()
		if self.template == "UICheckButtonTemplate" then self.checked = not self.checked end
		if self.scripts.OnClick then self.scripts.OnClick(self) end
	end
	if template == "SettingsDropdownWithButtonsTemplate" then
		-- Blizzard's dropdown with < > steppers: SetupMenu's generator builds radios; the shown text is
		-- the selected radio's; a stepper picks the next or previous radio without a menu.
		local dropdown = newFrame("Button", f)
		function dropdown:SetWidth(w) self.w = w end
		function dropdown:GenerateMenu()
			local radios = {}
			local root = { CreateRadio = function(_, text, isSelected, setSelected)
				radios[#radios + 1] = { text = text, isSelected = isSelected, setSelected = setSelected }
			end }
			self.generator(self, root)
			self.radios, self.text = radios, nil
			for i, radio in ipairs(radios) do
				if radio.isSelected() then self.text, self.selected = radio.text, i end
			end
		end
		function dropdown:SetupMenu(generator) self.generator = generator; self:GenerateMenu() end
		function dropdown:Pick(i) self.radios[i].setSelected(); self:GenerateMenu() end
		function dropdown:Increment() if self.radios[self.selected + 1] then self:Pick(self.selected + 1) end end
		function dropdown:Decrement() if self.radios[self.selected - 1] then self:Pick(self.selected - 1) end end
		function dropdown:OpenMenu() self.menuOpen = true end
		f.Dropdown = dropdown
		f.IncrementButton = newFrame("Button", f)
		f.IncrementButton:SetScript("OnClick", function() dropdown:Increment() end)
		f.DecrementButton = newFrame("Button", f)
		f.DecrementButton:SetScript("OnClick", function() dropdown:Decrement() end)
		-- (DropdownWithSteppersMixin: greys out the dropdown and its steppers; the frame itself has no
		-- IsEnabled, so the controller's A still reaches it.)
		function f:SetEnabled(v) dropdown:SetEnabled(v); self.IncrementButton:SetEnabled(v); self.DecrementButton:SetEnabled(v) end
		f.IsEnabled = nil
	end
	if template == "MinimalSliderWithSteppersTemplate" then
		-- Blizzard's slider with < > arrows (MinimalSlider.lua): Init sets the range, the step ((max - min) /
		-- steps) and the label formatters, then the slider's OnValueChanged: it shows the value and tells the
		-- callbacks - also when the value is set from code. SetValue keeps to the range; the arrows step.
		local slider = newFrame("Slider", f)
		slider.min, slider.max, slider.step = 0, 1, 1
		function slider:SetMinMaxValues(a, b) self.min, self.max = a, b end
		function slider:GetMinMaxValues() return self.min, self.max end
		function slider:SetValueStep(v) self.step = v end
		function slider:GetValueStep() return self.step end
		function slider:GetValue() return self.value end
		function slider:SetValue(v)
			v = math.max(self.min, math.min(self.max, v))
			if v ~= self.value then
				self.value = v
				if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end
			end
		end
		f.Slider = slider
		f.Labels = {}
		for i = 1, 5 do f.Labels[i] = newFontString() end
		f.callbacks = {}
		function f:SetWidth(w) self.w = w end
		function f:FormatValue(v)
			for id, format in pairs(self.formatters or {}) do self.Labels[id]:SetText(format(v)) end
		end
		function f:Init(value, min, max, steps, formatters)
			slider:SetMinMaxValues(min, max)
			slider:SetValueStep((max - min) / steps)
			slider:SetValue(value)
			self.formatters = formatters
			self:FormatValue(value)
			slider:SetScript("OnValueChanged", function(_, v)
				self:FormatValue(v)
				for _, callback in ipairs(self.callbacks) do callback.fn(callback.owner, v) end
			end)
		end
		function f:SetValue(v) slider:SetValue(v) end
		function f:RegisterCallback(event, fn, owner)
			assert(event == MinimalSliderWithSteppersMixin.Event.OnValueChanged)
			self.callbacks[#self.callbacks + 1] = { fn = fn, owner = owner }
		end
		f.Back = newFrame("Button", f)
		f.Back:SetScript("OnClick", function() slider:SetValue(slider:GetValue() - slider:GetValueStep()) end)
		f.Forward = newFrame("Button", f)
		f.Forward:SetScript("OnClick", function() slider:SetValue(slider:GetValue() + slider:GetValueStep()) end)
	end
	return f
end
MinimalSliderWithSteppersMixin = {
	Event = { OnValueChanged = "OnValueChanged", OnInteractStart = "OnInteractStart", OnInteractEnd = "OnInteractEnd" },
	Label = { Left = 1, Right = 2, Top = 3, Min = 4, Max = 5 },
}
function CreateFrame(kind, name, parent, template)
	local f = newFrame(kind, parent, template)
	frames[#frames + 1] = f
	if name then _G[name] = f end
	return f
end
UIParent = newFrame("Frame")
-- Blizzard's controller UI: the interface style, and the focus manager's wrapped popup functions
-- (refused in combat: they return nothing and change nothing).
local interfaceStyle = 1
Enum = { InputDeviceInterfaceType = { KeyboardAndMouse = 0, Gamepad = 1 } }
C_InputInterfaceStyle = { GetCurrentStyle = function() return interfaceStyle end }
local focus = { shownFrames = {}, shows = 0, hides = 0 }
function focus:HandlePopupShown(frame)
	if InCombatLockdown() then return end
	self.shows = self.shows + 1
	self.shownFrames[#self.shownFrames + 1] = frame
end
function focus:HandlePopupHide(frame)
	if InCombatLockdown() then return end
	self.hides = self.hides + 1
	for i, shown in ipairs(self.shownFrames) do
		if shown == frame then table.remove(self.shownFrames, i); break end
	end
end
local function focused(frame) for _, shown in ipairs(focus.shownFrames) do if shown == frame then return true end end return false end
GamepadMode = { FrameControlsManager = focus }
-- Blizzard's one listener for its stick bindings (InputAxisBinding.lua): right.func / left.func are
-- set while one of its binding groups reads the "Camera" / "Movement" stick - the radial menu,
-- flyouts, panels that scroll with the right stick, and the crossbar triggers' camera zoom.
GAMEPAD_STICK_RIGHT = "PADRSTICK"
local axisListener = { left = {}, right = {} }
inputBindingAxisListener = axisListener
local hudZoom = function() end
GamepadTargetLogic = { hudModifierBindings = { axes = { [GAMEPAD_STICK_RIGHT] = hudZoom } } }
local radial = function() end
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
local navTargets = {}
-- Blizzard's setter for where the D-pad goes from a button (button -> direction -> target).
local navJumps, navJumpCalls = {}, 0
SMART_NAV_INPUT_DIRECTION = { UP = "UP", DOWN = "DOWN", LEFT = "LEFT", RIGHT = "RIGHT" }
function SmartNavigation_AddJumpNavigationOverride(button, direction, target)
	assert(not InCombatLockdown(), "jump overrides out of combat")
	navJumpCalls = navJumpCalls + 1
	navJumps[button] = navJumps[button] or {}
	navJumps[button][direction] = target
end
SmartNavigation = {
	RefreshButtonGroups = function(self) assert(self == SmartNavigation); navRefreshes = navRefreshes + 1 end,
	SetTargetButtonForFrame = function(self, frame, button) assert(self == SmartNavigation); navTargets[#navTargets + 1] = { frame = frame, button = button } end,
}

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
check(#tocFiles == 4 and tocFiles[1] == "Layout.lua" and tocFiles[2] == "AutoRunSteer.lua" and tocFiles[3] == "Options.lua"
	and tocFiles[4] == "Intro.lua", "TOC loads Layout.lua, AutoRunSteer.lua, Options.lua, then Intro.lua")
for _, file in ipairs(tocFiles) do
	assert(loadfile(addonDir .. file))("AutoRunSteer", ns)
end

-- (In the order AutoRunSteer.lua makes them: the steering watcher, then the hold watcher.)
local steerWatcher, holdWatcher, introEvents
for _, f in ipairs(frames) do
	if f.events.ADDON_LOADED then eventFrame = f
	elseif f.events.PLAYER_REGEN_DISABLED and not f.events.ADDON_LOADED and not f.events.PLAYER_LOGIN then introEvents = f
	elseif f.OnUpdate and not steerWatcher then steerWatcher = f
	elseif f.OnUpdate then holdWatcher = f end
end
assert(steerWatcher and holdWatcher and eventFrame and introEvents and #frames == 4, "no frames made before login except the addon's four")
check(AutoRunSteerIntro == nil, "the introduction window isn't made until it shows")
local function fire(e, ...) eventFrame.OnEvent(eventFrame, e, ...) end
-- An event to every frame that registered it, as the game sends it.
local function broadcast(e, ...)
	for _, f in ipairs(frames) do
		if f.events[e] and f.OnEvent then f.OnEvent(f, e, ...) end
	end
end
local function advance(seconds)
	local t = 0
	while t < seconds - 1e-9 do
		now = now + 0.05
		if steerWatcher.shown then steerWatcher.OnUpdate(steerWatcher, 0.05) end
		if holdWatcher.shown then holdWatcher.OnUpdate(holdWatcher, 0.05) end
		for i = #timers, 1, -1 do
			if timers[i].at <= now + 1e-9 then local timer = table.remove(timers, i); timer.fn() end
		end
		t = t + 0.05
	end
end
-- A cast as the game reports it: the start event to every frame that listens for it, and the cast
-- info while it lasts.
local function startCast(kind)
	cast[kind or "casting"] = "Frostbolt"
	local event = kind == "channel" and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START"
	for _, f in ipairs(frames) do
		if f.events[event] and f.OnEvent then f.OnEvent(f, event, "player") end
	end
end
local function endCast() cast.casting, cast.channel = nil, nil; advance(0.1) end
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
-- AutoRunSteer's own messages ("Display System Text") are off by default; the tests read them.
check(AutoRunSteerDB.systemText == nil and ns.Setting("systemText") == false, "Display System Text is off by default")
AutoRunSteerDB.systemText = true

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
check(eff() == "0" and not holdWatcher.shown, "walking with the stick never triggers steering")
setMoving(false)

-- Holding while turning autorun OFF.
bindings.plain.TOGGLEAUTORUN = { "PADLSTICK" }
press(0.2); press(0.6)
check(not autorun and eff() == "0", "holding while stopping autorun does not steer")

slash("status")
check(lastPrint():find("autorun keys=%[PADLSTICK%]"), "status: " .. lastPrint())
-- The debug output went in 1.5: the commands show the status, and the old switch is cleared.
local before = #printed
slash("debug")
check(#printed == before + 1 and lastPrint():find("enabled=", 1, true), "/autorunsteer debug is gone: it shows the status")
slash("layouttest")
check(lastPrint():find("enabled=", 1, true), "/autorunsteer layouttest is gone: it shows the status")
AutoRunSteerDB.debug = true
fire("ADDON_LOADED", "AutoRunSteer")
check(AutoRunSteerDB.debug == nil, "the old debug switch is cleared")
before = #printed
press(0.6); stopAll(); press(0.2); stopAll()
check(#printed == before, "steering prints nothing in chat")

-- Turning while casting went in 1.5: casts change nothing.
stopAll()
local listening = false
for _, f in ipairs(frames) do
	if f.events.UNIT_SPELLCAST_START or f.events.UNIT_SPELLCAST_CHANNEL_START then listening = true end
end
check(not listening, "no frame listens for casts")
local nMessages, nRumbles = #messages, #rumbles
startCast(); advance(0.5)
check(eff() == "0" and #messages == nMessages and #rumbles == nRumbles, "casting standing still: nothing turns you")
endCast()
startCast("channel"); advance(0.5)
check(eff() == "0", "channeling: nothing either")
endCast()
press(0.6)
startCast(); advance(0.2)
check(eff() == "2", "a cast while steering leaves the steering as it was")
endCast()
check(eff() == "2", "...after it too")
stopAll()
slash("cast")
check(lastPrint():find("enabled=", 1, true), "/autorunsteer cast is gone: it shows the status")
check(not lastPrint():find("castTurn", 1, true) and not lastPrint():find("casting=", 1, true), "the status no longer lists casting: " .. lastPrint())
AutoRunSteerDB.castTurn = true
fire("ADDON_LOADED", "AutoRunSteer")
check(AutoRunSteerDB.castTurn == nil, "the old cast setting is cleared")
-- 1.6.1's Ignore Left Stick Forward was on or off: on is "left stick only" now, off stays off.
AutoRunSteerDB.ignoreForward = true
fire("ADDON_LOADED", "AutoRunSteer")
check(AutoRunSteerDB.ignoreForward == "left", "1.6.1's Ignore Left Stick Forward on: left stick only")
AutoRunSteerDB.ignoreForward = false
fire("ADDON_LOADED", "AutoRunSteer")
check(AutoRunSteerDB.ignoreForward == false and ns.Setting("ignoreForward") == false, "...off: still off")
AutoRunSteerDB.ignoreForward = nil
check(saved.GamePadTurnWithCamera == "0", "saved value never touched")
fire("PLAYER_LOGOUT")
check(eff() == "0", "logout: nothing left set")

-- Steering with the left stick, by tank turning (this client has no controller layout API) ----
check(AutoRunSteerDB.leftStick == nil and ns.Setting("leftStick") == false, "left stick steering is off by default")
slash("stick")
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
-- A cast while steering with the left stick changes nothing.
startCast(); advance(0.2)
check(eff() == "0" and tank() == "2", "cast while left-stick steering: still just the tank turn")
endCast()
check(eff() == "0" and tank() == "2", "...after it too")
-- Switching the stick mid-steer swaps the overrides.
slash("stick 1")
check(eff() == "2" and temp.GamePadTankTurnSpeed == nil and lastPrint():find("camera stick steers"), "leftstick off mid-steer: camera stick steers")
slash("stick 2")
check(eff() == "0" and tank() == "2", "leftstick on mid-steer: left stick steers")
stopAll()
check(temp.GamePadTankTurnSpeed == nil and temp.GamePadTurnWithCamera == nil, "stopping ends left-stick steering")
startCast(); advance(0.2)
check(temp.GamePadTurnWithCamera == nil and temp.GamePadTankTurnSpeed == nil, "casting in left-stick mode, not steering: nothing changes")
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
-- With the game's default "Turn Player with Camera" (it turns you in combat and while casting), left
-- stick steering holds it at "when moving", which autorun isn't: the camera stick only moves the camera.
saved.GamePadTurnWithCamera = "3"
press(0.6)
check(tank() == "2" and eff() == "0", "left stick steering, the game's default setting: the camera stick only moves the camera")
stopAll()
check(eff() == "3" and temp.GamePadTurnWithCamera == nil, "...the player's own value back after")
slash("stick 1")
press(0.6)
check(eff() == "2" and temp.GamePadTankTurnSpeed == nil, "camera stick steering: you turn with the camera")
stopAll()
check(eff() == "3", "...back after")
slash("stick 2")
saved.GamePadTurnWithCamera = "0"
-- Follow Camera (on here) swings the camera back behind you as you move: held off while tank turning,
-- so the camera stick looks around freely; left alone while the camera stick steers.
local function follow() return C_CVar.GetCVar("GamepadCameraFollowOnStick") end
press(0.6)
check(tank() == "2" and follow() == "0", "left stick steering: Follow Camera held off")
slash("status")
check(lastPrint():find("GamepadCameraFollowOnStick=0", 1, true), "status shows it: " .. lastPrint())
stopAll()
check(follow() == "1" and temp.GamepadCameraFollowOnStick == nil, "...the player's own Follow Camera back after")
slash("stick 1")
press(0.6)
check(eff() == "2" and follow() == "1" and temp.GamepadCameraFollowOnStick == nil, "camera stick steering: Follow Camera left alone")
stopAll()
slash("stick 2")
flags.GamepadCameraFollowOnStick = nil; printed = {}; fire("PLAYER_LOGIN")
press(0.6)
check(tank() == "2" and temp.GamepadCameraFollowOnStick == nil, "a client without the setting: left stick steering still works")
stopAll()
flags.GamepadCameraFollowOnStick = {}; printed = {}; fire("PLAYER_LOGIN")
check(saved.GamepadCameraFollowOnStick == "1", "saved Follow Camera never touched")

-- A client that won't let the tank-turn setting be overridden either: the camera stick steers.
local function relogin() printed = {}; fire("PLAYER_LOGIN") end
for _, case in ipairs({
	{ "missing", function() flags.GamePadTankTurnSpeed = nil end },
	{ "secure", function() flags.GamePadTankTurnSpeed = { secure = true } end },
	{ "read-only", function() flags.GamePadTankTurnSpeed = { readOnly = true } end },
	{ "lookup raises an error", function() flags.GamePadTankTurnSpeed = { infoErrors = true } end },
}) do
	case[2]()
	relogin()
	check(printed[1] and printed[1]:find("the left stick can't steer") and #printed == 1, case[1] .. ": login says so (left stick on)")
	check(ns.CanSteerWithLeftStick() == false, case[1] .. ": left stick steering unavailable")
	nMessages = #messages
	press(0.6)
	check(eff() == "2" and temp.GamePadTankTurnSpeed == nil and messages[#messages] == "Autorun steering on" and #messages == nMessages + 1,
		case[1] .. ": the camera stick steers instead")
	stopAll()
end
slash("stick 1")
relogin()
check(#printed == 0, "unavailable but left stick off: login says nothing")
slash("stick 2")
check(lastPrint():find("the left stick can't steer") and AutoRunSteerDB.leftStick == true, "picking the left stick when unavailable says why")
flags.GamePadTankTurnSpeed = {}
relogin()
check(#printed == 0 and ns.CanSteerWithLeftStick() == true, "available again: login says nothing")
slash("stick 1")
check(AutoRunSteerDB.leftStick == false, "leftstick off")
slash("hold 0.8")
check(AutoRunSteerDB.holdTime == 0.8, "hold 0.8 saved")
slash("hold 3")
check(AutoRunSteerDB.holdTime == 0.8 and lastPrint():find("between 0.2 and 2.0"), "hold 3 refused")
-- A bare word flips its setting either way.
for _, toggle in ipairs({ { "stick", "leftStick" }, { "", "enabled" } }) do
	local before = ns.Setting(toggle[2])
	slash(toggle[1])
	local once = ns.Setting(toggle[2])
	slash(toggle[1])
	check(once == not before and ns.Setting(toggle[2]) == before, "/autorunsteer " .. toggle[1] .. " flips " .. toggle[2] .. " both ways")
end
-- The control scheme: Default (the 1.4 controls) unless picked otherwise.
check(AutoRunSteerDB.scheme == nil and ns.Setting("scheme") == "default", "the default control scheme is Default")
slash("scheme")
check(AutoRunSteerDB.scheme == "alternative" and lastPrint():find("control scheme - Alternative: not available", 1, true),
	"/autorunsteer scheme flips to Alternative, and says it's not available here (no layout API): " .. lastPrint())
slash("scheme")
check(AutoRunSteerDB.scheme == "default" and lastPrint():find("control scheme - Default: pressing left stick forward / back or clicking it disengages autorun.", 1, true),
	"...and back, saying what it does: " .. lastPrint())
slash("scheme 2"); slash("scheme 1")
check(AutoRunSteerDB.scheme == "default", "scheme alternative / scheme default")
-- A number a choice command doesn't have: it says which it takes, and changes nothing.
for _, case in ipairs({ { "scheme 3", "scheme", "scheme 1 (Default) or 2 (Alternative)" },
	{ "stick 0", "leftStick", "stick 1 (right) or 2 (left)" }, { "systemtext 2", "systemText", "systemtext 0 (off) or 1 (on)" },
	{ "stick left", "leftStick", "stick 1 (right) or 2 (left)" },
	{ "ignoreforward 3", "ignoreForward", "ignoreforward 0 (off), 1 (left stick only) or 2 (both sticks)" } }) do
	local before = AutoRunSteerDB[case[2]]
	slash(case[1])
	check(AutoRunSteerDB[case[2]] == before and lastPrint():find("use /autorunsteer " .. case[3] .. ".", 1, true),
		"/autorunsteer " .. case[1] .. ": says which it takes: " .. lastPrint())
end
-- Ignore Left Stick Forward has three: the bare word steps through them, back to off after both.
do
	local steps = {}
	for _, answer in ipairs({ "while the left stick steers", "whichever stick steers", "ends a steered run again" }) do
		slash("ignoreforward")
		steps[#steps + 1] = tostring(ns.Setting("ignoreForward")) .. (lastPrint():find(answer, 1, true) and "" or "?")
	end
	check(table.concat(steps, " ") == "left both false", "/autorunsteer ignoreforward steps through its three, saying so: "
		.. table.concat(steps, " "))
end
slash("status")
check(lastPrint():find("scheme=default", 1, true), "status shows the scheme")
-- 1.4's "leftstick [on|off]" still works.
slash("leftstick on")
check(AutoRunSteerDB.leftStick == true and lastPrint():find("left stick steers", 1, true), "leftstick on (1.4's command) still works")
slash("leftstick")
check(AutoRunSteerDB.leftStick == false and lastPrint():find("camera stick steers", 1, true), "...and a bare leftstick flips it")

-- The options page ----------------------------------------------------------------------------
check(#categories == 1 and categories[1].name == "AutoRunSteer", "options page registered once, under the addon's name")
local panel = categories[1].frame
check(panel and panel.OnRefresh and panel.OnDefault, "canvas page with refresh and defaults")
check(panel.scripts.OnShow == nil and panel.scripts.OnHide == nil, "page has no OnShow / OnHide")
local checks, sliders, stickDropdown = panel.Checks, panel.Sliders, panel.StickDropdown
local function shown(key) return sliders[key].Labels[MinimalSliderWithSteppersMixin.Label.Right]:GetText() end
check(checks.enabled and checks.castTurn == nil and checks.leftStick == nil and checks.ignoreForward == nil and stickDropdown
	and panel.SchemeDropdown and panel.IgnoreForwardControl and sliders.holdTime and sliders.tankTurnSpeed,
	"page has the enabled checkbox, the steering stick, control scheme and Ignore Left Stick Forward dropdowns and the hold "
	.. "time / turn speed sliders (no casting)")
panel:OnRefresh()
check(checks.enabled:GetChecked() == true and checks.systemText:GetChecked() == true, "checkboxes show the settings")
checks.systemText:Click()
check(AutoRunSteerDB.systemText == false, "Display System Text: unticking it turns it off")
checks.systemText:Click()
check(AutoRunSteerDB.systemText == true, "...and ticking it on")
check(stickDropdown.text == "Right stick" and #stickDropdown.radios == 2 and stickDropdown.radios[2].text == "Left stick",
	"steering stick dropdown: right or left, showing the right stick")
check(shown("holdTime") == "0.8 s" and shown("tankTurnSpeed") == "2.0" and sliders.tankTurnSpeed.Slider:GetValue() == 2, "sliders show the settings")
check(sliders.holdTime.Slider.min == 0.2 and sliders.holdTime.Slider.max == 2 and sliders.tankTurnSpeed.Slider.min == 0.1
	and sliders.tankTurnSpeed.Slider.max == 20, "the sliders' ends are the commands'")
check(panel.StickNote:GetText() == "", "no 'not available' note when the client allows it")
local schemeDropdown = panel.SchemeDropdown
check(schemeDropdown.text == "Default" and #schemeDropdown.radios == 2 and schemeDropdown.radios[2].text == "Alternative",
	"control scheme dropdown: Default or Alternative, showing Default")
check(panel.DefaultLine:GetText() == "Default: pressing left stick forward / back or clicking it disengages autorun."
	and panel.DefaultLine.font == "GameFontHighlightSmall" and panel.AlternativeLine.font == "GameFontDisableSmall",
	"under it, what each scheme does, the one in use bright")
check(panel.AlternativeLine:GetText():find("not available", 1, true), "no controller layout here: the alternative line says it's not available")
printed = {}
check(schemeDropdown.parent:OnSmartNavClick() and AutoRunSteerDB.scheme == "alternative" and schemeDropdown.text == "Alternative"
	and panel.AlternativeLine.font == "GameFontHighlightSmall" and panel.DefaultLine.font == "GameFontDisableSmall",
	"A on it picks Alternative, its line bright")
check(panel.AlternativeLine:GetText():find("not available", 1, true) and not lastPrint():find("steers the default way", 1, true),
	"...its line says it's not available here (no chat)")
schemeDropdown:OpenMenu()
check(AutoRunSteerDB.scheme == "default" and schemeDropdown.text == "Default" and not schemeDropdown.menuOpen
	and panel.DefaultLine.font == "GameFontHighlightSmall", "a click picks the other scheme without opening a menu")
-- Ignore Left Stick Forward: off (the default), left stick only or both sticks. It's the Default
-- scheme's: greyed out with Alternative picked, whichever stick is picked otherwise.
local forwardControl = panel.IgnoreForwardControl
local forwardDropdown = forwardControl.Dropdown
check(forwardDropdown.text == "Off" and #forwardDropdown.radios == 3 and forwardDropdown.radios[2].text == "Left stick only"
	and forwardDropdown.radios[3].text == "Both sticks", "Ignore Left Stick Forward dropdown: off, left stick only or both sticks, showing off")
local function ignoreForwardUsable(usable)
	return forwardDropdown:IsEnabled() == usable and forwardControl.IncrementButton:IsEnabled() == usable
		and panel.IgnoreForwardLabel.font == (usable and "GameFontHighlight" or "GameFontDisable")
end
check(ignoreForwardUsable(true), "Default: available, with the right stick picked too (both sticks is a choice)")
check(forwardControl:OnSmartNavClick() and AutoRunSteerDB.ignoreForward == "left" and forwardDropdown.text == "Left stick only",
	"A on it: left stick only")
forwardDropdown:OpenMenu()
check(AutoRunSteerDB.ignoreForward == "both" and forwardDropdown.text == "Both sticks" and not forwardDropdown.menuOpen,
	"a click: both sticks, without opening a menu")
check(forwardControl:OnSmartNavClick() and AutoRunSteerDB.ignoreForward == false and forwardDropdown.text == "Off",
	"...then off again (saved as false: 1.6.1 reads any other value as on)")
forwardControl.IncrementButton:Click(); forwardControl.IncrementButton:Click()
check(AutoRunSteerDB.ignoreForward == "both" and forwardDropdown.text == "Both sticks", "> > steps to both sticks")
forwardControl.DecrementButton:Click()
check(AutoRunSteerDB.ignoreForward == "left", "< steps back to left stick only")
slash("scheme 2")
check(ignoreForwardUsable(false), "Alternative picked: greyed out, its steppers too")
check(forwardControl:OnSmartNavClick() and AutoRunSteerDB.ignoreForward == "left", "...A on it changes nothing")
forwardDropdown:OpenMenu()
check(AutoRunSteerDB.ignoreForward == "left" and not forwardDropdown.menuOpen, "...nor does a click")
slash("scheme 1")
check(ignoreForwardUsable(true), "...back with Default")
slash("ignoreforward 0")
check(forwardDropdown.text == "Off", "a slash change shows on the page")
check(stickDropdown.parent:OnSmartNavClick() and AutoRunSteerDB.leftStick == true and stickDropdown.text == "Left stick",
	"A on the dropdown picks the left stick")
press(1)
check(tank() == "2" and eff() == "0", "...and steering uses it")
stickDropdown:OpenMenu()
check(AutoRunSteerDB.leftStick == false and stickDropdown.text == "Right stick" and not stickDropdown.menuOpen,
	"a click picks the other stick without opening a menu")
check(eff() == "2" and temp.GamePadTankTurnSpeed == nil, "...mid-steer: the camera stick steers")
stickDropdown.parent.IncrementButton:Click()
check(AutoRunSteerDB.leftStick == true and stickDropdown.text == "Left stick", "> steps to the left stick")
stickDropdown.parent.IncrementButton:Click()
check(AutoRunSteerDB.leftStick == true and stickDropdown.text == "Left stick", "> stops at the left stick")
stickDropdown.parent.DecrementButton:Click()
check(AutoRunSteerDB.leftStick == false and stickDropdown.text == "Right stick", "< steps back to the right stick")
slash("stick 2")
check(stickDropdown.text == "Left stick", "a slash change shows on the page")
slash("turnspeed 3")
check(shown("tankTurnSpeed") == "3.0" and sliders.tankTurnSpeed.Slider:GetValue() == 3 and tank() == "3", "turnspeed shows on the slider, applied live")
-- Dragging: tenths, saved exactly.
sliders.tankTurnSpeed.Slider:SetValue(3.3700000001)
check(AutoRunSteerDB.tankTurnSpeed == 3.4 and tank() == "3.4", "drag the turn speed: tenths, live")
sliders.holdTime.Slider:SetValue(1.2300000001)
check(AutoRunSteerDB.holdTime == 1.2, "drag the hold time: tenths")
-- The arrows: turn speed by halves, to the next half; hold time by tenths.
local function arrow(key, which, n) for _ = 1, n or 1 do sliders[key][which]:Click() end end
slash("turnspeed 2.3")
arrow("tankTurnSpeed", "Forward")
check(AutoRunSteerDB.tankTurnSpeed == 2.5 and tank() == "2.5" and shown("tankTurnSpeed") == "2.5", "turn speed >: to the next half, live")
arrow("tankTurnSpeed", "Forward")
check(AutoRunSteerDB.tankTurnSpeed == 3, "turn speed >: another half")
arrow("tankTurnSpeed", "Back")
check(AutoRunSteerDB.tankTurnSpeed == 2.5, "turn speed <: back a half")
slash("turnspeed 2.3")
arrow("tankTurnSpeed", "Back")
check(AutoRunSteerDB.tankTurnSpeed == 2, "turn speed <: from between halves to the one below")
arrow("tankTurnSpeed", "Forward", 50)
check(AutoRunSteerDB.tankTurnSpeed == 20, "turn speed stops at 20")
arrow("tankTurnSpeed", "Back", 50)
check(AutoRunSteerDB.tankTurnSpeed == 0.1 and tank() == "0.1", "turn speed stops at 0.1")
arrow("tankTurnSpeed", "Forward")
check(AutoRunSteerDB.tankTurnSpeed == 0.5, "turn speed > from 0.1: 0.5")
slash("turnspeed 2.35")
check(AutoRunSteerDB.tankTurnSpeed == 2.35 and tank() == "2.35", "a typed speed between tenths stays (showing it on the slider doesn't round it)")
slash("hold 0.5")
arrow("holdTime", "Forward")
check(AutoRunSteerDB.holdTime == 0.6 and shown("holdTime") == "0.6 s", "hold >: 0.6 exactly")
arrow("holdTime", "Forward", 30)
check(AutoRunSteerDB.holdTime == 2, "hold stops at 2")
arrow("holdTime", "Back", 30)
check(AutoRunSteerDB.holdTime == 0.2, "hold stops at 0.2")
checks.enabled:Click()
check(AutoRunSteerDB.enabled == false and temp.GamePadTankTurnSpeed == nil and temp.GamePadTurnWithCamera == nil, "enabled checkbox off mid-steer: overrides cleared")
-- Defaults.
AutoRunSteerDB.scheme, AutoRunSteerDB.ignoreForward = "alternative", "both"
panel:OnDefault()
check(ns.Setting("enabled") == true and ns.Setting("holdTime") == 0.5 and ns.Setting("leftStick") == false
	and ns.Setting("tankTurnSpeed") == 1 and AutoRunSteerDB.tankTurnSpeed == nil and AutoRunSteerDB.scheme == nil
	and ns.Setting("scheme") == "default" and ns.Setting("systemText") == false and AutoRunSteerDB.ignoreForward == nil
	and ns.Setting("ignoreForward") == false, "defaults (unset)")
check(checks.enabled:GetChecked() and not checks.systemText:GetChecked() and stickDropdown.text == "Right stick" and schemeDropdown.text == "Default"
	and forwardDropdown.text == "Off" and shown("holdTime") == "0.5 s" and shown("tankTurnSpeed") == "1.0", "page shows the defaults")
panel:OnRefresh()
check(AutoRunSteerDB.tankTurnSpeed == nil and AutoRunSteerDB.holdTime == nil, "showing the settings doesn't save them (the turn speed stays unpicked)")
AutoRunSteerDB.systemText = true
stopAll()
-- Tooltips.
stickDropdown.hooks.OnEnter(stickDropdown)
check(tooltip.shown and tooltip.owner == stickDropdown and tooltip.text:find("Which stick steers"), "dropdown tooltip")
stickDropdown.hooks.OnLeave(stickDropdown)
check(not tooltip.shown, "tooltip hides")
schemeDropdown.hooks.OnEnter(schemeDropdown)
check(tooltip.text:find("Default: your controls stay the game's", 1, true) and tooltip.text:find("Alternative:", 1, true),
	"control scheme tooltip: both schemes")
schemeDropdown.hooks.OnLeave(schemeDropdown)
checks.systemText.hooks.OnEnter(checks.systemText)
check(tooltip.text == "Display AutoRunSteer's system messages (/autorunsteer systemtext 0/1)", "Display System Text tooltip: " .. tostring(tooltip.text))
checks.systemText.hooks.OnLeave(checks.systemText)
forwardDropdown.hooks.OnEnter(forwardDropdown)
check(tooltip.text:find("Left stick only: while the left stick steers.", 1, true) and tooltip.text:find("Both sticks: whichever", 1, true)
	and tooltip.text:find("Default scheme, not in combat (/autorunsteer ignoreforward 0/1/2).", 1, true),
	"Ignore Left Stick Forward tooltip: both choices, the scheme and the command")
forwardDropdown.hooks.OnLeave(forwardDropdown)
-- The chat commands, listed at the bottom of the page: each one the addon takes, and all of them on
-- the page (the Settings panel's page is about 600 pixels tall).
do
	local listed, lowest = {}, 0
	for _, fs in ipairs(panel.fontStrings) do
		local command = (fs:GetText() or ""):match("^/autorunsteer ?(.*)$")
		if command then listed[#listed + 1] = command end
		if fs.point and fs.point[3] then lowest = math.min(lowest, fs.point[3]) end
	end
	check(#listed == 9 and lowest > -590, "the page lists the nine chat commands, all on the page (lowest line at " .. lowest .. ")")
	local settingsBefore = deepCopy(AutoRunSteerDB)
	for _, command in ipairs(listed) do
		-- ("stick 1/2": each number; a command without them twice, so a flip flips back.)
		local word, numbers = command:match("^(%a+) (%d/[%d/]+)$")
		local runs = { command, command }
		if word then
			runs = {}
			for number in numbers:gmatch("%d") do runs[#runs + 1] = word .. " " .. number end
		end
		if command ~= "status" and command ~= "intro" then
			for _, run in ipairs(runs) do
				slash(run)
				check(not lastPrint():find("enabled=", 1, true) and not lastPrint():find("use /autorunsteer", 1, true),
					"/autorunsteer " .. run .. " is a command the addon takes")
			end
		end
	end
	for key in pairs(AutoRunSteerDB) do AutoRunSteerDB[key] = nil end
	for key, value in pairs(settingsBefore) do AutoRunSteerDB[key] = value end
	panel:OnRefresh()
end
-- Unavailable on this client: the page says so.
flags.GamePadTankTurnSpeed = nil
relogin(); panel:OnRefresh()
check(panel.StickNote:GetText():find("isn't available"), "page notes when the left stick can't steer")
flags.GamePadTankTurnSpeed = {}
relogin(); panel:OnRefresh()
check(panel.StickNote:GetText() == "", "note goes when it can")
-- D-pad navigation: a fresh button list each time the page comes into view, never in combat.
navRefreshes = 0
local turnSpeed = panel.Sliders.tankTurnSpeed
combat = true; now = now + 1; panel.OnUpdate(panel); combat = false
check(navJumpCalls == 0, "in combat: no D-pad links yet")
now = now + 1
navRefreshes = 0
panel.OnUpdate(panel)
check(navRefreshes == 1, "page in view: buttons re-listed")
local holdTime, stickControl, schemeControl = panel.Sliders.holdTime, panel.StickDropdown.parent, panel.SchemeDropdown.parent
local function jump(control, direction) return navJumps[control] and navJumps[control][direction] end
check(jump(checks.enabled, "DOWN") == holdTime.Back and jump(holdTime.Back, "DOWN") == stickControl and jump(holdTime.Forward, "DOWN") == stickControl
	and jump(stickControl, "DOWN") == schemeControl and jump(schemeControl, "DOWN") == forwardControl
	and jump(forwardControl, "DOWN") == turnSpeed.Back
	and jump(turnSpeed.Back, "DOWN") == checks.systemText and jump(turnSpeed.Forward, "DOWN") == checks.systemText
	and jump(checks.systemText, "DOWN") == panel.IntroButton,
	"D-pad down: Enable, hold time, steering stick, control scheme, Ignore Left Stick Forward, turn speed, Display System Text, Show Introduction")
check(jump(panel.IntroButton, "UP") == checks.systemText and jump(checks.systemText, "UP") == turnSpeed.Back
	and jump(turnSpeed.Forward, "UP") == forwardControl and jump(forwardControl, "UP") == schemeControl
	and jump(schemeControl, "UP") == stickControl and jump(stickControl, "UP") == holdTime.Back
	and jump(holdTime.Forward, "UP") == checks.enabled, "D-pad up: the same rows back")
check(jump(checks.enabled, "UP") == nil and jump(panel.IntroButton, "DOWN") == nil, "above the first row and below the last stay the panel's")
local jumpCalls = navJumpCalls
now = now + 0.05; panel.OnUpdate(panel)
check(navRefreshes == 1, "still in view: not again")
now = now + 1; combat = true; panel.OnUpdate(panel)
check(navRefreshes == 1, "back in view in combat: waits")
combat = false; now = now + 0.05; panel.OnUpdate(panel)
check(navRefreshes == 2, "combat over: re-listed")
check(navJumpCalls == jumpCalls and panel.IntroButton.text == "Show Introduction", "the D-pad links are set once")
check(#categories == 1, "logging in again doesn't register a second page")

-- Without the steering layout (here: no layout API), the camera stick steers through the camera at
-- the turn speed (within the game's camera speed range), and at the game's own speed until one is picked.
local function cameraSpeed() return C_CVar.GetCVar("GamePadCameraYawSpeed") end
check(AutoRunSteerDB.tankTurnSpeed == nil and ns.Setting("leftStick") == false, "turn speed unset, camera stick steering")
press(0.6)
check(eff() == "2" and temp.GamePadCameraYawSpeed == nil and cameraSpeed() == "1.3", "no turn speed picked: the camera stick keeps the game's speed")
slash("turnspeed 2")
check(cameraSpeed() == "2" and lastPrint():find("you turn at speed 2 while steering.", 1, true), "turnspeed mid-steer: the camera stick turns at it at once")
slash("turnspeed 20")
check(cameraSpeed() == "5", "20: the camera stick at 5, the game's most")
slash("turnspeed 0.1")
check(cameraSpeed() == "0.5", "0.1: the camera stick at 0.5, the game's least")
slash("turnspeed 3")
startCast(); advance(0.2); endCast()
check(cameraSpeed() == "3", "a cast mid-steer keeps it")
stopAll()
check(temp.GamePadCameraYawSpeed == nil and cameraSpeed() == "1.3", "steering over: the game's camera speed back")
startCast(); advance(0.2)
check(temp.GamePadTurnWithCamera == nil and temp.GamePadCameraYawSpeed == nil, "casting while not steering: nothing changes")
endCast()
for _, exit in ipairs(exits) do
	press(0.6)
	local on = cameraSpeed() == "3"
	exit[2]()
	check(on and temp.GamePadCameraYawSpeed == nil, "the camera stick's turn speed ends on " .. exit[1])
	slash("on"); stopAll()
end
slash("stick 2")
press(0.6)
check(tank() == "3" and temp.GamePadCameraYawSpeed == nil, "left stick: tank turns at the speed, camera speed untouched")
stopAll()
slash("stick 1")
flags.GamePadCameraYawSpeed = nil; relogin()
press(0.6)
check(eff() == "2" and temp.GamePadCameraYawSpeed == nil, "no camera speed setting on this client: steering still works")
stopAll()
flags.GamePadCameraYawSpeed = {}; relogin()
panel:OnDefault()
AutoRunSteerDB.systemText = true
press(0.6)
check(AutoRunSteerDB.tankTurnSpeed == nil and temp.GamePadCameraYawSpeed == nil, "Defaults: back to the game's camera speed")
stopAll()
check(saved.GamePadCameraYawSpeed == "1.3", "saved camera speed never touched")

-- Steering with the left stick, with the steering layout ---------------------------------------
local function runThreshold() return C_CVar.GetCVar("GamePadRunThreshold") end
-- "movement X/Y camera X/Y" in the layout the game uses.
local function sticks()
	local m, c = stickInUse("Movement"), stickInUse("Camera")
	return m.axisX .. "/" .. m.axisY .. " " .. c.axisX .. "/" .. c.axisY
end
setLayoutApi(true)
relogin()
check(#printed == 0 and ns.CanSteerWithLeftStick(), "layout API: login says nothing")
slash("status")
check(lastPrint():find("canChangeLayout=true, layout=nil", 1, true) and lastPrint():find("GamePadRunThreshold=0.5", 1, true),
	"status shows the layout and the run threshold: " .. lastPrint())
panel:OnRefresh()
check(panel.AlternativeLine:GetText() == "Alternative: pressing left stick down disengages autorun, left stick orbits the camera.",
	"with the controller layout, the alternative line says what it does")
-- The Default scheme leaves the controller layout as the game has it, whichever stick steers, in
-- combat or not, Blizzard's UI reading the sticks or not.
local calls, reads = pad.gets + pad.sets + pad.deletes + pad.applies, stickReads
local listenerReads = 0
inputBindingAxisListener = setmetatable({}, { __index = function(_, k) listenerReads = listenerReads + 1; return axisListener[k] end })
printed = {}
for _, stick in ipairs({ "off", "on" }) do
	slash("leftstick " .. stick)
	press(0.6)
	local on = temp.GamePadTurnWithCamera ~= nil
	axisListener.right.func = radial; advance(0.1); axisListener.right.func = nil
	slash("turnspeed 3"); slash("stick"); slash("stick"); slash("hold 0.6")
	stopAll()
	combat = true; press(0.6)
	local onInCombat = temp.GamePadTurnWithCamera ~= nil
	stopAll(); combat = false
	check(on and onInCombat, "Default: steering with the " .. (stick == "on" and "left" or "camera") .. " stick, in and out of combat")
end
check(pad.gets + pad.sets + pad.deletes + pad.applies == calls and pad.blocked == 0
	and not table.concat(printed, " | "):find("layout", 1, true), "...never touches the controller layout, and says nothing about it")
check(listenerReads == 0 and stickReads == reads, "...nor reads Blizzard's stick listener or the controller's sticks")
inputBindingAxisListener = axisListener
slash("turnspeed 1"); slash("hold 0.5")
press(0.6)
check(tank() == "1" and runThreshold() == "0" and eff() == "0" and stickInUse("Movement").axisY == "LStickY",
	"Default, left stick: tank turning without ever walking; its up/down still moves you (so it stops the run)")
stopAll()
-- Ignore Left Stick Forward (off by default; the Default scheme's): while steering, a layout shifts
-- the left stick's up/down down and halves it, and the sticks reading it get a deadzone over the half
-- (and the game's 0.25 left/right): forward and rest read nothing, back past about a third. "Left
-- stick only": while the left stick steers; "both sticks": whichever stick steers.
local function axisInUse(name) for _, a in ipairs(pad.inUse.axisConfigs) do if a.axis == name then return a end end end
check(AutoRunSteerDB.ignoreForward == nil and ns.Setting("ignoreForward") == false, "Ignore Left Stick Forward is off by default")
slash("ignoreforward 1")
check(AutoRunSteerDB.ignoreForward == "left" and lastPrint():find("while the left stick steers", 1, true), "ignoreforward 1: " .. lastPrint())
-- Left stick only, with the camera stick steering: nothing (the left stick is the one you move with then).
slash("stick 1")
press(0.6)
check(pad.addonLayout == nil and axisInUse("LStickY") == nil and stickInUse("Movement").deadzoneY == 0.05 and eff() == "2"
	and temp.GamePadTankTurnSpeed == nil and temp.GamePadRunThreshold == nil,
	"left stick only, the camera stick steering: no filter (the left stick's forward ends the run as usual), the player's run threshold")
slash("status")
check(lastPrint():find("ignoreForward=left", 1, true) and lastPrint():find("layout=nil", 1, true), "...status: " .. lastPrint())
stopAll()
slash("stick 2")
press(0.6)
local lstickY = axisInUse("LStickY")
check(pad.addonLayout and (pad.addonLayout.comment or ""):find("^AutoRunSteer:") and lstickY and lstickY.shift == 1 and lstickY.scale == -0.5
	and stickInUse("Movement").deadzoneY == 0.65 and stickInUse("Movement").deadzoneX == 0.25 and stickInUse("Left").deadzoneY == 0.65
	and stickInUse("Left").deadzoneX == 0.25 and sticks() == "LStickX/LStickY RStickX/RStickY",
	"left stick only, the left stick steering: its up/down shifted and halved, deadzones over the half; the sticks stay the game's")
-- What the game does with it: the controller reads the stick's up as negative (its own layout flips
-- that, scale -1, but ours replaces the flip), then the shift and scale, then the stick's deadzone.
do
	local function read(raw)
		local value = (raw + lstickY.shift) * lstickY.scale
		local deadzone = stickInUse("Movement").deadzoneY
		return math.abs(value) < deadzone and 0 or value
	end
	check(read(-1) == 0 and read(-0.5) == 0 and read(0) == 0 and read(0.2) == 0 and read(0.5) < 0 and read(1) == -1,
		"so pushed forward (all the way or partly) or at rest it reads nothing; pulled back past about a third it reads back")
end
check(tank() == "1" and eff() == "0" and runThreshold() == "0",
	"...tank turning, the camera stick free, and a nudge never slows the run to a walk (run threshold 0)")
slash("status")
check(lastPrint():find("ignoreForward=left", 1, true) and lastPrint():find("layout=noforward", 1, true), "status shows it: " .. lastPrint())
local filterCalls = pad.sets + pad.deletes + pad.applies
axisListener.right.func = radial; advance(0.1); axisListener.right.func = nil; advance(0.1)
check(pad.sets + pad.deletes + pad.applies == filterCalls, "the radial menu up and down changes nothing (the camera stick is the game's)")
axisListener.left.func = radial; advance(0.1)
check(pad.addonLayout == nil and tank() == "1", "a UI reading the movement stick: the filter comes out (still tank turning)")
axisListener.left.func = nil; advance(0.1)
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1, "...and goes back in")
slash("stick 1")
check(pad.addonLayout == nil and eff() == "2" and temp.GamePadTankTurnSpeed == nil and temp.GamePadRunThreshold == nil,
	"the camera stick picked mid-steer: the filter comes out")
slash("stick 2")
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1 and tank() == "1", "...back in with the left stick")
slash("ignoreforward 0")
check(pad.addonLayout == nil and tank() == "1" and runThreshold() == "0", "turned off mid-steer: the filter comes out (still tank turning)")
slash("ignoreforward 1")
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1, "...on again mid-steer: back in")
stopAll()
check(pad.addonLayout == nil and axisInUse("LStickY") == nil and stickInUse("Movement").deadzoneY == 0.05
	and temp.GamePadRunThreshold == nil and runThreshold() == "0.5", "stopping: the game's layout and the player's run threshold back")
-- Both sticks: with the camera stick steering too (it steers the Default way), and a nudge the filter
-- ignores never slows the run to a walk then either.
slash("ignoreforward 2")
check(AutoRunSteerDB.ignoreForward == "both" and lastPrint():find("whichever stick steers", 1, true), "ignoreforward 2: " .. lastPrint())
slash("stick 1")
press(0.6)
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1 and eff() == "2" and temp.GamePadTankTurnSpeed == nil
	and runThreshold() == "0", "both sticks, the camera stick steering: forward ignored, the camera stick steers, never walking")
slash("stick 2")
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1 and tank() == "1" and eff() == "0",
	"...the left stick picked mid-steer: still ignored, now tank turning")
stopAll()
check(pad.addonLayout == nil and runThreshold() == "0.5", "...and gone after")
-- ...into combat with the camera stick steering: out (forward ends the run again), and the player's run
-- threshold back, as nothing tank-turns; back in after.
slash("stick 1"); slash("systemtext 0")
press(0.6)
broadcast("PLAYER_REGEN_DISABLED"); combat = true
check(pad.addonLayout == nil and pad.blocked == 0 and eff() == "2" and temp.GamePadRunThreshold == nil,
	"both sticks, combat starts mid-steer with the camera stick: the filter comes out, the player's run threshold back")
combat = false; broadcast("PLAYER_REGEN_ENABLED")
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1 and runThreshold() == "0", "...combat over: back in, never walking")
stopAll()
slash("stick 2"); slash("systemtext 1")
slash("ignoreforward 1")
-- In combat the game refuses layout changes: the filter comes out when it starts, back after.
slash("systemtext 0")
press(0.6)
broadcast("PLAYER_REGEN_DISABLED"); combat = true
check(pad.addonLayout == nil and pad.blocked == 0 and tank() == "1" and runThreshold() == "0",
	"combat starts mid-steer: the filter comes out (forward ends the run again), still tank turning without walking")
StopAutoRun()
press(0.6)
check(pad.addonLayout == nil and pad.blocked == 0, "steering in combat: no filter, nothing blocked")
combat = false; broadcast("PLAYER_REGEN_ENABLED")
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1, "combat over mid-steer: the filter back in")
stopAll()
slash("systemtext 1")
-- A player's own shift and scale on that axis: the filter goes on top, so their forward is ignored.
pad.userLayout = deepCopy(DEFAULT_LAYOUT)
table.insert(pad.userLayout.axisConfigs, { axis = "LStickY", shift = 0.1, scale = -2 })
layoutApi.ApplyConfigs()
press(0.6)
lstickY = axisInUse("LStickY")
check(lstickY and math.abs(lstickY.shift - 0.6) < 1e-9 and lstickY.scale == -1, "a player's own shift and scale: the filter on top of theirs")
stopAll()
check(axisInUse("LStickY").shift == 0.1 and axisInUse("LStickY").scale == -2, "...and theirs back after")
-- A player's own layout with no entry for that axis (this one lists only the triggers): one is made.
pad.userLayout = deepCopy(DEFAULT_LAYOUT)
layoutApi.ApplyConfigs()
press(0.6)
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1 and axisInUse("LStickY").scale == -0.5,
	"a player's own layout without that axis: the filter makes its entry, on top of the controller's flip")
stopAll()
check(axisInUse("LStickY") == nil, "...gone again after")
pad.userLayout = nil; layoutApi.ApplyConfigs()
-- The Alternative scheme: the steering layout (as in 1.5).
printed = {}
slash("scheme 2")
check(ns.Setting("scheme") == "alternative" and #printed == 1 and not printed[1]:find("default way", 1, true),
	"Alternative picked, available: nothing to warn about")
press(0.6)
check(sticks() == "LStickX/PStickY RStickX/LStickY" and not (axisInUse("LStickY") or {}).shift,
	"Ignore Left Stick Forward is the Default scheme's: with Alternative (left stick steering), its own layout, nothing shifted")
stopAll()
slash("ignoreforward 0")
local setsBeforeTap = pad.sets
press(0.2)
check(autorun and pad.addonLayout == nil and pad.sets == setsBeforeTap and temp.GamePadTankTurnSpeed == nil, "quick tap: nothing changes")
stopAll()
nMessages = #messages
press(0.6)
local movement, camera = stickInUse("Movement"), stickInUse("Camera")
check(movement.axisY == "PStickY" and movement.axisX == "LStickX" and movement.deadzoneY == 0.05 and movement.deadzoneX == 0.05,
	"hold: the left stick's up/down is taken away, nothing else about it changes")
check(camera.axisX == "RStickX" and camera.axisY == "LStickY" and camera.deadzoneY == 0.2,
	"the camera: left/right on the camera stick, up/down on the left stick, its own deadzones")
check(pad.addonLayout and (pad.addonLayout.comment or ""):find("^AutoRunSteer:"), "the saved layout is marked as the addon's")
local triggers = 0
for _, axis in ipairs(pad.addonLayout.axisConfigs) do
	if axis.buttonPos == "PADLTRIGGER" or axis.buttonPos == "PADRTRIGGER" then triggers = triggers + 1 end
end
check(triggers == 2 and #pad.addonLayout.stickConfigs == 8, "the steering layout carries the whole game layout, triggers and all eight sticks")
check(tank() == "1" and runThreshold() == "0", "the left stick tank-turns and never walks")
check(temp.GamePadTurnWithCamera == "0", "the camera stick isn't made to steer: it looks around (Turn Player with Camera held at \"when moving\")")
check(messages[#messages] == "Autorun steering on (left stick)" and #messages == nMessages + 1, "left stick message")
slash("status")
check(lastPrint():find("layout=left", 1, true) and lastPrint():find("GamePadRunThreshold=0,", 1, true), "status shows the layout in and the run threshold")
startCast(); advance(0.2)
check(temp.GamePadTurnWithCamera == "0" and stickInUse("Movement").axisY == "PStickY" and tank() == "1", "a cast mid-steer changes nothing")
endCast()
check(temp.GamePadTurnWithCamera == "0" and stickInUse("Movement").axisY == "PStickY", "...after it too")
slash("stick 1")
check(sticks() == "RStickX/PStickY LStickX/RStickY" and (pad.addonLayout.comment or ""):find("^AutoRunSteer:") and tank() == "1"
	and temp.GamePadTurnWithCamera == "0", "leftstick off mid-steer: the camera stick steers the same way, the left stick looks around")
slash("stick 2")
check(sticks() == "LStickX/PStickY RStickX/LStickY" and tank() == "1" and temp.GamePadTurnWithCamera == "0",
	"leftstick on mid-steer: back to the left stick, built from the layout from before steering")
stopAll()
check(stickInUse("Movement").axisY == "LStickY" and pad.addonLayout == nil and temp.GamePadRunThreshold == nil and temp.GamePadTankTurnSpeed == nil,
	"stopping takes the layout out and deletes the saved one")
local calls = pad.sets + pad.deletes + pad.applies
slash("turnspeed 3"); slash("hold 0.6"); fire("PLAYER_STOPPED_MOVING"); fire("PLAYER_ENTERING_WORLD"); slash("turnspeed 1"); slash("hold 0.5")
check(pad.sets + pad.deletes + pad.applies == calls, "not steering: settings and stops don't touch the controller layout")
for _, exit in ipairs(exits) do
	press(0.6)
	local on = stickInUse("Movement").axisY == "PStickY" and runThreshold() == "0"
	exit[2]()
	check(on and stickInUse("Movement").axisY == "LStickY" and pad.addonLayout == nil and temp.GamePadRunThreshold == nil
		and temp.GamePadTankTurnSpeed == nil, "the layout and the run threshold end on " .. exit[1])
	slash("on"); stopAll()
end
check(saved.GamePadRunThreshold == "0.5", "saved run threshold never touched")
-- The thumb that clicks the left stick to start steering pushes it too: the left stick aims the
-- camera only once it's been let go of; until then the camera keeps its up/down on the right stick.
stickState.Left = { x = 0.01, y = 1, len = 1 }
world.keysDown.PADLSTICK = true; ToggleAutoRun(); advance(0.6)
check(sticks() == "LStickX/PStickY RStickX/RStickY" and tank() == "1", "left stick still pushed: it steers, but doesn't aim yet")
world.keysDown.PADLSTICK = false; advance(0.5)
check(sticks() == "LStickX/PStickY RStickX/RStickY", "...click let go, stick still pushed: still not")
stickState.Left = { x = 0, y = 0, len = 0 }
advance(0.1)
check(sticks() == "LStickX/PStickY RStickX/LStickY", "stick at rest: now it aims the camera")
check(stickInUse("Look").axisX == "GStickX" and stickInUse("Look").axisY == "GStickY",
	"the Look stick stays the gyro's (it only peeks and springs back: the orbit stick just swings left/right)")
stickState.Left = { x = 0, y = 1, len = 1 }
advance(0.5)
check(sticks() == "LStickX/PStickY RStickX/LStickY", "pushed again later: it aims, as it should")
stopAll()
stickState.Left = { x = 0, y = 1, len = 1 }
world.keysDown.PADLSTICK = true; ToggleAutoRun(); advance(0.6)
check(sticks() == "LStickX/PStickY RStickX/RStickY", "the next steer waits for the stick again")
world.keysDown.PADLSTICK = false
stickState.Left = { x = 0, y = 0, len = 0 }
advance(0.1)
stopAll()
slash("stick 1")
stickState.Left = { x = 0, y = 1, len = 1 }
press(0.6)
check(sticks() == "RStickX/PStickY LStickX/RStickY", "right stick steering: the left stick's push changes nothing")
stopAll()
stickState.Left = { x = 0, y = 0, len = 0 }
slash("stick 2")
-- Steering with the camera stick, mirrored: it tank-turns with its up/down taken away, and the left
-- stick looks around.
slash("stick 1")
nMessages = #messages
press(0.6)
check(sticks() == "RStickX/PStickY LStickX/RStickY",
	"camera stick steering: it turns (movement X) and aims (camera Y); the left stick swings the camera (camera X)")
check(stickInUse("Movement").deadzone == 0.25 and stickInUse("Camera").deadzoneY == 0.2 and stickInUse("Cursor").axisX == "RStickX",
	"each stick keeps its own deadzones; the cursor stays")
check(tank() == "1" and runThreshold() == "0" and temp.GamePadTurnWithCamera == "0" and temp.GamePadCameraYawSpeed == nil,
	"camera stick steering: tank turning, not through the camera")
check(C_CVar.GetCVar("GamepadCameraFollowOnStick") == "0", "...Follow Camera held off, so the left stick's orbit holds")
check(messages[#messages] == "Autorun steering on" and #messages == nMessages + 1, "camera stick steering message")
slash("status")
check(lastPrint():find("layout=right", 1, true), "status shows the camera stick's layout")
slash("turnspeed 3")
check(tank() == "3" and temp.GamePadCameraYawSpeed == nil, "turn speed: the same tank speed as the left stick")
slash("turnspeed 1")
startCast(); advance(0.2)
check(temp.GamePadTurnWithCamera == "0" and sticks() == "RStickX/PStickY LStickX/RStickY", "a cast mid-steer changes nothing")
endCast()
check(temp.GamePadTurnWithCamera == "0", "...after it too")
stopAll()
check(sticks() == "LStickX/LStickY RStickX/RStickY" and pad.addonLayout == nil and temp.GamePadTankTurnSpeed == nil and temp.GamePadRunThreshold == nil,
	"stopping puts the sticks back")
for _, exit in ipairs(exits) do
	press(0.6)
	local on = sticks() == "RStickX/PStickY LStickX/RStickY"
	exit[2]()
	check(on and sticks() == "LStickX/LStickY RStickX/RStickY" and pad.addonLayout == nil and temp.GamePadTankTurnSpeed == nil,
		"camera stick steering ends on " .. exit[1])
	slash("on"); stopAll()
end
-- While one of Blizzard's menus reads the camera stick (the radial menu, a flyout, a panel scrolling
-- with the right stick), the game lets nothing else move the camera: the layout leaves the camera
-- stick to the menu, the run goes on, and only autorun can end it.
press(0.6)
axisListener.right.func = radial; advance(0.1)
check(sticks() == "PStickX/PStickY RStickX/RStickY" and pad.addonLayout ~= nil and autorun and tank() == "1",
	"radial menu up mid-steer, right stick steering: the right stick picks, the left stick does nothing, the run goes straight on")
slash("status")
check(lastPrint():find("steering=true, uiSticks=camera,", 1, true) and lastPrint():find("layout=right", 1, true), "status shows it: " .. lastPrint())
axisListener.right.func = nil; advance(0.1)
check(sticks() == "RStickX/PStickY LStickX/RStickY" and tank() == "1", "...closed: steering and orbiting again")
axisListener.right.func = hudZoom; advance(0.1)
check(sticks() == "RStickX/PStickY LStickX/RStickY", "holding a crossbar trigger (its camera zoom) doesn't count")
axisListener.right.func = nil
axisListener.left.func = radial; advance(0.1)
check(pad.addonLayout == nil and eff() == "2", "something reading the movement stick: the layout out, steering the default way")
axisListener.left.func = nil; advance(0.1)
check(pad.addonLayout ~= nil, "...done: the layout back")
slash("stick 2")
axisListener.right.func = radial; advance(0.1)
check(sticks() == "LStickX/PStickY RStickX/RStickY" and tank() == "1" and eff() == "0",
	"left stick steering: the left stick steers on, the right stick picks, nothing but autorun ends the run")
axisListener.right.func = nil; advance(0.1)
check(sticks() == "LStickX/PStickY RStickX/LStickY", "...closed: aiming again")
slash("stick 1")
stopAll()
axisListener.right.func = radial
local setsBefore = pad.sets
press(0.6)
check(sticks() == "PStickX/PStickY RStickX/RStickY" and pad.sets == setsBefore + 1, "steering started with the radial up: the menu's layout goes in at once")
axisListener.right.func = nil; advance(0.1)
check(sticks() == "RStickX/PStickY LStickX/RStickY", "...and the steering one once it closes")
stopAll()
local before = pad.sets + pad.deletes + pad.applies
axisListener.right.func = radial; advance(0.5); axisListener.right.func = nil; advance(0.5)
check(pad.sets + pad.deletes + pad.applies == before and not steerWatcher.shown, "not steering: the radial changes nothing, nothing watches")
-- Blizzard's listener unreadable (forbidden one day, say): the layout goes in as if nothing read the sticks.
local realListener = inputBindingAxisListener
inputBindingAxisListener = setmetatable({}, { __index = function() error("Attempt to access forbidden object") end })
press(0.6)
check(pad.addonLayout ~= nil and tank() == "1", "listener unreadable: steering starts anyway")
stopAll()
inputBindingAxisListener = realListener
-- Switching the scheme mid-steer: the layout comes out (or goes in) at once, and steering goes on.
press(0.6)
slash("scheme 1")
check(pad.addonLayout == nil and eff() == "2" and temp.GamePadTankTurnSpeed == nil, "scheme default mid-steer: the layout out, the camera stick steers the default way")
slash("scheme 2")
check(sticks() == "RStickX/PStickY LStickX/RStickY" and tank() == "1", "scheme alternative mid-steer: the layout in")
stopAll()
-- In combat the game refuses layout changes, so none are asked: the camera stick steers as in 1.4.
combat = true
slash("systemtext 0"); printed = {}
press(0.6)
check(sticks() == "LStickX/LStickY RStickX/RStickY" and eff() == "2" and temp.GamePadTankTurnSpeed == nil and pad.blocked == 0,
	"in combat: no layout asked for, the camera stick steers as it used to")
check(#printed == 0, "...quietly, with Display System Text off")
stopAll()
slash("systemtext 1"); printed = {}
press(0.6)
check(table.concat(printed, " | "):find("In combat, reverting to default controller layout.", 1, true), "...with it on, it says so")
stopAll()
printed = {}
press(0.6)
check(#printed == 0, "...once a session")
stopAll()
combat = false
flags.GamePadTankTurnSpeed = nil; relogin()
press(0.6)
check(pad.addonLayout == nil and eff() == "2", "no tank-turn setting: no layout, the camera stick steers as it used to")
stopAll()
flags.GamePadTankTurnSpeed = {}; relogin()
slash("stick 2")
-- The game closed mid-steer: the saved layout loads again, and the next login undoes it.
press(0.6)
local leftover = deepCopy(pad.addonLayout)
stopAll()
pad.addonLayout, pad.inUse = leftover, deepCopy(leftover)
relogin()
check(stickInUse("Movement").axisY == "LStickY" and pad.addonLayout == nil and (printed[1] or ""):find("layout back"),
	"login after a crash mid-steer: the leftover layout is undone")
local oldSwap = deepCopy(DEFAULT_LAYOUT)
oldSwap.comment = "AutoRunSteer: movement and camera sticks swapped while steering with the left stick"
for _, c in ipairs(oldSwap.stickConfigs) do
	if c.stick == "Movement" then c.axisX, c.axisY = "RStickX", "RStickY" elseif c.stick == "Camera" then c.axisX, c.axisY = "LStickX", "LStickY" end
end
pad.addonLayout, pad.inUse = oldSwap, deepCopy(oldSwap)
relogin()
check(stickInUse("Movement").axisX == "LStickX" and pad.addonLayout == nil, "a leftover from the stick-swap test build is undone too")
-- A player's own layout (not marked as the addon's) is theirs.
pad.userLayout = deepCopy(DEFAULT_LAYOUT)
for _, c in ipairs(pad.userLayout.stickConfigs) do
	if c.stick == "Movement" then c.deadzoneY = 0.3 end
end
layoutApi.ApplyConfigs()
relogin()
check(#printed == 0 and stickInUse("Movement").deadzoneY == 0.3, "a player's own layout is left alone at login")
press(0.6)
check(stickInUse("Movement").axisY == "PStickY" and stickInUse("Movement").deadzoneY == 0.3, "steering takes their up/down away too, keeping their deadzone")
stopAll()
check(stickInUse("Movement").axisY == "LStickY" and stickInUse("Movement").deadzoneY == 0.3 and pad.addonLayout == nil, "...and puts their own layout back")
pad.userLayout = nil; layoutApi.ApplyConfigs()
-- Deleting the saved layout doesn't take: the game's own layout is set instead.
pad.keepOnDelete = true
press(0.6); stopAll()
check(stickInUse("Movement").axisY == "LStickY" and pad.addonLayout and pad.addonLayout.comment == nil, "delete didn't take: the game's own layout goes back")
pad.keepOnDelete = false; layoutApi.DeleteConfig({}); layoutApi.ApplyConfigs()
-- In combat: tank turning with the up/down left on this time, the layout after.
combat = true
press(0.6)
check(stickInUse("Movement").axisY == "LStickY" and pad.addonLayout == nil and tank() == "1" and runThreshold() == "0"
	and temp.GamePadTurnWithCamera == "0" and pad.blocked == 0, "in combat: still tank-turning, with the up/down left, nothing blocked")
local sets = pad.sets
slash("turnspeed 2")
check(pad.sets == sets and tank() == "2", "no layout asked for while combat lasts")
slash("turnspeed 1")
stopAll()
combat = false
press(0.6)
check(stickInUse("Movement").axisY == "PStickY", "after combat: the layout goes in again")
-- Combat starting mid-steer: the layout comes out just before the lockdown (still allowed in the
-- event), and goes back in once it's over.
broadcast("PLAYER_REGEN_DISABLED"); combat = true
check(pad.addonLayout == nil and stickInUse("Movement").axisY == "LStickY" and tank() == "1" and pad.blocked == 0,
	"combat starts mid-steer: the layout comes out, tank turning goes on")
StopAutoRun()
check(pad.blocked == 0 and temp.GamePadTankTurnSpeed == nil, "stopping in combat: nothing asked of the layout")
press(0.6)
check(pad.blocked == 0 and pad.addonLayout == nil and tank() == "1", "steering again in combat: no layout, nothing blocked")
combat = false; broadcast("PLAYER_REGEN_ENABLED")
check(stickInUse("Movement").axisY == "PStickY" and pad.addonLayout and pad.blocked == 0, "combat over mid-steer: the layout goes back in")
stopAll()
broadcast("PLAYER_REGEN_DISABLED"); combat = true
fire("PLAYER_LOGOUT") -- (a /reload in combat)
check(pad.blocked == 0, "a /reload in combat: nothing blocked")
combat = false; broadcast("PLAYER_REGEN_ENABLED")
-- A leftover found at a login in combat is undone once combat ends.
press(0.6)
local leftoverInCombat = deepCopy(pad.addonLayout)
stopAll()
pad.addonLayout, pad.inUse = leftoverInCombat, deepCopy(leftoverInCombat)
combat = true; relogin()
check(pad.addonLayout ~= nil and pad.blocked == 0, "login in combat with a leftover: left alone for now")
combat = false; broadcast("PLAYER_REGEN_ENABLED")
check(pad.addonLayout == nil and stickInUse("Movement").axisY == "LStickY", "...undone once combat ends")
-- Anything blocked is reported once a session at most.
slash("systemtext 0"); printed = {}
fire("ADDON_ACTION_BLOCKED", "AutoRunSteer", "UNKNOWN()")
check(#printed == 0, "a blocked action with Display System Text off: quiet")
slash("systemtext 1"); printed = {}
fire("ADDON_ACTION_BLOCKED", "AutoRunSteer", "UNKNOWN()"); fire("ADDON_ACTION_BLOCKED", "AutoRunSteer", "UNKNOWN()")
check(#printed == 1 and printed[1]:find("blocked UNKNOWN()", 1, true), "...with it on, reported once a session at most")
-- The game keeps the layout but not the new up/down axis: treated as refused, and nothing left saved.
pad.rejectAxisY = true
printed = {}
press(0.6)
check(pad.addonLayout == nil and stickInUse("Movement").axisY == "LStickY" and tank() == "1"
	and table.concat(printed, " | "):find("wouldn't change the controller layout", 1, true), "up/down axis not kept: tank turning without the layout, says so")
local setsAfterRefusal = pad.sets
slash("turnspeed 2"); slash("turnspeed 1")
check(pad.sets == setsAfterRefusal and tank() == "1", "...and isn't asked for again this steer")
stopAll()
pad.rejectAxisY = false
-- With "Display System Text" off, AutoRunSteer keeps its own messages to itself; chat commands still answer.
slash("systemtext 0")
check(AutoRunSteerDB.systemText == false and lastPrint():find("system text off", 1, true), "systemtext off: " .. lastPrint())
pad.rejectAxisY = true
printed = {}
press(0.6)
check(pad.addonLayout == nil and tank() == "1" and #printed == 0, "...the layout refused: steering the default way, quietly")
stopAll()
pad.rejectAxisY = false
pad.addonLayout, pad.inUse = deepCopy(leftover), deepCopy(leftover)
relogin()
check(pad.addonLayout == nil and #printed == 0, "...a leftover layout put back without a word")
flags.GamePadTankTurnSpeed = nil; relogin()
check(#printed == 0, "...nothing said at login about what this client can't do")
slash("stick 2")
check(lastPrint():find("the left stick can't steer", 1, true), "...but the command says why")
slash("status")
check(lastPrint():find("systemText=false", 1, true), "...and status answers: " .. lastPrint())
flags.GamePadTankTurnSpeed = {}; relogin()
slash("systemtext")
check(AutoRunSteerDB.systemText == true and lastPrint():find("system text on", 1, true), "a bare systemtext flips it back on")
-- Only Blizzard's UI may (forbidden): it stops trying.
pad.refuse = "forbidden"
press(0.6)
check(tank() == "1" and stickInUse("Movement").axisY == "LStickY", "layout forbidden: tank turning without it")
stopAll(); sets = pad.sets
press(0.6)
check(pad.sets == sets and tank() == "1", "forbidden: doesn't try again")
stopAll()
slash("status")
check(lastPrint():find("canChangeLayout=false", 1, true), "status shows it can't change the layout")
pad.refuse = nil
relogin()
setLayoutApi(true); relogin()
-- Without tank turning the left stick can't steer, layout or not.
flags.GamePadTankTurnSpeed = nil; relogin(); panel:OnRefresh()
check((printed[1] or ""):find("the left stick can't steer", 1, true) and not ns.CanSteerWithLeftStick() and panel.StickNote:GetText():find("isn't available"),
	"layout API without tank turning: the left stick can't steer")
nMessages = #messages
press(0.6)
check(pad.addonLayout == nil and eff() == "2" and messages[#messages] == "Autorun steering on" and #messages == nMessages + 1,
	"...the camera stick steers, and no layout")
stopAll()
slash("scheme 1"); slash("ignoreforward 1")
press(0.6)
check(pad.addonLayout == nil and eff() == "2",
	"...nor Ignore Left Stick Forward's with the Default scheme and left stick only (the camera stick steers)")
stopAll()
slash("ignoreforward 2")
press(0.6)
check(axisInUse("LStickY") and axisInUse("LStickY").shift == 1 and eff() == "2", "...with both sticks: forward ignored")
stopAll()
slash("ignoreforward 0"); slash("scheme 2")
flags.GamePadTankTurnSpeed = {}
-- A client without the run threshold setting: tank turning and the layout still work.
flags.GamePadRunThreshold = nil; relogin()
press(0.6)
check(tank() == "1" and temp.GamePadRunThreshold == nil and stickInUse("Movement").axisY == "PStickY", "no run threshold setting: the rest still works")
stopAll()
flags.GamePadRunThreshold = {}; relogin()
-- Without the controller layout (here: no layout API), the Alternative scheme steers the default way, and says so.
slash("stick 1")
setLayoutApi(false); relogin()
check(table.concat(printed, " | "):find("alternative control scheme steers the default way", 1, true), "Alternative without the layout API: login says so")
press(0.6)
check(eff() == "2" and pad.addonLayout == nil and temp.GamePadTankTurnSpeed == nil, "...and the camera stick steers the default way")
stopAll()
slash("scheme 1")
printed = {}
slash("scheme 2")
check(lastPrint():find("control scheme - Alternative: not available", 1, true), "picking it then says it's not available")
slash("scheme 1")
-- Ignore Left Stick Forward needs the layout too: without it, steering doesn't try one, and says nothing.
slash("ignoreforward 2")
printed = {}
press(0.6)
check(pad.addonLayout == nil and eff() == "2" and #printed == 0, "no layout API: Ignore Left Stick Forward isn't tried, nothing said")
stopAll()
slash("ignoreforward 0")

-- The introduction ------------------------------------------------------------------------------
setLayoutApi(true); relogin()
stopAll()
AutoRunSteerDB.introSeen = nil
AutoRunSteerDB.leftStick = nil
broadcast("PLAYER_ENTERING_WORLD", false, true)
advance(4)
check(AutoRunSteerIntro == nil, "a /reload doesn't show the introduction")
broadcast("PLAYER_ENTERING_WORLD", true, false)
advance(2.9)
check(AutoRunSteerIntro == nil, "logging in: not yet")
advance(0.2)
local intro = AutoRunSteerIntro
check(intro and intro:IsShown() and intro.strata == "DIALOG" and intro.title == "AutoRunSteer", "logging in: the introduction shows after 3 seconds")
check(focused(intro) and focus.shows == 1, "it joins the controller UI as a popup")
check(navJumps[intro.StickControl] and navJumps[intro.StickControl].DOWN == intro.SchemeControl and navJumps[intro.SchemeControl].DOWN == intro.Done
	and navJumps[intro.Done].UP == intro.SchemeControl and navJumps[intro.SchemeControl].UP == intro.StickControl,
	"D-pad: down the steering stick and control scheme dropdowns to Done, and back up")
check(#navTargets == 2 and navTargets[1].frame == intro and navTargets[1].button == intro.StickControl and navTargets[2].button == nil,
	"the D-pad cursor goes to the steering stick dropdown, the target cleared again")
check(intro.StickDropdown.text == "Right stick" and #intro.StickDropdown.radios == 2 and intro.StickDropdown.radios[2].text == "Left stick",
	"the steering stick dropdown, as in Options, showing the right stick")
check(intro.Sticks:GetText() == "Steer with right stick: you turn with the camera.", "it says what the steering stick does")
local function says(text)
	for _, fs in ipairs(intro.fontStrings) do if fs:GetText() == text then return true end end
	return false
end
check(intro.SchemeDropdown.text == "Default" and #intro.SchemeDropdown.radios == 2 and intro.SchemeDropdown.radios[2].text == "Alternative",
	"the control scheme dropdown, as in Options, showing Default")
check(intro.DefaultLine:GetText() == "Default: pressing left stick forward / back or clicking it disengages autorun."
	and intro.AlternativeLine:GetText() == "Alternative: pressing left stick down disengages autorun, left stick orbits the camera."
	and intro.DefaultLine.font == "GameFontHighlightSmall" and intro.AlternativeLine.font == "GameFontDisableSmall",
	"under it, what each scheme does (how to leave steering mode), the one in use bright")
check(says("You can change these in Options > AddOns > AutoRunSteer."), "it says where to change them")
check(intro.Hold:GetText():find("0.5 seconds", 1, true), "it gives the hold time")
check(intro.Done.point[1] == "BOTTOM" and intro.Done.point[2] == 0, "Done sits on its own row, centred at the bottom")
check(intro.StickControl:OnSmartNavClick() and AutoRunSteerDB.leftStick == true and intro.StickDropdown.text == "Left stick"
	and intro.Sticks:GetText() == "Steer with left stick. Orbit camera with right stick.", "A on the dropdown picks the left stick, and the line follows")
check(panel.StickDropdown.text == "Left stick", "...and the options page shows it")
check(intro.AlternativeLine:GetText():find("right stick orbits the camera", 1, true), "the alternative line follows the stick too")
intro.StickDropdown:OpenMenu()
check(AutoRunSteerDB.leftStick == false and not intro.StickDropdown.menuOpen, "a click picks the other stick without opening a menu")
slash("stick 2")
check(intro.StickDropdown.text == "Left stick" and intro.Sticks:GetText():find("Steer with left stick", 1, true), "a change elsewhere shows in the window")
slash("stick 1")
check(intro.SchemeControl:OnSmartNavClick() and AutoRunSteerDB.scheme == "alternative" and intro.SchemeDropdown.text == "Alternative"
	and intro.AlternativeLine.font == "GameFontHighlightSmall" and intro.DefaultLine.font == "GameFontDisableSmall"
	and intro.Sticks:GetText() == "Steer with right stick. Orbit camera with left stick.",
	"A on it picks Alternative: its line bright, and the stick line follows")
check(panel.SchemeDropdown.text == "Alternative", "...and the options page shows it")
intro.SchemeDropdown:OpenMenu()
check(AutoRunSteerDB.scheme == "default" and not intro.SchemeDropdown.menuOpen and intro.DefaultLine.font == "GameFontHighlightSmall",
	"a click picks the other scheme without opening a menu")
intro.Done:Click()
check(not intro:IsShown() and AutoRunSteerDB.introSeen == 2 and not focused(intro) and focus.hides == 1,
	"Done closes it, leaves the controller UI, and it counts as seen (this revision: 2)")
broadcast("PLAYER_ENTERING_WORLD", true, false)
advance(4)
check(not intro:IsShown(), "seen: the next login doesn't show it")
-- A 1.5 player closed the old introduction (saved as true): this one, with the control scheme, shows
-- once at the next login.
AutoRunSteerDB.introSeen = true
broadcast("PLAYER_ENTERING_WORLD", false, true)
advance(4)
check(not intro:IsShown(), "seen in 1.5: a /reload doesn't show the new one")
broadcast("PLAYER_ENTERING_WORLD", true, false)
advance(4)
check(intro:IsShown(), "...the next login does")
intro.Done:Click()
check(AutoRunSteerDB.introSeen == 2, "...closed: this revision seen")
broadcast("PLAYER_ENTERING_WORLD", true, false)
advance(4)
check(not intro:IsShown(), "...and not again")
-- From the options page.
panel.IntroButton:Click()
check(intro:IsShown() and focused(intro), "the options page's button shows it again")
intro:Hide() -- B: the controller UI closes the popup
check(not focused(intro) and AutoRunSteerDB.introSeen == 2, "B closes it")
slash("intro")
check(intro:IsShown(), "/autorunsteer intro shows it")
intro.Close:Click()
check(not intro:IsShown() and not focused(intro), "the X closes it")
-- Combat closes it without counting as seen, and it comes back after.
AutoRunSteerDB.introSeen = nil
ns.ShowIntro()
broadcast("PLAYER_REGEN_DISABLED")
combat = true
check(not intro:IsShown() and not focused(intro) and AutoRunSteerDB.introSeen == nil, "combat closes it (not seen)")
check(ns.ShowIntro() == false and not intro:IsShown(), "it won't open in combat")
printed = {}
slash("intro")
check(lastPrint():find("once combat ends", 1, true), "/autorunsteer intro in combat says when")
combat = false
broadcast("PLAYER_REGEN_ENABLED")
check(intro:IsShown() and focused(intro), "combat over: it's back")
-- The whole UI hidden (Alt+Z) isn't closing it by hand.
UIParent.shown = false
intro:Hide()
check(AutoRunSteerDB.introSeen == nil and not focused(intro), "hidden with the whole UI: not seen")
UIParent.shown = true
intro:Show()
check(focused(intro), "...and back with it")
intro.Done:Click()
-- A focus manager refusing the hide (combat just started) is retried after combat.
ns.ShowIntro()
combat = true
intro:Hide()
check(focused(intro), "hide refused in combat: still listed")
combat = false
broadcast("PLAYER_REGEN_ENABLED")
check(not focused(intro), "...taken off after combat")
-- Without the controller UI, it doesn't join it.
interfaceStyle = 0
local shows = focus.shows
ns.ShowIntro()
check(intro:IsShown() and focus.shows == shows and not focused(intro), "mouse and keyboard: shown, not part of the controller UI")
intro:Hide()
interfaceStyle = 1
-- The left stick not available here: its button off, and a note.
flags.GamePadTankTurnSpeed = nil; relogin()
ns.ShowIntro()
slash("stick 2")
check(intro.LeftNote:GetText():find("isn't available", 1, true) and intro.Sticks:GetText():find("Steer with right stick", 1, true),
	"no left stick: a note, and the line says the right stick steers")
intro:Hide()
flags.GamePadTankTurnSpeed = {}; relogin()
ns.ShowIntro()
check(intro.LeftNote:GetText() == "" and intro.Sticks:GetText():find("Steer with left stick", 1, true), "left stick available again")
slash("stick 1")
intro:Hide()
panel:OnDefault()
check(AutoRunSteerDB.introSeen == 2, "Defaults don't bring the introduction back")
setLayoutApi(false); relogin()

check(pad.blocked == 0, "nothing the addon asked of the game was blocked, all suite long")
io.write(failures == 0 and "ALL PASSED\n" or (failures .. " FAILURE(S)\n"))
os.exit(failures == 0 and 0 or 1)
