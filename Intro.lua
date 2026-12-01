-- Intro: a window that says what the addon does and which stick does what, and lets the player
-- pick the steering stick (the dropdown from Options). It shows once, a few seconds after logging in (until it's closed by hand:
-- Done, the X or B), and again from Options or /autorunsteer intro. With a controller it joins
-- Blizzard's controller UI as a popup, only through the functions Blizzard wraps for outside
-- callers (HandlePopupShown / HandlePopupHide, RefreshButtonGroups, SetTargetButtonForFrame), only
-- out of combat: it closes when combat starts and comes back after it.
local ADDON_NAME, ns = ...;

local SHOW_DELAY = 3; -- seconds after logging in

local window;
local registered = false; -- Blizzard's focus manager has the window
local pending = false; -- to show once combat ends
local closingForCombat = false;

local function UsesGamepadUI()
	return C_InputInterfaceStyle ~= nil and C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad;
end

local function GetManager()
	return GamepadMode and GamepadMode.FrameControlsManager;
end

-- Whether the focus manager lists the window (nil if we can't tell): its wrapped functions don't
-- raise an error when they refuse a call (in combat), they return nothing.
local function IsListed(manager)
	if type(manager.shownFrames) ~= "table" then
		return nil;
	end
	for _, shown in ipairs(manager.shownFrames) do
		if shown == window then
			return true;
		end
	end
	return false;
end

-- The D-pad cursor on the stick in use (the target cleared again, or the cursor would go back there
-- later).
local function PointAt(button)
	if SmartNavigation and SmartNavigation.RefreshButtonGroups then
		pcall(SmartNavigation.RefreshButtonGroups, SmartNavigation, window);
	end
	if SmartNavigation and SmartNavigation.SetTargetButtonForFrame then
		pcall(SmartNavigation.SetTargetButtonForFrame, SmartNavigation, window, button);
		pcall(SmartNavigation.SetTargetButtonForFrame, SmartNavigation, window, nil);
	end
end

-- Down from the steering stick dropdown to Done and back up: left to itself the D-pad goes
-- elsewhere. Set through Blizzard's setter for this (its values are set by secure code), out of
-- combat, once.
local function LinkRows()
	if window.rowsLinked or not (SmartNavigation_AddJumpNavigationOverride and SMART_NAV_INPUT_DIRECTION) then
		return;
	end
	window.rowsLinked = pcall(SmartNavigation_AddJumpNavigationOverride, window.StickControl, SMART_NAV_INPUT_DIRECTION.DOWN, window.Done)
		and pcall(SmartNavigation_AddJumpNavigationOverride, window.Done, SMART_NAV_INPUT_DIRECTION.UP, window.StickControl);
end

local function Register()
	local manager = GetManager();
	if registered or not manager or InCombatLockdown() or not UsesGamepadUI() then
		return;
	end
	local ok = pcall(manager.HandlePopupShown, manager, window);
	local listed = IsListed(manager);
	registered = listed or (listed == nil and ok) or false;
	if registered then
		LinkRows();
		PointAt(window.StickControl);
	end
end

-- A refused call leaves it registered, so it's tried again after combat.
local function Unregister()
	local manager = GetManager();
	if not registered or not manager or InCombatLockdown() then
		return;
	end
	local ok = pcall(manager.HandlePopupHide, manager, window);
	local listed = IsListed(manager);
	registered = not (listed == false or (listed == nil and ok));
end

local function Refresh()
	if not window then
		return;
	end
	local available = ns.CanSteerWithLeftStick();
	window.Hold:SetText(("Tap and keep holding it (%.1f seconds): steering mode, with a short rumble."):format(ns.Setting("holdTime")));
	window.Sticks:SetText((ns.Setting("leftStick") and available) and "Steer with left stick. Orbit camera with right stick."
		or "Steer with right stick. Orbit camera with left stick.");
	window.StickDropdown:GenerateMenu();
	window.LeftNote:SetText(available and "" or "The left stick isn't available on this client.");
end

local function Create()
	local frame = CreateFrame("Frame", "AutoRunSteerIntro", UIParent, "DefaultPanelTemplate");
	frame:Hide();
	frame:SetSize(560, 310);
	frame:SetPoint("CENTER", 0, 60);
	frame:SetFrameStrata("DIALOG");
	frame:SetToplevel(true);
	frame:EnableMouse(true);
	frame:SetTitle(ADDON_NAME);

	local y = -36; -- the next line
	local function Line(text, font, height)
		local label = frame:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight");
		label:SetPoint("TOPLEFT", 24, y);
		label:SetWidth(512);
		label:SetJustifyH("LEFT");
		label:SetText(text);
		y = y - (height or 20);
		return label;
	end
	Line("Steer your autorun with a controller.", "GameFontNormalLarge", 30);
	Line("Tap the autorun button: a normal autorun.");
	frame.Hold = Line("", nil, 30);
	frame.Sticks = Line("", "GameFontNormal", 22); -- which stick does what: changes with the dropdown
	Line("Press autorun again to exit steering mode.", nil, 34);

	local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
	label:SetPoint("TOPLEFT", 24, y - 6);
	label:SetText("Steering stick");
	local control = ns.CreateStickDropdown(frame);
	control:SetPoint("TOPLEFT", 150, y + 6);
	frame.StickControl, frame.StickDropdown = control, control.Dropdown;
	frame.LeftNote = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall");
	frame.LeftNote:SetPoint("TOPLEFT", 150, y - 26);
	y = y - 48;
	Line("You can change this in Options > AddOns > AutoRunSteer.", "GameFontDisableSmall");

	local done = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
	done:SetSize(120, 26);
	done:SetPoint("BOTTOM", 0, 18);
	done:SetText("Done");
	done:SetScript("OnClick", function()
		frame:Hide();
	end);
	frame.Done = done;
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButtonDefaultAnchors");
	close:SetScript("OnClick", function()
		frame:Hide();
	end);
	frame.Close = close;

	frame:SetScript("OnShow", function()
		Refresh();
		Register();
	end);
	-- Closed by hand (Done, the X, B): seen. Not when combat closes it or the whole UI is hidden.
	frame:SetScript("OnHide", function()
		Unregister();
		if not closingForCombat and UIParent:IsShown() then
			AutoRunSteerDB.introSeen = true;
		end
	end);
	return frame;
end

-- Shows the window; false in combat (it shows once combat ends).
local function ShowIntro()
	if InCombatLockdown() then
		pending = true;
		return false;
	end
	window = window or Create();
	window:Show();
	return true;
end

local events = CreateFrame("Frame");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("PLAYER_REGEN_DISABLED");
events:RegisterEvent("PLAYER_REGEN_ENABLED");
events:SetScript("OnEvent", function(self, event, isInitialLogin)
	if event == "PLAYER_ENTERING_WORLD" then
		if isInitialLogin and not AutoRunSteerDB.introSeen then
			C_Timer.After(SHOW_DELAY, function()
				if not AutoRunSteerDB.introSeen and not (window and window:IsShown()) then
					ShowIntro();
				end
			end);
		end
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- Lockdown starts just after this event: the window can still leave the controller UI.
		if window and window:IsShown() then
			closingForCombat = true;
			window:Hide();
			closingForCombat = false;
			pending = true;
		end
	else
		if registered and not window:IsShown() then
			Unregister();
		end
		if pending then
			pending = false;
			ShowIntro();
		end
	end
end);

ns.ShowIntro, ns.RefreshIntro = ShowIntro, Refresh;
