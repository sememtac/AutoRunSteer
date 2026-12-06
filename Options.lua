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
-- The dropdowns' choices: the leftStick, scheme and ignoreForward settings' values.
local STICKS = { { false, "Right stick" }, { true, "Left stick" } };
local SCHEMES = { { ns.DEFAULT_SCHEME, "Default" }, { ns.ALTERNATIVE_SCHEME, "Alternative" } };
local IGNORE_FORWARD = { { ns.IGNORE_FORWARD_OFF, "Off" }, { ns.IGNORE_FORWARD_LEFT, "Left stick only" },
	{ ns.IGNORE_FORWARD_BOTH, "Both sticks" } };
-- The chat commands and what they do, listed at the bottom of the page.
local COMMANDS = {
	{ "/autorunsteer", "Turn AutoRunSteer on or off" },
	{ "/autorunsteer hold 0.8", "Hold time, 0.2 to 2 seconds" },
	{ "/autorunsteer stick 1/2", "Steering stick: 1 = right, 2 = left" },
	{ "/autorunsteer scheme 1/2", "Control scheme: 1 = Default, 2 = Alternative" },
	{ "/autorunsteer ignoreforward 0/1/2", "Ignore Left Stick Forward: 0 = off, 1 = left stick only, 2 = both sticks" },
	{ "/autorunsteer turnspeed 2", "Turn speed, 0.1 to 20" },
	{ "/autorunsteer systemtext 0/1", "Display System Text: 0 = off, 1 = on" },
	{ "/autorunsteer intro", "Show the introduction" },
	{ "/autorunsteer status", "Show the current state, for a bug report" },
};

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
	panel.SchemeDropdown:GenerateMenu();
	panel.IgnoreForwardControl.Dropdown:GenerateMenu();
	panel.StickNote:SetText(ns.CanSteerWithLeftStick() and "" or "The left stick isn't available on this client.");
	ns.ShowSchemeLines(panel.DefaultLine, panel.AlternativeLine);
	-- Ignore Left Stick Forward is the Default scheme's: greyed out with Alternative picked. (The
	-- controller's D-pad still passes over it.)
	local default = ns.Setting("scheme") ~= ns.ALTERNATIVE_SCHEME;
	panel.IgnoreForwardControl:SetEnabled(default);
	panel.IgnoreForwardLabel:SetFontObject(default and "GameFontHighlight" or "GameFontDisable");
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

