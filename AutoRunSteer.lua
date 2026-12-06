-- AutoRunSteer
-- The gamepad "Turn Player with Camera" setting doesn't treat autorun as moving, so the camera
-- stick can't steer an autorun. Keep holding the autorun button for a moment after starting
-- autorun to steer until the autorun ends; a quick tap is a plain autorun. Two control schemes:
-- - Default: the controller layout stays the game's. The camera stick steers through "Turn Player
--   with Camera" (held at "always"); or, if picked, the left stick turns the character like a tank
--   (the game's tank-turn setting) and the camera stick only moves the camera. The left stick still
--   moves you, so pushing it forward or back ends the run - unless "Ignore Left Stick Forward" is on
--   for the stick that steers: then a layout (Layout.lua) ignores its forward while steering, out of
--   combat.
-- - Alternative: the controller layout (Layout.lua) puts the sticks for steering: the steering
--   stick tank-turns and aims the camera up and down, the other stick swings the camera around, and
--   neither moves you, so only autorun again ends the run. While one of Blizzard's menus reads the
--   camera stick (the radial menu, say), the layout leaves that stick to it. In combat (which
--   refuses layout changes) the layout is out and you steer the default way.
-- The temp values and the layout never touch the saved settings.

local ADDON_NAME, ns = ...;
local Layout = ns.Layout;

local TURN_WITH_CAMERA_CVAR = "GamePadTurnWithCamera";
local ALWAYS_TURN_WITH_CAMERA = "2";
-- "When moving", which autorun isn't: while tank turning, the camera stick only moves the camera, in
-- combat too (the game's default turns you in combat and while casting).
local TURN_WITH_CAMERA_WHEN_MOVING = "0";
-- "If non-zero, character turns like a tank from GamePad movement." Its scale isn't documented.
local TANK_TURN_CVAR = "GamePadTankTurnSpeed";
local MIN_TANK_TURN_SPEED, MAX_TANK_TURN_SPEED = 0.1, 20;
-- The stick push (0-1) below which the character walks: 0 while tank turning, so turning never
-- slows the run.
local RUN_THRESHOLD_CVAR = "GamePadRunThreshold";
local ALWAYS_RUN = "0";
-- The camera stick steering through the camera turns at the game's camera turn speed: then that is
-- set to the turn speed, kept within the range the game's own option allows. Until a turn speed is
-- picked, it stays the game's.
local CAMERA_SPEED_CVAR = "GamePadCameraYawSpeed";
-- The game's "Follow Camera" (the camera swings back behind you as the stick moves you): held off
-- while tank turning, so the camera stick looks around freely.
local FOLLOW_CAMERA_CVAR = "GamepadCameraFollowOnStick";
local NO_FOLLOW_CAMERA = "0";
local MIN_CAMERA_SPEED, MAX_CAMERA_SPEED = 0.5, 5;
local TEMP_CVARS = { TURN_WITH_CAMERA_CVAR, TANK_TURN_CVAR, RUN_THRESHOLD_CVAR, CAMERA_SPEED_CVAR, FOLLOW_CAMERA_CVAR };
local LEFT_STICK_UNAVAILABLE = "can't override " .. TANK_TURN_CVAR
	.. " on this client, so the left stick can't steer; the camera stick steers instead.";
local ALTERNATIVE_UNAVAILABLE = "can't change the controller layout on this client, so the alternative control scheme "
	.. "steers the default way.";
local DEFAULT_SCHEME, ALTERNATIVE_SCHEME = "default", "alternative";
-- "Ignore Left Stick Forward": off, while the left stick steers, or whichever stick steers. (Off is
-- false, as 1.6.1 saved it: 1.6.1 reads any other value as on.)
local IGNORE_FORWARD_OFF, IGNORE_FORWARD_LEFT, IGNORE_FORWARD_BOTH = false, "left", "both";
local MIN_HOLD_TIME, MAX_HOLD_TIME = 0.2, 2;
-- The saved settings and their values when unset.
local DEFAULTS = { enabled = true, holdTime = 0.5, leftStick = false, tankTurnSpeed = 1, scheme = DEFAULT_SCHEME,
	ignoreForward = IGNORE_FORWARD_OFF, systemText = false };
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
local canHoldFollowCamera = false;
local layoutRefused = false; -- the game refused this steer's layout
local stickLetGo = false; -- the left stick has been at rest since this steer began
-- Which of the steering layout's sticks Blizzard's UI is reading: the camera stick (the radial menu,
-- a flyout, a panel scrolling with the right stick: the alternative layout leaves it to them) and the
-- movement stick (the layout is out then).
local uiCamera, uiMovement = false, false;
-- The game refuses controller layout changes in combat: combat starting takes the steering layout
-- out (just before its lockdown), so a run in combat steers the default way; combat ending puts it
-- back.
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

-- A message of the addon's own, not an answer to a chat command: only with "Display System Text"
-- on. True if it showed.
local function SystemText(text)
	if Setting("systemText") then
		Print(text);
		return true;
	end
	return false;
end

-- The left stick steers by tank turning, so it needs the tank-turn setting; otherwise the camera
-- stick still does.
local function CanSteerWithLeftStick()
	return canTankTurn;
end

local function SteersWithLeftStick()
	return Setting("leftStick") and CanSteerWithLeftStick();
end

-- The alternative scheme's layout steers by tank turning.
local function CanUseAlternative()
	return canChangeLayout and canTankTurn;
end

local function SteersWithAlternative()
	return Setting("scheme") == ALTERNATIVE_SCHEME and CanUseAlternative();
end

-- "Ignore Left Stick Forward", for steering the default way (the alternative scheme's layout takes
-- forward away anyway), through the controller layout: while the left stick steers, or whichever
-- stick steers if the player picked both. (With the camera stick steering, the left stick is the one
-- you move with, and a steer only ends once you stop: after the run, its forward stays ignored while
-- you strafe or back up.)
local function IgnoresForward()
	local ignore = Setting("ignoreForward");
	return canChangeLayout and (ignore == IGNORE_FORWARD_BOTH or (ignore == IGNORE_FORWARD_LEFT and SteersWithLeftStick()));
end

-- Whether steering wants a controller layout (out of combat): the alternative scheme's, or one that
-- ignores forward.
local function WantsLayout()
	return SteersWithAlternative() or IgnoresForward();
end

-- What a control scheme does, as the options page, the introduction and /autorunsteer scheme say it.
local function DescribeScheme(scheme)
	if scheme ~= ALTERNATIVE_SCHEME then
		return "Default: pressing left stick forward / back or clicking it disengages autorun.";
	elseif not CanUseAlternative() then
		return "Alternative: not available on this client (it needs the controller layout).";
	end
	return ("Alternative: pressing left stick down disengages autorun, %s stick orbits the camera."):format(
		SteersWithLeftStick() and "right" or "left");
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

-- The controller layout steering wants (nil: none): the alternative scheme's for its steering stick
-- (it puts the sticks that way, and that stick tank-turns), or the one that ignores forward. None in
-- combat (which refuses layout changes), while Blizzard's UI reads the movement stick (it needs it),
-- or once the game has refused one this steer.
local function WantedLayout(steering)
	if not steering or layoutRefused or inCombat or uiMovement then
		return nil;
	elseif SteersWithAlternative() then
		return Setting("leftStick") and "left" or "right";
	elseif IgnoresForward() then
		return "noforward";
	end
end

local function UpdateOverride()
	local steering = Setting("enabled") and isSteering;
	local kind = WantedLayout(steering);
	-- The left stick aims the camera only once it's been let go of: the thumb that clicked it to
	-- start steering often pushes it too, which would tilt the camera all the way. While Blizzard's UI
	-- reads the camera stick, the alternative layout leaves that stick to it.
	local aim = kind ~= "left" or stickLetGo;
	if not InCombatLockdown() and not Layout.Set(kind, aim, uiCamera) then
		layoutRefused = true;
		SystemText("the game wouldn't change the controller layout, so this run steers the default way.");
	end
	-- With the alternative layout in, its steering stick tank-turns; without it (the default scheme;
	-- the alternative one in combat, or while Blizzard's UI reads the movement stick), the left stick
	-- does, and the camera stick steers through "Turn Player with Camera".
	local inUse = Layout.Current();
	local tankTurn = steering and canTankTurn and (inUse == "left" or inUse == "right" or Setting("leftStick"));
	local cameraSteering = steering and not tankTurn;
	SetTempOverride(TURN_WITH_CAMERA_CVAR, canTurnWithCamera
		and (cameraSteering and ALWAYS_TURN_WITH_CAMERA or tankTurn and TURN_WITH_CAMERA_WHEN_MOVING) or nil);
	-- A new speed while it's on is set straight away.
	SetTempOverride(TANK_TURN_CVAR, tankTurn and tostring(Setting("tankTurnSpeed")) or nil);
	-- No walking while tank turning, nor on a nudge the forward filter ignores (a small push would
	-- walk, and slow the autorun with it).
	SetTempOverride(RUN_THRESHOLD_CVAR, ((tankTurn or inUse == "noforward") and canRunAlways) and ALWAYS_RUN or nil);
	SetTempOverride(FOLLOW_CAMERA_CVAR, (tankTurn and canHoldFollowCamera) and NO_FOLLOW_CAMERA or nil);
	-- Steering through the camera turns at the game's camera speed: the turn speed, once picked.
	local picked = AutoRunSteerDB and AutoRunSteerDB.tankTurnSpeed;
	SetTempOverride(CAMERA_SPEED_CVAR, (canTurnWithCamera and cameraSteering and picked and canSetCameraSpeed)
		and tostring(math.max(MIN_CAMERA_SPEED, math.min(MAX_CAMERA_SPEED, picked))) or nil);
end

-- Which of the steering layout's sticks Blizzard's UI is reading (camera, movement), only looked at
-- while a layout steers. (Protected: if Blizzard's UI ever won't be read, the layout goes on as if it
-- weren't reading.)
local function UISticks()
	if not WantsLayout() then
		return false, false;
	end
	local ok, camera, movement = pcall(Layout.SticksInUse);
	if not ok then
		return false, false;
	end
	return camera, movement;
end

-- While steering with the alternative scheme: lets the left stick aim once it's at rest, and follows
-- what Blizzard's UI reads.
local steerWatcher = CreateFrame("Frame");
steerWatcher:Hide();
steerWatcher:SetScript("OnUpdate", function(self)
	if not isSteering then
		self:Hide();
		return;
	end
	local changed = false;
	if not stickLetGo and SteersWithAlternative() and Layout.IsStickAtRest("Left") then
		stickLetGo, changed = true, true;
	end
	local camera, movement = UISticks();
	if camera ~= uiCamera or movement ~= uiMovement then
		uiCamera, uiMovement, changed = camera, movement, true;
	end
	if changed then
		UpdateOverride();
	end
end);

local function SetSteering(steering)
	if steering and not isSteering then
		-- (At rest already: the alternative layout goes in once, aiming.)
		stickLetGo = SteersWithAlternative() and Layout.IsStickAtRest("Left");
		uiCamera, uiMovement = UISticks();
		steerWatcher:Show();
	end
	isSteering = steering;
	if not steering then
		layoutRefused, uiCamera, uiMovement = false, false, false;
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

-- (Once a session, the first time it shows.)
local function NoteCombat()
	if not combatNoted and WantsLayout() then
		combatNoted = SystemText("In combat, reverting to default controller layout.");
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
	UIErrorsFrame:AddMessage(SteersWithLeftStick() and "Autorun steering on (left stick)" or "Autorun steering on", 0.2, 1, 0.6);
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
			-- (1.6.1's Ignore Left Stick Forward was on or off: on is "left stick only" now.)
			if AutoRunSteerDB.ignoreForward == true then
				AutoRunSteerDB.ignoreForward = IGNORE_FORWARD_LEFT;
			end
		end
	elseif event == "PLAYER_LOGIN" then
		inCombat = InCombatLockdown();
		canTurnWithCamera = CanTempOverride(TURN_WITH_CAMERA_CVAR);
		canTankTurn = CanTempOverride(TANK_TURN_CVAR);
		canRunAlways = CanTempOverride(RUN_THRESHOLD_CVAR);
		canSetCameraSpeed = CanTempOverride(CAMERA_SPEED_CVAR);
		canHoldFollowCamera = CanTempOverride(FOLLOW_CAMERA_CVAR);
		if Layout.UndoLeftover() then
			SystemText("put your controller's layout back: the game closed while you were steering.");
		end
		canChangeLayout = Layout.CanChange();
		if not canTurnWithCamera then
			SystemText("can't override " .. TURN_WITH_CAMERA_CVAR .. " on this client, so steering with the camera stick is unavailable.");
		end
		if Setting("leftStick") and not CanSteerWithLeftStick() then
			SystemText(LEFT_STICK_UNAVAILABLE);
		end
		if Setting("scheme") == ALTERNATIVE_SCHEME and not CanUseAlternative() then
			SystemText(ALTERNATIVE_UNAVAILABLE);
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
			blockedNoted = SystemText(("the game blocked %s%s."):format(tostring(action),
				event == "ADDON_ACTION_BLOCKED" and " in combat" or ""));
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
ns.CanSteerWithLeftStick, ns.SteersWithLeftStick, ns.SteersWithAlternative = CanSteerWithLeftStick, SteersWithLeftStick,
	SteersWithAlternative;
ns.DEFAULT_SCHEME, ns.ALTERNATIVE_SCHEME, ns.DescribeScheme = DEFAULT_SCHEME, ALTERNATIVE_SCHEME, DescribeScheme;
ns.IGNORE_FORWARD_OFF, ns.IGNORE_FORWARD_LEFT, ns.IGNORE_FORWARD_BOTH = IGNORE_FORWARD_OFF, IGNORE_FORWARD_LEFT,
	IGNORE_FORWARD_BOTH;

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

-- The commands that pick a setting's value by number ("stick 2"; the bare word picks the next one),
-- and how each answers.
local CHOICES = {
	stick = { key = "leftStick", values = { [1] = false, [2] = true }, usage = "stick 1 (right) or 2 (left)",
		Answer = function(leftStick)
			if SteersWithLeftStick() then
				Print("the left stick steers your autorun; the camera stick only moves the camera.");
			elseif leftStick then
				Print(LEFT_STICK_UNAVAILABLE);
			else
				Print("the camera stick steers your autorun.");
			end
		end },
	scheme = { key = "scheme", values = { [1] = DEFAULT_SCHEME, [2] = ALTERNATIVE_SCHEME },
		usage = "scheme 1 (Default) or 2 (Alternative)",
		Answer = function(scheme)
			Print("control scheme - " .. DescribeScheme(scheme));
		end },
	ignoreforward = { key = "ignoreForward", values = { [0] = IGNORE_FORWARD_OFF, [1] = IGNORE_FORWARD_LEFT, [2] = IGNORE_FORWARD_BOTH },
		usage = "ignoreforward 0 (off), 1 (left stick only) or 2 (both sticks)",
		Answer = function(ignore)
			if ignore == IGNORE_FORWARD_LEFT then
				Print("while the left stick steers (Default scheme, not in combat), pushing it forward doesn't end the run.");
			elseif ignore == IGNORE_FORWARD_BOTH then
				Print("whichever stick steers (Default scheme, not in combat), pushing the left stick forward doesn't end the run "
					.. "(with the camera stick steering, forward works again once you stop moving).");
			else
				Print("pushing the left stick forward ends a steered run again.");
			end
		end },
	systemtext = { key = "systemText", values = { [0] = false, [1] = true }, usage = "systemtext 0 (off) or 1 (on)",
		Answer = function(on)
			Print(on and "system text on: AutoRunSteer's own messages show in chat."
				or "system text off: AutoRunSteer only answers chat commands.");
		end },
};

-- The value a choice command asks for: its number's, or the next one for the bare word (after the
-- last, the first); nil if the number isn't one of its.
local function ChoiceValue(choice, arg)
	if arg ~= "" then
		return choice.values[tonumber(arg)];
	end
	local first = choice.values[0] == nil and 1 or 0; -- (numbered from 0 or from 1)
	local number = first;
	while choice.values[number] ~= nil and choice.values[number] ~= Setting(choice.key) do
		number = number + 1;
	end
	local next = choice.values[number + 1];
	if next == nil then
		return choice.values[first];
	end
	return next;
end

local function PrintStatus()
	local cvars = {};
	for _, cvar in ipairs(TEMP_CVARS) do
		table.insert(cvars, cvar .. "=" .. tostring(C_CVar.GetCVar(cvar)));
	end
	local uiSticks = (uiCamera and uiMovement and "camera+movement") or (uiCamera and "camera") or (uiMovement and "movement")
		or "none";
	Print(("enabled=%s, holdTime=%.1f, leftStick=%s, turnSpeed=%g, scheme=%s, ignoreForward=%s, systemText=%s, steering=%s, "
		.. "uiSticks=%s, canChangeLayout=%s, layout=%s, %s, autorun keys=[%s]"):format(tostring(Setting("enabled")),
		Setting("holdTime"), tostring(Setting("leftStick")), Setting("tankTurnSpeed"), Setting("scheme"),
		tostring(Setting("ignoreForward")), tostring(Setting("systemText")), tostring(isSteering), uiSticks,
		tostring(canChangeLayout), tostring(Layout.Current()), table.concat(cvars, ", "), table.concat(GetAutorunKeys(), ",")));
end

SLASH_AUTORUNSTEER1 = "/autorunsteer";
SlashCmdList.AUTORUNSTEER = function(msg)
	msg = strtrim(msg or ""):lower();
	local holdArg = msg:match("^hold%s+([%d%.]+)$");
	local speedArg = msg:match("^turnspeed%s+([%d%.]+)$");
	local word, arg = msg:match("^(%a+)%s*(%S*)$");
	local choice = word and CHOICES[word];
	local leftStick = ToggleValue(msg, "leftstick", "leftStick"); -- (1.4's "leftstick [on|off]", still taken)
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
	elseif choice then
		local value = ChoiceValue(choice, arg);
		if value == nil then
			Print(("use /autorunsteer %s."):format(choice.usage));
		else
			SetOption(choice.key, value);
			choice.Answer(value);
		end
	elseif leftStick ~= nil then
		SetOption("leftStick", leftStick);
		CHOICES.stick.Answer(leftStick);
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
