-- Intro: a window that says what the addon does and which stick does what, and lets the player
-- pick the steering stick and the control scheme (the dropdowns from Options). It shows once, a few
-- seconds after logging in (until it's closed by hand: Done, the X or B), once more when it gains
-- something new, and again from Options or /autorunsteer intro. With a controller it joins
-- Blizzard's controller UI as a popup, only through the functions Blizzard wraps for outside
-- callers (HandlePopupShown / HandlePopupHide, RefreshButtonGroups, SetTargetButtonForFrame), only
-- out of combat: it closes when combat starts and comes back after it.
local ADDON_NAME, ns = ...;

local SHOW_DELAY = 3; -- seconds after logging in
-- The introduction's revision: one seen before it shows again at the next login. (2: the control
-- scheme, in 1.6; 1.5 saved its introduction as seen with true.)
local REVISION = 2;

local window;
local registered = false; -- Blizzard's focus manager has the window
local pending = false; -- to show once combat ends
local closingForCombat = false;

-- Whether this revision of the introduction has been closed by hand.
local function Seen()
	local seen = AutoRunSteerDB.introSeen;
	return (seen == true and 1 or tonumber(seen) or 0) >= REVISION;
end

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

-- Down the dropdowns to Done and back up: left to itself the D-pad goes elsewhere. Set through
-- Blizzard's setter for this (its values are set by secure code), out of combat, once.
local function LinkRows()
	if window.rowsLinked or not (SmartNavigation_AddJumpNavigationOverride and SMART_NAV_INPUT_DIRECTION) then
		return;
	end
	local rows, linked = { window.StickControl, window.SchemeControl, window.Done }, true;
	for i, control in ipairs(rows) do
		for direction, next in pairs({ DOWN = rows[i + 1], UP = rows[i - 1] }) do
			linked = pcall(SmartNavigation_AddJumpNavigationOverride, control, SMART_NAV_INPUT_DIRECTION[direction], next) and linked;
		end
	end
	window.rowsLinked = linked;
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
	window.Hold:SetText(("Tap and keep holding it (%.1f seconds): steering mode, with a short rumble."):format(ns.Setting("holdTime")));
	window.Sticks:SetText(ns.SteersWithLeftStick() and "Steer with left stick. Orbit camera with right stick."
		or ns.SteersWithAlternative() and "Steer with right stick. Orbit camera with left stick."
		or "Steer with right stick: you turn with the camera.");
	window.StickDropdown:GenerateMenu();
	window.SchemeDropdown:GenerateMenu();
	window.LeftNote:SetText(ns.CanSteerWithLeftStick() and "" or "The left stick isn't available on this client.");
	ns.ShowSchemeLines(window.DefaultLine, window.AlternativeLine);
end

local function Create()
	local frame = CreateFrame("Frame", "AutoRunSteerIntro", UIParent, "DefaultPanelTemplate");
	frame:Hide();
	frame:SetSize(560, 350);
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
	frame.Sticks = Line("", "GameFontNormal", 34); -- which stick does what: follows the dropdowns

	-- A dropdown from Options on its own row, with its label.
	local function Choice(text, control)
		local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight");
		label:SetPoint("TOPLEFT", 24, y - 6);
		label:SetText(text);
		control:SetPoint("TOPLEFT", 150, y + 6);
		y = y - 36;
		return control, control.Dropdown;
	end
	frame.StickControl, frame.StickDropdown = Choice("Steering stick", ns.CreateStickDropdown(frame));
	frame.LeftNote = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); -- (beside the dropdown)
	frame.LeftNote:SetPoint("TOPLEFT", 360, y + 34);
	frame.LeftNote:SetWidth(176);
	frame.LeftNote:SetJustifyH("LEFT");
	frame.SchemeControl, frame.SchemeDropdown = Choice("Control scheme", ns.CreateSchemeDropdown(frame));
	y = y + 4;
	-- What each scheme does, the one in use bright.
	frame.DefaultLine = Line("", "GameFontHighlightSmall", 16);
	frame.AlternativeLine = Line("", "GameFontDisableSmall", 26);
	Line("You can change these in Options > AddOns > AutoRunSteer.", "GameFontDisableSmall");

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
			AutoRunSteerDB.introSeen = REVISION;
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
		if isInitialLogin and not Seen() then
			C_Timer.After(SHOW_DELAY, function()
				if not Seen() and not (window and window:IsShown()) then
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
