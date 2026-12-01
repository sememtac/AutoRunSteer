-- AutoRunSteer
-- The gamepad "Turn Player with Camera" setting doesn't treat autorun as moving, so the camera
-- stick can't steer an autorun. Keep holding the autorun button for a moment after starting
-- autorun to steer until the autorun ends; a quick tap is a plain autorun. While steering, the
-- steering stick (the camera stick, or the left stick if picked) turns the character like a tank
-- (the game's tank-turn setting) and aims the camera up and down, and the other stick swings the
-- camera around: the controller layout (Layout.lua) puts the sticks that way. Neither stick moves
-- you, so only autorun again ends the run. If the game won't take the layout, the camera stick
-- steers through "Turn Player with Camera" (held at "always") and the left stick tank-turns, as in
-- 1.4. The temp values and the layout never touch the saved settings.

local ADDON_NAME, ns = ...;
local Layout = ns.Layout;

local TURN_WITH_CAMERA_CVAR = "GamePadTurnWithCamera";
local ALWAYS_TURN_WITH_CAMERA = "2";
-- "If non-zero, character turns like a tank from GamePad movement." Its scale isn't documented.
local TANK_TURN_CVAR = "GamePadTankTurnSpeed";
local MIN_TANK_TURN_SPEED, MAX_TANK_TURN_SPEED = 0.1, 20;
-- The stick push (0-1) below which the character walks: 0 while tank turning, so turning never
-- slows the run.
local RUN_THRESHOLD_CVAR = "GamePadRunThreshold";
local ALWAYS_RUN = "0";
-- Without the steering layout the camera stick steers through the camera, at the game's camera
-- turn speed: then that is set to the turn speed, kept within the range the game's own option
-- allows. Until a turn speed is picked, it stays the game's.
local CAMERA_SPEED_CVAR = "GamePadCameraYawSpeed";
local MIN_CAMERA_SPEED, MAX_CAMERA_SPEED = 0.5, 5;
local TEMP_CVARS = { TURN_WITH_CAMERA_CVAR, TANK_TURN_CVAR, RUN_THRESHOLD_CVAR, CAMERA_SPEED_CVAR };
local LEFT_STICK_UNAVAILABLE = "can't override " .. TANK_TURN_CVAR
	.. " on this client, so the left stick can't steer; the camera stick steers instead.";
local MIN_HOLD_TIME, MAX_HOLD_TIME = 0.2, 2;
-- The saved settings and their values when unset.
local DEFAULTS = { enabled = true, holdTime = 0.5, leftStick = false, tankTurnSpeed = 1 };
local RUMBLE_INTENSITY, RUMBLE_TIME = 0.5, 0.15;
-- A press that started moving this soon after an autorun hook belongs to that hook.
local HOOK_TO_MOVE_WINDOW = 0.3;

local AUTORUN_BINDINGS = { "TOGGLEAUTORUN", "STARTAUTORUN" };
local PAD_KEYS = {
	"PADLSTICK", "PADRSTICK", "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PAD6",
	"PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT", "PADLSHOULDER", "PADRSHOULDER", "PADLTRIGGER", "PADRTRIGGER",
	"PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4", "PADFORWARD", "PADBACK", "PADSYSTEM", "PADSOCIAL",
};

local isSteering = false;
local overrides = {}; -- CVar name -> the temp value set on it
-- What this client lets the addon change (found at login).
local canTurnWithCamera, canTankTurn, canRunAlways, canSetCameraSpeed, canChangeLayout = false, false, false, false, false;
local layoutRefused = false; -- the game refused this steer's layout
local stickLetGo = false; -- the steering stick has been at rest since this steer began
-- The game refuses controller layout changes in combat: combat starting takes the steering layout
-- out (just before its lockdown), so a run in combat steers as in 1.4; combat ending puts it back.
local inCombat = false;
local combatNoted, blockedNoted = false, false; -- (said once a session)

local holdKeys = nil;
local holdElapsed = 0;
local lastHookTime = -math.huge;

local function Print(text)
	print("|cff33ff99AutoRunSteer|r: " .. text);
end

-- SetTempCVar refuses a setting that doesn't exist, is secure or is read-only. (pcall: a client
-- without the setting may raise an error rather than return nothing.)
local function CanTempOverride(name)
	local ok, value, _, _, _, _, isSecure, isReadOnly = pcall(C_CVar.GetCVarInfo, name);
	return ok and value ~= nil and not isSecure and not isReadOnly and C_CVar.SetTempCVar ~= nil;
