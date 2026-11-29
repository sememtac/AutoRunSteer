-- AutoRunSteer
-- The gamepad "Turn Player with Camera" setting doesn't treat autorun as moving, so the camera
-- stick can't steer an autorun. Keep holding the autorun button for a moment after starting
-- autorun to switch that setting to "always" until the autorun ends; a quick tap is a plain
-- autorun. The same override is held while you cast or channel, so the camera stick turns the
-- character mid-cast. Optionally the left stick steers instead: the game's tank-turn setting makes
-- left/right on the left stick turn the character rather than strafe, and the camera stick stays a
-- camera. The temp values never touch the saved settings.

local ADDON_NAME, ns = ...;

local CVAR = "GamePadTurnWithCamera";
local ALWAYS_TURN_WITH_CAMERA = "2";
-- "If non-zero, character turns like a tank from GamePad movement." Its scale isn't documented.
local TANK_TURN_CVAR = "GamePadTankTurnSpeed";
local MIN_TANK_TURN_SPEED, MAX_TANK_TURN_SPEED = 0.1, 20;
local TANK_TURN_UNAVAILABLE = "can't override " .. TANK_TURN_CVAR .. " on this client, so the left stick can't steer; the camera stick steers instead.";
local MIN_HOLD_TIME, MAX_HOLD_TIME = 0.2, 2;
-- The saved settings and their values when unset.
local DEFAULTS = { enabled = true, holdTime = 0.5, leftStick = false, tankTurnSpeed = 1, castTurn = true };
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
local isCasting = false;
local canOverride = false;
local canTankTurn = false;
local overrides = {}; -- CVar name -> the temp value set on it

local holdKeys = nil;
local holdElapsed = 0;
local lastHookTime = -math.huge;

local function Print(text)
	print("|cff33ff99AutoRunSteer|r: " .. text);
end

local function Debug(text)
	if AutoRunSteerDB and AutoRunSteerDB.debug then
		Print("|cffaaaaaa" .. text .. "|r");
	end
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

-- The left stick steers only if this client lets the tank-turn setting be overridden; otherwise
-- the camera stick still does.
local function SteersWithLeftStick()
	return Setting("leftStick") and canTankTurn;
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
	local leftStick = SteersWithLeftStick();
	local turnWithCamera = canOverride and enabled and ((isSteering and not leftStick) or (isCasting and Setting("castTurn")));
	SetTempOverride(CVAR, turnWithCamera and ALWAYS_TURN_WITH_CAMERA or nil);
	-- Tank turning only while steering, not while casting: forward/back on the left stick would
	-- interrupt the cast. A new speed while it's on is set straight away.
	local tankTurn = enabled and isSteering and leftStick;
	SetTempOverride(TANK_TURN_CVAR, tankTurn and tostring(Setting("tankTurnSpeed")) or nil);
end

local function SetSteering(steering)
	isSteering = steering;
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

local function StartSteering()
	if not Setting("enabled") then
		return;
	end
	SetSteering(true);
	local tankTurning = overrides[TANK_TURN_CVAR] ~= nil;
	if not overrides[CVAR] and not tankTurning then
		return;
	end

	UIErrorsFrame:AddMessage(tankTurning and "Autorun steering on (left stick)" or "Autorun steering on", 0.2, 1, 0.6);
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
		Debug(("released after %.2fs - plain autorun"):format(holdElapsed));
	elseif holdElapsed >= Setting("holdTime") then
		self:Hide();
		local moving = IsPlayerMoving();
		Debug(("held %.2fs, moving=%s"):format(holdElapsed, tostring(moving)));
		if moving then
			StartSteering();
		end
	end
end);

local function WatchForHold(keys)
	holdKeys = keys;
	holdElapsed = 0;
	holdWatcher:Show();
end

local function OnAutorunHook(source)
	lastHookTime = GetTime();
	local boundKeys = GetAutorunKeys();
	local keys = GetKeysDown(boundKeys);
	local padDown = GetKeysDown(PAD_KEYS);
	if AutoRunSteerDB and AutoRunSteerDB.debug then
		-- Raw controller state, to tell "IsKeyDown can't see pad buttons" apart from "nothing held".
		local rawDown = 0;
		local state = C_GamePad and C_GamePad.GetDeviceMappedState and C_GamePad.GetDeviceMappedState(C_GamePad.GetActiveDeviceID());
		for _, down in pairs(state and state.buttons or {}) do
			if down then
				rawDown = rawDown + 1;
			end
		end
		Debug(("%s: bound=[%s] boundDown=[%s] padDown=[%s] rawButtonsDown=%d"):format(source, table.concat(boundKeys, ","),
			table.concat(keys, ","), table.concat(padDown, ","), rawDown));
	end
	-- If the bound-key lookup comes up empty, whatever pad button is held is the one that fired.
	if #keys == 0 then
		keys = padDown;
	end
	if #keys > 0 then
		WatchForHold(keys);
	end
end

-- Autorun is started/stopped through these binding functions; post-hooks keep Blizzard's call secure.
hooksecurefunc("ToggleAutoRun", function() OnAutorunHook("ToggleAutoRun"); end);
hooksecurefunc("StartAutoRun", function() OnAutorunHook("StartAutoRun"); end);
hooksecurefunc("StopAutoRun", function() Debug("StopAutoRun"); SetSteering(false); end);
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
	Debug(("started moving: autorun hook just fired=%s, autorun/L3 held=[%s]"):format(tostring(fromHook), table.concat(keys, ",")));
	if not fromHook and not holdWatcher:IsShown() and #keys > 0 then
		WatchForHold(keys);
	end
