-- Layout: the controller layout for steering. While steering, the steering stick (the movement
-- stick's own, or the camera stick's) turns the character with left/right and aims the camera with
-- up/down, the other stick swings the camera around, and nothing moves you forward or back. An
-- addon's layout is saved (WTF\GamePadConfig_AddOns.json) and loaded on top of the game's, so the
-- game closing mid-steer would leave the steering layout in: its comment marks it as this addon's,
-- to undo at the next login. This file prints nothing; AutoRunSteer.lua says what happened.
local _, ns = ...;

local ALL_DEVICES = {}; -- the layout's config ID: no vendor or product, so every controller
local SIGNATURE = "AutoRunSteer: sticks set for steering, undone when the steering ends";
-- While steering, the movement stick's up/down reads the touchpad's axis, which a controller
-- without a touchpad never moves (and one with a touchpad only while it's touched): no stick moves
-- you forward or back, so the run only ends with autorun again.
local NO_AXIS = "PStickY";
-- The game's own layout for every controller (as WTF\GamePadConfig_Default.json lists it, game
-- version 1.60.1). GetConfig only gives layouts saved in files, so unless the player has one this is
-- the layout in use. The steering layout carries all of it, triggers included, in case it replaces
-- the game's.
local GAME_LAYOUT = {
	configID = {}, name = "All Devices", rawButtonMappings = {}, rawAxisMappings = {},
	axisConfigs = {
		{ axis = "LStickX", deadzone = 0.05 }, { axis = "LStickY", deadzone = 0.05 },
		{ axis = "RStickX", deadzone = 0.05 }, { axis = "RStickY", deadzone = 0.05 },
		{ axis = "GStickX", deadzone = 0.01 }, { axis = "GStickY", deadzone = 0.01 },
		{ axis = "LTrigger", deadzone = 0.12, buttonThreshold = 0.5, buttonPos = "PADLTRIGGER" },
		{ axis = "RTrigger", deadzone = 0.12, buttonThreshold = 0.5, buttonPos = "PADRTRIGGER" },
	},
	stickConfigs = {
		{ stick = "Left", axisX = "LStickX", axisY = "LStickY", deadzone = 0.25 },
		{ stick = "Right", axisX = "RStickX", axisY = "RStickY", deadzone = 0.25 },
		{ stick = "Gyro", axisX = "GStickX", axisY = "GStickY" },
		{ stick = "Pad", axisX = "PStickX", axisY = "PStickY" },
		{ stick = "Movement", axisX = "LStickX", axisY = "LStickY", deadzoneX = 0.05, deadzoneY = 0.05, deadzone = 0.25 },
		{ stick = "Camera", axisX = "RStickX", axisY = "RStickY", deadzoneX = 0.05, deadzoneY = 0.2, deadzone = 0.25 },
		{ stick = "Look", axisX = "GStickX", axisY = "GStickY" },
		{ stick = "Cursor", axisX = "RStickX", axisY = "RStickY" },
	},
};

local current = nil; -- the stick ("left" or "right") the steering layout in use is for
local currentAim = nil; -- whether it aims the camera with that stick yet
local original = nil; -- the saved layout from before the steering one

local function CopyTable(source)
	local copy = {};
	for key, value in pairs(source) do
		copy[key] = type(value) == "table" and CopyTable(value) or value;
	end
	return copy;
end

-- The saved layout (the player's or this addon's) for every controller, or nil: the game's own
-- isn't given.
local function GetLayout()
	local ok, layout = pcall(C_GamePad.GetConfig, ALL_DEVICES);
	if ok and type(layout) == "table" and type(layout.stickConfigs) == "table" then
		return layout;
	end
end

local function FindStick(layout, stick)
	for _, config in ipairs(layout and layout.stickConfigs or {}) do
		if config.stick == stick then
			return config;
		end
	end
end