end

-- (Not `saved or default`: that would turn a saved false back into the default.)
local function Setting(key)
	local value = AutoRunSteerDB and AutoRunSteerDB[key];
	if value == nil then
		return DEFAULTS[key];
	end
	return value;
end

-- The left stick steers by tank turning, so it needs the tank-turn setting; otherwise the camera
-- stick still does.
local function CanSteerWithLeftStick()
	return canTankTurn;
end

local function SteersWithLeftStick()
	return Setting("leftStick") and CanSteerWithLeftStick();
end

-- Sets (a value) or removes (nil) a temp value, only when that changes it.
local function SetTempOverride(cvar, value)
	if value == overrides[cvar] then
		return;
	end
	if value then
		C_CVar.SetTempCVar(cvar, value);
	else
		C_CVar.RemoveTempCVar(cvar);
	end
	overrides[cvar] = value;
end

local function UpdateOverride()
	local enabled = Setting("enabled");
	local steering = enabled and isSteering;
	local leftStick = Setting("leftStick");
	-- Steering: the layout puts the sticks that way, the steering stick tank-turns, and turning
	-- never slows the run to a walk (the run threshold).
	local stick = (steering and canTankTurn and canChangeLayout and not layoutRefused and not inCombat)
		and (leftStick and "left" or "right") or nil;
	-- The left stick aims the camera only once it's been let go of: the thumb that clicked it to
	-- start steering often pushes it too, which would tilt the camera all the way.
	local aim = stick ~= "left" or stickLetGo;
	if not InCombatLockdown() and not Layout.Set(stick, aim) then
		layoutRefused = true;
		Print("the game wouldn't change the controller layout"
			.. (leftStick and ", so pushing the left stick up or down can end this run."
				or ", so the camera stick steers as it used to for this run."));
	end
	-- Without the layout, the left stick still tank-turns, and the camera stick steers through
	-- "Turn Player with Camera".
	local tankTurn = steering and canTankTurn and (Layout.Current() ~= nil or leftStick);
	local cameraSteering = steering and not tankTurn;
	SetTempOverride(TURN_WITH_CAMERA_CVAR, (canTurnWithCamera and cameraSteering) and ALWAYS_TURN_WITH_CAMERA or nil);
	-- A new speed while it's on is set straight away.
	SetTempOverride(TANK_TURN_CVAR, tankTurn and tostring(Setting("tankTurnSpeed")) or nil);
	SetTempOverride(RUN_THRESHOLD_CVAR, (tankTurn and canRunAlways) and ALWAYS_RUN or nil);
	-- Steering through the camera turns at the game's camera speed: the turn speed, once picked.
	local picked = AutoRunSteerDB and AutoRunSteerDB.tankTurnSpeed;
	SetTempOverride(CAMERA_SPEED_CVAR, (canTurnWithCamera and cameraSteering and picked and canSetCameraSpeed)
		and tostring(math.max(MIN_CAMERA_SPEED, math.min(MAX_CAMERA_SPEED, picked))) or nil);
end

-- Watches the left stick from the start of a steer until it's at rest, then lets it aim.
local letGoWatcher = CreateFrame("Frame");
letGoWatcher:Hide();
letGoWatcher:SetScript("OnUpdate", function(self)
	if not isSteering then
		self:Hide();
	elseif Layout.IsStickAtRest("Left") then
		self:Hide();
		stickLetGo = true;
		UpdateOverride();
	end
end);

