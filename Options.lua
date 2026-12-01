-- Options: the addon's own page in Blizzard's Settings panel (Options > AddOns).
-- A canvas page - a frame of its own that the panel only shows - rather than Blizzard's list of
-- controls: the panel keeps a list control's data as the addon wrote it and redraws it as the
-- addon (tainted) right before saving key bindings, which only Blizzard's UI may do. The panel
-- calls a canvas page's refresh and defaults isolated, and this page has no OnShow (the panel
-- shows it directly).
local ADDON_NAME, ns = ...;

-- The sliders' ends are the ones the commands accept. Dragging moves in tenths; the < > arrows (the
-- controller's way: the D-pad goes to an arrow, A steps) move by the arrow step, to the next
-- multiple of it.
local HOLD_TIME = { min = 0.2, max = 2, arrow = 0.1 };
local TURN_SPEED = { min = 0.1, max = 20, arrow = 0.5 };
-- The steering stick choices: the leftStick setting's values.
local STICKS = { { false, "Right stick" }, { true, "Left stick" } };

local panel;
local refreshing = false; -- the page is showing the settings: slider moves aren't changes

-- In whole tenths (divided: exactly the number "hold 0.6" saves).
local function Tenths(value)
	return math.floor(value * 10 + 0.5) / 10;
end

local function Refresh()
	if not panel then
		return;
	end
	for key, check in pairs(panel.Checks) do
		check:SetChecked(ns.Setting(key));
	end
	refreshing = true;
	for key, slider in pairs(panel.Sliders) do
		slider:SetValue(ns.Setting(key));
	end
	refreshing = false;
	panel.StickDropdown:GenerateMenu(); -- shows the stick in use (after Defaults, say)
	panel.StickNote:SetText(ns.CanSteerWithLeftStick() and "" or "The left stick isn't available on this client.");
end

-- Blizzard's controller navigation lists a window's buttons when the window opens, and again only
-- when a frame is created inside it. This page is made at login and moved into the Settings panel
-- only when it's picked, so the list never had its controls and the D-pad couldn't reach them. So
-- each time the page comes into view it asks for a fresh list (RefreshButtonGroups with no panel:
-- the window the controller is in). It watches from OnUpdate, which runs only while the page is
-- visible: an OnShow or OnHide here would run inside the panel's own show and hide - and its hide
-- saves key bindings - as the addon's doing. RefreshButtonGroups is one of the functions Blizzard
-- wraps for outside callers, and it refuses in combat, so that waits for combat to end.
local GAP = 0.2; -- seconds without an update that count as the page having been hidden

-- The D-pad goes down the page's rows in order and back up, into each row's first control. Left
-- to itself it goes to the nearest control below, which skips rows whose controls sit further right
-- (the checkbox went straight to Show Introduction). Set through Blizzard's setter for this (its
-- values are set by secure code), out of combat, once. Down from the last row stays the panel's.
local function LinkRows(frame)
	if frame.rowsLinked or not (SmartNavigation_AddJumpNavigationOverride and SMART_NAV_INPUT_DIRECTION) then
		return;
	end
	local rows, linked = frame.NavRows, true;
	for i, row in ipairs(rows) do
		for _, control in ipairs(row) do
			for direction, next in pairs({ DOWN = rows[i + 1], UP = rows[i - 1] }) do
				linked = pcall(SmartNavigation_AddJumpNavigationOverride, control, SMART_NAV_INPUT_DIRECTION[direction], next[1]) and linked;
			end
		end
	end
	frame.rowsLinked = linked;
end

local function WatchNavigation(frame)
	frame:SetScript("OnUpdate", function(self)
		local now = GetTime();
		if not self.lastUpdate or now - self.lastUpdate > GAP then
			self.needsScan = true;
		end
		self.lastUpdate = now;
		if self.needsScan and not InCombatLockdown() then
			self.needsScan = false;
			LinkRows(self);
			if SmartNavigation and SmartNavigation.RefreshButtonGroups then
				pcall(SmartNavigation.RefreshButtonGroups, SmartNavigation);
			end
		end
	end);
end

-- The next multiple of `step` up (delta 1) or down (-1) from a value, kept within min and max.
local function NextMultiple(value, step, delta, min, max)
	local next;
	if delta > 0 then
		next = (math.floor(value / step + 1e-6) + 1) * step;
	else
		next = (math.ceil(value / step - 1e-6) - 1) * step;
	end
	return math.max(min, math.min(max, next));
end