-- A setting's choices (value, label) in Blizzard's dropdown with < > steppers, as in Options (the
-- introduction has the same ones). Its menu never opens: a menu opened by an addon taints the
-- controller UI's focus (FrameControlsManager's MenuProxy), so a click or A picks the next choice
-- and < > step through them. Greyed out (SetEnabled), it changes nothing: the controller's A still
-- reaches it (SmartNavigation only asks a button whether it's enabled, and this is a frame).
local function CreateChoiceDropdown(parent, key, choices)
	local control = CreateFrame("Frame", nil, parent, "SettingsDropdownWithButtonsTemplate");
	control.Dropdown:SetWidth(150);
	control.Dropdown:SetupMenu(function(_, rootDescription)
		for _, choice in ipairs(choices) do
			rootDescription:CreateRadio(choice[2], function()
				return ns.Setting(key) == choice[1];
			end, function()
				ns.SetOption(key, choice[1]);
			end);
		end
	end);
	local function NextChoice()
		if not control.Dropdown:IsEnabled() then
			return;
		end
		local next = 1;
		for i, choice in ipairs(choices) do
			if ns.Setting(key) == choice[1] then
				next = i % #choices + 1;
			end
		end
		ns.SetOption(key, choices[next][1]);
	end
	function control.Dropdown:OpenMenu() -- (the click's way in: SetMenuOpen)
		NextChoice();
	end
	function control:OnSmartNavClick()
		NextChoice();
		return true;
	end
	return control;
end

function ns.CreateStickDropdown(parent)
	return CreateChoiceDropdown(parent, "leftStick", STICKS);
end

function ns.CreateSchemeDropdown(parent)
	return CreateChoiceDropdown(parent, "scheme", SCHEMES);
end

-- What each control scheme does, in the two lines under its dropdown (the introduction has them
-- too): the one picked bright, the other dim.
function ns.ShowSchemeLines(defaultLine, alternativeLine)
	local alternative = ns.Setting("scheme") == ns.ALTERNATIVE_SCHEME;
	defaultLine:SetText(ns.DescribeScheme(ns.DEFAULT_SCHEME));
	alternativeLine:SetText(ns.DescribeScheme(ns.ALTERNATIVE_SCHEME));
	defaultLine:SetFontObject(alternative and "GameFontDisableSmall" or "GameFontHighlightSmall");
	alternativeLine:SetFontObject(alternative and "GameFontHighlightSmall" or "GameFontDisableSmall");
end

local function Create()
	local frame = CreateFrame("Frame");
	frame.Checks, frame.Sliders = {}, {};
	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge");
	title:SetPoint("TOPLEFT", 16, -16);
	title:SetText(ADDON_NAME);
	local intro = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall");
	intro:SetPoint("TOPLEFT", 16, -40);
	intro:SetText("Tap and keep holding the autorun button to steer the autorun.");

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
		check.Label = Text(text, "GameFontHighlight", x + 34, top - 6);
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
	Describe(stickControl.Dropdown, "Which stick steers. Right stick: you turn with the camera. Left stick: left/right on "
		.. "it turns you, and the camera stick only moves the camera. Either way, pulling the left stick back stops the run "
		.. "(/autorunsteer stick 1/2).");
	frame.StickDropdown = stickControl.Dropdown;
	frame.StickNote = Text("", "GameFontDisableSmall", x + 380, stickY - 8);
	local schemeY = Row(34);
	Text("Control scheme", "GameFontHighlight", x + 4, schemeY - 6);
	local schemeControl = ns.CreateSchemeDropdown(frame);
	schemeControl:SetPoint("TOPLEFT", x + 172, schemeY + 6);
	Describe(schemeControl.Dropdown, "Default: your controls stay the game's, so the left stick still moves you: pushing it "
		.. "forward or back, or clicking it, disengages autorun. Alternative: the steering stick turns you and aims the "
		.. "camera, the other stick orbits the camera, and only autorun again (the left stick click) disengages it; in "
		.. "combat you steer the default way (/autorunsteer scheme 1/2).");
	frame.SchemeDropdown = schemeControl.Dropdown;
	frame.DefaultLine = Text("", "GameFontHighlightSmall", x + 4, Row(16));
	frame.AlternativeLine = Text("", "GameFontDisableSmall", x + 4, Row(26));
	-- (Its label is two lines: on one, it wouldn't fit beside the dropdown.)
	local forwardY = Row(36);
	frame.IgnoreForwardLabel = Text("Ignore Left Stick Forward", "GameFontHighlight", x + 4, forwardY - 6);
	Text("(Default scheme)", "GameFontDisableSmall", x + 4, forwardY - 22);
	local forwardControl = CreateChoiceDropdown(frame, "ignoreForward", IGNORE_FORWARD);
	forwardControl:SetPoint("TOPLEFT", x + 172, forwardY + 6);
	Describe(forwardControl.Dropdown, "Pushing the left stick forward doesn't end a steered run; pulling it back about a "
		.. "third still does. Left stick only: while the left stick steers. Both sticks: whichever stick steers (with the "
		.. "camera stick steering, forward works again once you stop moving). Default scheme, not in combat "
		.. "(/autorunsteer ignoreforward 0/1/2).");
	frame.IgnoreForwardControl = forwardControl;
	local speed = Slider("tankTurnSpeed", "Turn speed", "How fast you turn while steering, with either stick (/autorunsteer turnspeed).",
		TURN_SPEED, function(speed) return ("%.1f"):format(speed); end);
	local systemText = Check("systemText", "Display System Text",
		"Display AutoRunSteer's system messages (/autorunsteer systemtext 0/1)");
	local introY = Row(40) - 6;
	local intro = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
	intro:SetSize(200, 26);
	intro:SetPoint("TOPLEFT", x + 4, introY);
	intro:SetText("Show Introduction");
	intro:SetScript("OnClick", function()
		ns.ShowIntro();
	end);
	Describe(intro, "What AutoRunSteer does, which stick does what, and the steering stick and control scheme to pick "
		.. "(/autorunsteer intro).");
	frame.IntroButton = intro;
	Header("Chat commands");
	for _, command in ipairs(COMMANDS) do
		local top = Row(16);
		Text(command[1], "GameFontNormalSmall", x + 4, top);
		Text(command[2], "GameFontHighlightSmall", x + 190, top);
	end
	frame.NavRows = { { enable }, { hold.Back, hold.Forward }, { stickControl }, { schemeControl }, { forwardControl },
		{ speed.Back, speed.Forward }, { systemText }, { intro } };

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