local function SetSteering(steering)
	if steering and not isSteering then
		stickLetGo = false;
		letGoWatcher:Show();
	end
	isSteering = steering;
	if not steering then
		layoutRefused = false;
	end
	UpdateOverride();
end

-- Keys bound to autorun, from both forms of the lookup Blizzard's code uses.
local function GetAutorunKeys()
	local keys, seen = {}, {};
	for _, binding in ipairs(AUTORUN_BINDINGS) do
		for _, lookup in ipairs({ { GetBindingKey(binding) }, { GetBindingKey(binding, 1) } }) do
			for _, key in ipairs(lookup) do
				if not seen[key] then
					seen[key] = true;
					table.insert(keys, key);
				end
			end
		end
	end
	return keys;
end

local function GetKeysDown(keys)
	local down = {};
	for _, key in ipairs(keys) do
		if IsKeyDown(key) then
			table.insert(down, key);
		end
	end
	return down;
end

local function AnyKeyDown(keys)
	return #GetKeysDown(keys) > 0;
end

local function NoteCombat()
	if not combatNoted and canChangeLayout and canTankTurn then
		combatNoted = true;
		Print("in combat the game doesn't let addons change the controller layout, so you steer as in 1.4 "
			.. "until it ends.");
	end
end

local function StartSteering()
	if not Setting("enabled") then
		return;
	end
	SetSteering(true);
	if inCombat or InCombatLockdown() then
		NoteCombat();
	end
	if not overrides[TURN_WITH_CAMERA_CVAR] and not overrides[TANK_TURN_CVAR] then
		return;
	end
	local leftStick = Setting("leftStick") and overrides[TANK_TURN_CVAR] ~= nil;

	UIErrorsFrame:AddMessage(leftStick and "Autorun steering on (left stick)" or "Autorun steering on", 0.2, 1, 0.6);
	if C_GamePad and C_GamePad.SetVibration then
		C_GamePad.SetVibration("Low", RUMBLE_INTENSITY);
		C_Timer.After(RUMBLE_TIME, function() C_GamePad.StopVibration(); end);
	end
end

-- After an autorun press, watch the button: released early is a plain toggle, still held after
-- the hold time (and actually running, not a press that stopped autorun) turns steering on.
local holdWatcher = CreateFrame("Frame");
holdWatcher:Hide();
holdWatcher:SetScript("OnUpdate", function(self, elapsed)
	holdElapsed = holdElapsed + elapsed;
	if not AnyKeyDown(holdKeys) then
		self:Hide();
	elseif holdElapsed >= Setting("holdTime") then
		self:Hide();
		if IsPlayerMoving() then
			StartSteering();
		end
	end
end);

local function WatchForHold(keys)
	holdKeys = keys;
	holdElapsed = 0;
	holdWatcher:Show();
end

local function OnAutorunHook()
	lastHookTime = GetTime();
	local keys = GetKeysDown(GetAutorunKeys());
	-- If the bound-key lookup comes up empty, whatever pad button is held is the one that fired.
	if #keys == 0 then
		keys = GetKeysDown(PAD_KEYS);
	end
	if #keys > 0 then
		WatchForHold(keys);
	end
end

-- Autorun is started/stopped through these binding functions; post-hooks keep Blizzard's call secure.
hooksecurefunc("ToggleAutoRun", OnAutorunHook);
hooksecurefunc("StartAutoRun", OnAutorunHook);
hooksecurefunc("StopAutoRun", function() SetSteering(false); end);
-- Pressing forward or back cancels autorun.
for _, functionName in ipairs({ "MoveForwardStart", "MoveBackwardStart" }) do
	if _G[functionName] then
		hooksecurefunc(functionName, function() SetSteering(false); end);
	end
end

-- Fallback for an autorun that never went through the hooks above: movement starting while the
-- autorun button (or a left stick click) is held.
local function OnStartedMoving()
	local fromHook = (GetTime() - lastHookTime) <= HOOK_TO_MOVE_WINDOW;
	local candidates = GetAutorunKeys();
	table.insert(candidates, "PADLSTICK");
	local keys = GetKeysDown(candidates);
	if not fromHook and not holdWatcher:IsShown() and #keys > 0 then
		WatchForHold(keys);
	end