end

-- Turning doesn't interrupt a cast, so hold the override for as long as one runs. A cast start
-- turns it on; the cast info going away catches every way a cast ends (empowered spells are
-- channels).
local CAST_START_EVENTS = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_EMPOWER_START" };

local function IsPlayerCasting()
	return UnitCastingInfo("player") ~= nil or UnitChannelInfo("player") ~= nil;
end

local castWatcher = CreateFrame("Frame");
castWatcher:Hide();
castWatcher:SetScript("OnUpdate", function(self)
	if not IsPlayerCasting() then
		self:Hide();
		isCasting = false;
		UpdateOverride();
		Debug("cast ended");
	end
end);
castWatcher:SetScript("OnEvent", function(self)
	isCasting = true;
	UpdateOverride();
	self:Show();
	Debug(("cast started - turning with camera=%s"):format(tostring(overrides[CVAR] ~= nil)));
end);
for _, event in ipairs(CAST_START_EVENTS) do
	if not C_EventUtils or C_EventUtils.IsEventValid(event) then
		castWatcher:RegisterUnitEvent(event, "player");
	end
end

local frame = CreateFrame("Frame");
frame:RegisterEvent("ADDON_LOADED");
frame:RegisterEvent("PLAYER_LOGIN");
frame:RegisterEvent("PLAYER_ENTERING_WORLD");
frame:RegisterEvent("PLAYER_STARTED_MOVING");
frame:RegisterEvent("PLAYER_STOPPED_MOVING");
frame:RegisterEvent("PLAYER_LOGOUT");
frame:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		if ... == ADDON_NAME then
			AutoRunSteerDB = AutoRunSteerDB or { enabled = true };
		end
	elseif event == "PLAYER_LOGIN" then
		canOverride = CanTempOverride(CVAR);
		if not canOverride then
			Print("can't override " .. CVAR .. " on this client, so steering with the camera stick is unavailable.");
		end
		canTankTurn = CanTempOverride(TANK_TURN_CVAR);
		if not canTankTurn and Setting("leftStick") then
			Print(TANK_TURN_UNAVAILABLE);
		end
		if ns.RegisterOptions then
			ns.RegisterOptions();
		end
	elseif event == "PLAYER_STARTED_MOVING" then
		OnStartedMoving();
	else
		-- Steering lasts until the character stops; loading screens and logout end it too.
		if event == "PLAYER_STOPPED_MOVING" and isSteering then
			Debug("stopped moving - steering off");
		end
		if event == "PLAYER_LOGOUT" then
			isCasting = false;
		end
		SetSteering(false);
	end
end);

-- A setting changed (the options page or /autorunsteer): it takes effect at once, and the options
-- page shows it.
local function SetOption(key, value)
	AutoRunSteerDB[key] = value;
	if key == "leftStick" and value and not canTankTurn then
		Print(TANK_TURN_UNAVAILABLE);
	end
	UpdateOverride();
	if ns.RefreshOptions then
		ns.RefreshOptions();
	end
end

local function ResetOptions()
	for key, value in pairs(DEFAULTS) do
		SetOption(key, value);
	end
end

ns.Setting, ns.SetOption, ns.ResetOptions = Setting, SetOption, ResetOptions;
ns.CanTankTurn = function() return canTankTurn; end;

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

SLASH_AUTORUNSTEER1 = "/autorunsteer";
SlashCmdList.AUTORUNSTEER = function(msg)
	msg = strtrim(msg or ""):lower();
	local holdArg = msg:match("^hold%s+([%d%.]+)$");
	local speedArg = msg:match("^turnspeed%s+([%d%.]+)$");
	local castTurn = ToggleValue(msg, "cast", "castTurn");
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
		Print(("the left stick turns your character at speed %g."):format(speed));
	elseif castTurn ~= nil then
		SetOption("castTurn", castTurn);
		Print(castTurn and "the camera stick turns your character while you cast." or "casting no longer turns your character with the camera stick.");
	elseif leftStick ~= nil then
		SetOption("leftStick", leftStick);
		-- (Left stick picked but unavailable: SetOption said why.)
		if SteersWithLeftStick() then
			Print("left/right on the left stick steers your autorun; the camera stick only moves the camera.");
		elseif not leftStick then
			Print("the camera stick steers your autorun.");
		end
	elseif msg == "debug" then
		AutoRunSteerDB.debug = not AutoRunSteerDB.debug;
		Print("debug output " .. (AutoRunSteerDB.debug and "on" or "off") .. ".");
	elseif enabled ~= nil then
		SetOption("enabled", enabled);
		Print(enabled and ("on - hold the autorun button %.1f seconds to steer with the %s."):format(Setting("holdTime"), SteeringStickName()) or "off.");
	else
		Print(("enabled=%s, holdTime=%.1f, leftStick=%s, turnSpeed=%g, castTurn=%s, casting=%s, steering=%s, %s=%s, %s=%s, autorun keys=[%s]"):format(
			tostring(Setting("enabled")), Setting("holdTime"), tostring(Setting("leftStick")), Setting("tankTurnSpeed"),
			tostring(Setting("castTurn")), tostring(isCasting), tostring(isSteering), CVAR, tostring(C_CVar.GetCVar(CVAR)),
			TANK_TURN_CVAR, tostring(C_CVar.GetCVar(TANK_TURN_CVAR)),
			table.concat(GetAutorunKeys(), ",")));
	end
end;