-- The steering stick control (the introduction has one too): Blizzard's dropdown with < > steppers,
-- as in Options. Its menu never opens: a menu opened by an addon taints the controller UI's focus
-- (FrameControlsManager's MenuProxy), so a click or A picks the other stick and < > step to it.
function ns.CreateStickDropdown(parent)
	local control = CreateFrame("Frame", nil, parent, "SettingsDropdownWithButtonsTemplate");
	control.Dropdown:SetWidth(150);
	control.Dropdown:SetupMenu(function(_, rootDescription)
		for _, stick in ipairs(STICKS) do
			rootDescription:CreateRadio(stick[2], function()
				return ns.Setting("leftStick") == stick[1];
			end, function()
				ns.SetOption("leftStick", stick[1]);
			end);
		end
	end);
	local function OtherStick()
		ns.SetOption("leftStick", not ns.Setting("leftStick"));
	end
	function control.Dropdown:OpenMenu() -- (the click's way in: SetMenuOpen)
		OtherStick();
	end
	function control:OnSmartNavClick()
		OtherStick();
		return true;
	end
	return control;
end

local function Create()
	local frame = CreateFrame("Frame");
	frame.Checks, frame.Sliders = {}, {};
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge");
	title:SetPoint("TOPLEFT", 16, -16);
	title:SetText(ADDON_NAME);
	local intro = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
	intro:SetPoint("TOPLEFT", 16, -40);
	intro:SetText("Tap and keep holding the autorun button to steer the autorun. Chat command: /autorunsteer");

	local x, y = 16, -72; -- the next row
	local function Row(height)
		local top = y;
		y = y - (height or 32);
		return top;
	end
	local function Describe(widget, text) -- (hooked: a template's own hover look stays)
		widget:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT");
			GameTooltip:SetText(text, nil, nil, nil, nil, true);
			GameTooltip:Show();
		end);
		widget:HookScript("OnLeave", function()
			GameTooltip:Hide();
		end);
	end
	local function Text(text, font, left, top)
		local label = frame:CreateFontString(nil, "OVERLAY", font);
		label:SetPoint("TOPLEFT", left, top);
		label:SetText(text);
		return label;
	end
	local function Header(text)
		Text(text, "GameFontNormal", x, Row(28) - 4);
	end
	local function Check(key, text, tooltip)
		local top = Row();
		local check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate");
		check:SetPoint("TOPLEFT", x, top);
		check:SetScript("OnClick", function(self)
			ns.SetOption(key, self:GetChecked() and true or false);
		end);
		Describe(check, tooltip);
		Text(text, "GameFontHighlight", x + 34, top - 6);
		frame.Checks[key] = check;
		return check;
	end
	-- Blizzard's slider with < > arrows, as in Options.
	local function Slider(key, text, tooltip, range, format)
		local top = Row(36);
		Text(text, "GameFontHighlight", x + 4, top - 10);
		local slider = CreateFrame("Frame", nil, frame, "MinimalSliderWithSteppersTemplate");
		slider:SetWidth(220);
		slider:SetPoint("TOPLEFT", x + 160, top);
		slider:Init(ns.Setting(key), range.min, range.max, Tenths((range.max - range.min) * 10),
			{ [MinimalSliderWithSteppersMixin.Label.Right] = format });
		slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
			value = Tenths(value);
			if not refreshing and value ~= ns.Setting(key) then
				ns.SetOption(key, value);
			end
		end, slider);
		for button, delta in pairs({ [slider.Back] = -1, [slider.Forward] = 1 }) do
			button:SetScript("OnClick", function()
				slider:SetValue(NextMultiple(slider.Slider:GetValue(), range.arrow, delta, range.min, range.max));
			end);
		end
		Describe(slider.Slider, tooltip);
		frame.Sliders[key] = slider;
		return slider;
	end

	Header("Steering");
	local enable = Check("enabled", "Enable",
		"Holding the autorun button turns steering on; a quick tap is a plain autorun (/autorunsteer on|off).");
	local hold = Slider("holdTime", "Hold time", "How long to hold the autorun button before steering turns on (/autorunsteer hold).",
		HOLD_TIME, function(seconds) return ("%.1f s"):format(seconds); end);
	local stickY = Row(36);
	Text("Steering stick", "GameFontHighlight", x + 4, stickY - 6);
	local stickControl = ns.CreateStickDropdown(frame);
	stickControl:SetPoint("TOPLEFT", x + 172, stickY + 6);
	Describe(stickControl.Dropdown, "Which stick steers; the other one looks around. Either way, up/down on the steering "
		.. "stick aims the camera, no stick moves you, and you press autorun again to stop (/autorunsteer leftstick).");
	frame.StickDropdown = stickControl.Dropdown;
	frame.StickNote = Text("", "GameFontDisableSmall", x + 380, stickY - 8);
	local speed = Slider("tankTurnSpeed", "Turn speed", "How fast you turn while steering, with either stick (/autorunsteer turnspeed).",
		TURN_SPEED, function(speed) return ("%.1f"):format(speed); end);
	local introY = Row(40) - 6;
	local intro = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
	intro:SetSize(200, 26);
	intro:SetPoint("TOPLEFT", x + 4, introY);
	intro:SetText("Show Introduction");
	intro:SetScript("OnClick", function()
		ns.ShowIntro();
	end);
	Describe(intro, "What AutoRunSteer does, which stick does what, and the steering stick to pick (/autorunsteer intro).");
	frame.IntroButton = intro;
	frame.NavRows = { { enable }, { hold.Back, hold.Forward }, { stickControl }, { speed.Back, speed.Forward }, { intro } };

	WatchNavigation(frame);

	-- Called by the panel, isolated: its refresh and its Defaults button.
	frame.OnRefresh = Refresh;
	frame.OnDefault = function()
		ns.ResetOptions();
	end;
	return frame;
end

function ns.RegisterOptions()
	if panel or not (Settings and Settings.RegisterCanvasLayoutCategory) then
		return;
	end
	panel = Create();
	Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, ADDON_NAME));
	Refresh();
end

ns.RefreshOptions = Refresh;