end

local frame = CreateFrame("Frame");
frame:RegisterEvent("ADDON_LOADED");
frame:RegisterEvent("PLAYER_LOGIN");
frame:RegisterEvent("PLAYER_ENTERING_WORLD");
frame:RegisterEvent("PLAYER_STARTED_MOVING");
frame:RegisterEvent("PLAYER_STOPPED_MOVING");
frame:RegisterEvent("PLAYER_LOGOUT");
frame:RegisterEvent("ADDON_ACTION_FORBIDDEN");
frame:RegisterEvent("ADDON_ACTION_BLOCKED");
frame:RegisterEvent("PLAYER_REGEN_DISABLED");
frame:RegisterEvent("PLAYER_REGEN_ENABLED");
frame:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		if ... == ADDON_NAME then
			AutoRunSteerDB = AutoRunSteerDB or { enabled = true };
			AutoRunSteerDB.castTurn, AutoRunSteerDB.debug = nil, nil; -- (turning while casting and debug output went in 1.5)
		end
	elseif event == "PLAYER_LOGIN" then
		inCombat = InCombatLockdown();
		canTurnWithCamera = CanTempOverride(TURN_WITH_CAMERA_CVAR);
		canTankTurn = CanTempOverride(TANK_TURN_CVAR);
		canRunAlways = CanTempOverride(RUN_THRESHOLD_CVAR);
		canSetCameraSpeed = CanTempOverride(CAMERA_SPEED_CVAR);
		if Layout.UndoLeftover() then
			Print("put your controller's layout back: the game closed while you were steering.");
		end
		canChangeLayout = Layout.CanChange();
		-- (The camera stick only steers through it when the layout can't be used.)
		if not canTurnWithCamera and not (canTankTurn and canChangeLayout) then
			Print("can't override " .. TURN_WITH_CAMERA_CVAR .. " on this client, so steering with the camera stick is unavailable.");
		end
		if Setting("leftStick") and not CanSteerWithLeftStick() then
			Print(LEFT_STICK_UNAVAILABLE);
		end
		if ns.RegisterOptions then
			ns.RegisterOptions();
		end
	elseif event == "PLAYER_STARTED_MOVING" then
		OnStartedMoving();
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- (Combat's lockdown starts just after this event: the layout can still come out now.)
		inCombat = true;
		if Layout.Current() then
			NoteCombat();
		end
		UpdateOverride();
	elseif event == "PLAYER_REGEN_ENABLED" then
		inCombat = false;
		UpdateOverride();
		-- (One left from a login or a /reload in combat.)
		if not Layout.Current() then
			Layout.UndoLeftover();
		end
	elseif event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
		local addon, action = ...;
		if addon == ADDON_NAME and not blockedNoted then
			blockedNoted = true;
			Print(("the game blocked %s%s."):format(tostring(action), event == "ADDON_ACTION_BLOCKED" and " in combat" or ""));
		end
		if addon == ADDON_NAME then
			-- Only Blizzard's UI may change the controller layout: stop trying.
			if event == "ADDON_ACTION_FORBIDDEN" and tostring(action):find("Config") then
				canChangeLayout = false;
			end
		end
	else
		-- Steering lasts until the character stops; loading screens and logout end it too.
		SetSteering(false);
		-- (The layout is saved to disk: make sure it's gone before the game closes.)
		if event == "PLAYER_LOGOUT" then
			Layout.Set(nil);
		end
	end
end);

-- A setting changed (the options page or /autorunsteer): it takes effect at once, and the options
-- page shows it.
local function SetOption(key, value)
	AutoRunSteerDB[key] = value;
	if key == "leftStick" and value and not CanSteerWithLeftStick() then
		Print(LEFT_STICK_UNAVAILABLE);
	end
	UpdateOverride();
	if ns.RefreshOptions then
		ns.RefreshOptions();
	end
	if ns.RefreshIntro then
		ns.RefreshIntro();
	end
end

-- Back to unset, so the defaults apply (and the camera stick keeps the game's turn speed).
local function ResetOptions()
	for key in pairs(DEFAULTS) do
		SetOption(key, nil);
	end
end

ns.Setting, ns.SetOption, ns.ResetOptions = Setting, SetOption, ResetOptions;
ns.CanSteerWithLeftStick = CanSteerWithLeftStick;

local function SteeringStickName()
	return SteersWithLeftStick() and "left stick" or "camera stick";
end

-- The value an on/off command asks for: "<word> on" or "<word> off", or the bare word flips it (the
-- addon's own on/off has no word). nil: it's another command.
local function ToggleValue(msg, word, key)
	local arg = msg == word and "" or (word == "" and msg) or msg:match("^" .. word .. "%s+(%a+)$");
	if arg == "" then
		return not Setting(key);
	elseif arg == "on" or arg == "off" then
		return arg == "on";
	end
end

local function PrintStatus()
	local cvars = {};
	for _, cvar in ipairs(TEMP_CVARS) do
		table.insert(cvars, cvar .. "=" .. tostring(C_CVar.GetCVar(cvar)));
	end
	Print(("enabled=%s, holdTime=%.1f, leftStick=%s, turnSpeed=%g, steering=%s, canChangeLayout=%s, layout=%s, %s, "
		.. "autorun keys=[%s]"):format(tostring(Setting("enabled")), Setting("holdTime"), tostring(Setting("leftStick")),
		Setting("tankTurnSpeed"), tostring(isSteering), tostring(canChangeLayout), tostring(Layout.Current()),
		table.concat(cvars, ", "), table.concat(GetAutorunKeys(), ",")));
end

SLASH_AUTORUNSTEER1 = "/autorunsteer";
SlashCmdList.AUTORUNSTEER = function(msg)
	msg = strtrim(msg or ""):lower();
	local holdArg = msg:match("^hold%s+([%d%.]+)$");
	local speedArg = msg:match("^turnspeed%s+([%d%.]+)$");
	local leftStick = ToggleValue(msg, "leftstick", "leftStick");
	local enabled = ToggleValue(msg, "", "enabled");
	if holdArg then
		local seconds = tonumber(holdArg);
		if not seconds or seconds < MIN_HOLD_TIME or seconds > MAX_HOLD_TIME then
			Print(("hold time must be between %.1f and %.1f seconds."):format(MIN_HOLD_TIME, MAX_HOLD_TIME));
			return;
		end
		SetOption("holdTime", seconds);
		Print(("hold the autorun button %.1f seconds to steer."):format(seconds));
	elseif speedArg then
		local speed = tonumber(speedArg);
		if not speed or speed < MIN_TANK_TURN_SPEED or speed > MAX_TANK_TURN_SPEED then
			Print(("turn speed must be between %g and %g."):format(MIN_TANK_TURN_SPEED, MAX_TANK_TURN_SPEED));
			return;
		end
		SetOption("tankTurnSpeed", speed);
		Print(("you turn at speed %g while steering."):format(speed));
	elseif leftStick ~= nil then
		SetOption("leftStick", leftStick);
		-- (Left stick picked but unavailable: SetOption said why.)
		if SteersWithLeftStick() then
			Print("the left stick steers your autorun; the camera stick only moves the camera.");
		elseif not leftStick then
			Print("the camera stick steers your autorun.");
		end
	elseif msg == "intro" then
		if not ns.ShowIntro() then
			Print("the introduction opens once combat ends.");
		end
	elseif enabled ~= nil then
		SetOption("enabled", enabled);
		Print(enabled and ("on - hold the autorun button %.1f seconds to steer with the %s."):format(Setting("holdTime"), SteeringStickName()) or "off.");
	else
		PrintStatus();
	end
end;
