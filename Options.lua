-- Options: the addon's own page in Blizzard's Settings panel (Options > AddOns).
-- A canvas page - a frame of its own that the panel only shows - rather than Blizzard's list of
-- controls: the panel keeps a list control's data as the addon wrote it and redraws it as the
-- addon (tainted) right before saving key bindings, which only Blizzard's UI may do. The panel
-- calls a canvas page's refresh and defaults isolated, and this page has no OnShow (the panel
-- shows it directly). Only checkboxes and buttons: no menus, which taint the controller UI's focus.
local ADDON_NAME, ns = ...;

-- The values each stepper goes through, the ends being the ones the commands accept. The turn
-- speed's scale isn't documented, so its steps spread wide.
local HOLD_TIMES = {};
for tenths = 2, 20 do
	HOLD_TIMES[#HOLD_TIMES + 1] = tenths / 10; -- (divided: exactly the number "hold 0.6" saves)
end
local TURN_SPEEDS = { 0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 5, 7, 10, 15, 20 };

local panel;

local function Refresh()
	if not panel then
		return;
	end
	for key, check in pairs(panel.Checks) do
		check:SetChecked(ns.Setting(key));
	end
	for key, stepper in pairs(panel.Steppers) do
		stepper.Value:SetText(stepper.format(ns.Setting(key)));
	end
	panel.LeftStickNote:SetText(ns.CanTankTurn() and "" or "Not available on this client: the camera stick steers.");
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

local function WatchNavigation(frame)
	frame:SetScript("OnUpdate", function(self)
		local now = GetTime();
		if not self.lastUpdate or now - self.lastUpdate > GAP then
			self.needsScan = true;
		end
		self.lastUpdate = now;
		if self.needsScan and not InCombatLockdown() then
			self.needsScan = false;
			if SmartNavigation and SmartNavigation.RefreshButtonGroups then
				pcall(SmartNavigation.RefreshButtonGroups, SmartNavigation);
			end
		end
	end);
end

-- The next step up (delta 1) or down (-1) from a value, which a command may have set between two
-- steps; the end step past either end.
local function NextStep(steps, value, delta)
	local first, last = 1, #steps;
	if delta < 0 then
		first, last = last, first;
	end
	for i = first, last, delta do
		if (steps[i] - value) * delta > 1e-6 then
			return steps[i];
		end
	end
	return steps[last];
end

local function Create()
	local frame = CreateFrame("Frame");
	frame.Checks, frame.Steppers = {}, {};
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
	end
	local function Stepper(key, text, tooltip, steps, format)
		local top = Row();
		Text(text, "GameFontHighlight", x + 4, top - 6);
		local stepper = { format = format };
		for i, delta in ipairs({ -1, 1 }) do
			local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate");
			button:SetSize(32, 26);
			button:SetPoint("TOPLEFT", x + 180 + (i - 1) * 110, top);
			button:SetText(delta < 0 and "-" or "+");
			button:SetScript("OnClick", function()
				ns.SetOption(key, NextStep(steps, ns.Setting(key), delta));
			end);
			Describe(button, tooltip);
			stepper[delta < 0 and "Minus" or "Plus"] = button;
		end
		stepper.Value = Text("", "GameFontHighlight", x + 222, top - 6);
		frame.Steppers[key] = stepper;
	end

	Header("Steering");
	Check("enabled", "Steer the autorun",
		"Holding the autorun button turns steering on; a quick tap is a plain autorun (/autorunsteer on|off).");
	Stepper("holdTime", "Hold time", "How long to hold the autorun button before steering turns on.",
		HOLD_TIMES, function(seconds) return ("%.1f s"):format(seconds); end);
	Check("leftStick", "Steer with the left stick",
		"Left/right on the left stick turns your character instead of strafing, and the camera stick only "
		.. "moves the camera. Off: the camera stick steers. Forward or back on the left stick can still end the "
		.. "autorun. With autorun on the left stick click, a click while steering turns it off.");
	frame.LeftStickNote = Text("", "GameFontDisableSmall", x + 34, Row(20) + 6);
	Stepper("tankTurnSpeed", "Left stick turn speed",
		"How fast the left stick turns your character while steering. The game doesn't say what the numbers "
		.. "mean; try a few (/autorunsteer turnspeed <0.1-20>).",
		TURN_SPEEDS, function(speed) return ("%g"):format(speed); end);
	Header("Casting");
	Check("castTurn", "Turn with the camera stick while casting",
		"During a cast or channel the camera stick turns your character; turning doesn't interrupt a cast.");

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