-- A copy of a layout for steering, marked as this addon's. The steering stick (the movement stick's
-- axes, or the camera stick's) turns you with left/right and, once `aim`, aims the camera with
-- up/down (before that the camera keeps its own up/down); the other stick's left/right swings the
-- camera around; nothing moves you forward or back. Each virtual stick keeps its own deadzones (the
-- camera's larger up/down one stops a slight wobble while turning from tilting the view).
local function SteeringLayout(layout, leftStick, aim)
	local copy = CopyTable(layout);
	local movement, camera = FindStick(copy, "Movement"), FindStick(copy, "Camera");
	local steerX, steerY, orbitX = camera.axisX, camera.axisY, movement.axisX;
	if leftStick then
		steerX, steerY, orbitX = movement.axisX, movement.axisY, camera.axisX;
	end
	movement.axisX, movement.axisY = steerX, NO_AXIS;
	camera.axisX = orbitX;
	if aim then
		camera.axisY = steerY;
	end
	copy.comment = SIGNATURE;
	return copy;
end

-- This addon's layout, from this version or an earlier one.
local function IsAddonLayout(layout)
	return layout ~= nil and type(layout.comment) == "string" and layout.comment:find("^AutoRunSteer:") ~= nil;
end

local function ApplyLayouts()
	pcall(C_GamePad.ApplyConfigs);
end

-- Back to the layout without this addon's: its saved layout is deleted. If the game kept it
-- anyway, the layout from before goes back (or the game's own).
local function RemoveLayout(before)
	pcall(C_GamePad.DeleteConfig, ALL_DEVICES);
	ApplyLayouts();
	if IsAddonLayout(GetLayout()) then
		pcall(C_GamePad.SetConfig, before or CopyTable(GAME_LAYOUT));
		ApplyLayouts();
	end
end

local Layout = {};

-- Whether this client has the functions and a layout with movement and camera sticks.
function Layout.CanChange()
	if not (C_GamePad and C_GamePad.GetConfig and C_GamePad.SetConfig and C_GamePad.DeleteConfig and C_GamePad.ApplyConfigs) then
		return false;
	end
	local layout = GetLayout() or GAME_LAYOUT;
	return FindStick(layout, "Movement") ~= nil and FindStick(layout, "Camera") ~= nil;
end

-- Puts the steering layout for a stick ("left" or "right") in, aiming the camera with it or not
-- yet, or takes it out (nil). False if the game refused it; the layout is out then. The game refuses
-- these calls in combat (and reports each one to the player), so in combat it isn't asked: false.
function Layout.Set(stick, aim)
	-- (No layout has no aim: nil, as currentAim is then, so asking for none again changes nothing.)
	if stick then
		aim = aim ~= false;
	else
		aim = nil;
	end
	if stick == current and aim == currentAim then
		return true;
	elseif InCombatLockdown() then
		return false;
	end
	if stick then
		-- (Switching sticks mid-steer starts from the layout from before steering, not the steering one.)
		local before = original;
		if not current then
			before = GetLayout();
		end
		local wanted = SteeringLayout(before or GAME_LAYOUT, stick == "left", aim);
		local ok = pcall(C_GamePad.SetConfig, wanted);
		ApplyLayouts();
		local now = GetLayout();
		local movement = FindStick(now, "Movement");
		if not (ok and IsAddonLayout(now) and movement and movement.axisY == NO_AXIS
			and movement.axisX == FindStick(wanted, "Movement").axisX) then
			RemoveLayout(before);
			current, currentAim, original = nil, nil, nil;
			return false;
		end
		original = before;
	else
		RemoveLayout(original);
		original = nil;
	end
	current, currentAim = stick, aim;
	return true;
end

-- The stick the steering layout in use is for, or nil.
function Layout.Current()
	return current;
end

-- The game closed while steering, so the saved steering layout loaded again: undoes it. True if
-- there was one.
function Layout.UndoLeftover()
	if not InCombatLockdown() and C_GamePad and C_GamePad.GetConfig and IsAddonLayout(GetLayout()) then
		RemoveLayout(nil);
		return true;
	end
	return false;
end

-- Whether a stick ("Left", "Right": the controller's own, not the layout's) is at rest. True if the
-- game won't say.
function Layout.IsStickAtRest(name)
	local ok, state = pcall(C_GamePad.GetDeviceMappedState, C_GamePad.GetActiveDeviceID and C_GamePad.GetActiveDeviceID());
	if not ok or type(state) ~= "table" or type(state.sticks) ~= "table" then
		return true;
	end
	for i, stick in ipairs(state.sticks) do
		local named, stickName = pcall(C_GamePad.StickIndexToConfigName, i - 1); -- (0-based)
		if named and stickName == name then
			return (stick.len or math.sqrt((stick.x or 0) ^ 2 + (stick.y or 0) ^ 2)) < 0.1;
		end
	end
	return true;
end

ns.Layout = Layout;
