-- ===== MENU =====
do
	local cfg = _G.SpiderCfg
	local UIS = game:GetService("UserInputService")
	local inputConnections = {}
	local function trackedSignal(signal)
		return { Connect = function(_, callback)
			local connection = signal:Connect(callback)
			table.insert(inputConnections, connection)
			return connection
		end }
	end
	local trackedInputChanged = trackedSignal(UIS.InputChanged)
	local trackedInputEnded = trackedSignal(UIS.InputEnded)
	local function disconnectInputConnections()
		for _, connection in ipairs(inputConnections) do pcall(function() connection:Disconnect() end) end
		table.clear(inputConnections)
	end
	local grey = Color3.fromRGB(200, 200, 200)
	local function new(class, parent, props)
		local o = Instance.new(class)
		o.BorderSizePixel = 0
		for k, v in pairs(props) do o[k] = v end
		o.Parent = parent
		return o
	end
	local function text(class, parent, str, size, pos)
		return new(class, parent, { Text = str, Size = size, Position = pos, BackgroundTransparency = 1,
			Font = Enum.Font.Code, TextSize = 14, TextColor3 = grey })
	end

	local panel = new("Frame", gui, { Size = UDim2.fromOffset(370, 440), Position = UDim2.fromOffset(12, 68),
		BackgroundColor3 = Color3.fromRGB(15, 15, 17), BorderSizePixel = 1,
		BorderColor3 = Color3.fromRGB(55, 55, 60), Active = true })
	local panelScale = new("UIScale", panel, { Scale = 1 })
	local bar = new("Frame", panel, { Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = Color3.fromRGB(28, 28, 32), Active = true })
	local title = text("TextLabel", bar, "spiderman", UDim2.new(1, -45, 1, 0), UDim2.fromOffset(8, 0))
	title.TextXAlignment = Enum.TextXAlignment.Left
	local close = text("TextButton", bar, "X", UDim2.fromOffset(20, 22), UDim2.new(1, -20, 0, 0))
	-- ===== tabs: move / look / sense =====
	local TABS = { "move", "look", "sense", "extra" }
	local TAB_H = { move = 274, look = 200, sense = 80, extra = 332 } -- content height of each tab (below the tab row)
	local ON_COL, TAB_OFF, TAB_ON = Color3.fromRGB(120, 230, 130), Color3.fromRGB(22, 22, 26), Color3.fromRGB(40, 40, 46)
	local navRail = new("Frame", panel, { Size = UDim2.new(0, 78, 1, -50), Position = UDim2.fromOffset(0, 50), BackgroundColor3 = Color3.fromRGB(19, 19, 22) })
	local navDivider = new("Frame", panel, { Size = UDim2.new(0, 1, 1, -50), Position = UDim2.fromOffset(78, 50), BackgroundColor3 = Color3.fromRGB(45, 45, 50) })
	local tabRow = new("Frame", panel, { Size = UDim2.new(0, 72, 0, 144), Position = UDim2.fromOffset(3, 56), BackgroundTransparency = 1 })
	local tabFrames, tabBtns = {}, {}
	for i, name in ipairs(TABS) do
		tabFrames[name] = new("ScrollingFrame", panel, { Size = UDim2.new(1, -90, 1, -58), Position = UDim2.fromOffset(84, 50),
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = Color3.fromRGB(120, 230, 130),
			ScrollingDirection = Enum.ScrollingDirection.Y, CanvasSize = UDim2.new(0, 0, 0, TAB_H[name]), Active = true, Visible = false })
		tabBtns[name] = new("TextButton", tabRow, { Size = UDim2.new(1, -4, 0, 29), Position = UDim2.fromOffset(2, (i - 1) * 34),
			Text = name, Font = Enum.Font.Code, TextSize = 14, TextColor3 = grey, BackgroundColor3 = TAB_OFF, AutoButtonColor = false })
	end
	local function row(parent, y, h)
		local b = text("TextButton", parent, "", UDim2.new(1, -16, 0, h or 26), UDim2.fromOffset(8, y))
		b.TextXAlignment = Enum.TextXAlignment.Left
		return b
	end

	-- tab: move
	local mv = tabFrames.move
	local glide = row(mv, 0)
	local airBtn = row(mv, 28)
	local zipBtn = row(mv, 56)
	local swingBtn = row(mv, 84)
	local diveBtnRow = row(mv, 112)
	local sprintBtnRow = row(mv, 140)
	Spider.trickBtn = row(mv, 168) -- auto tricks toggle
	local label = text("TextLabel", mv, "", UDim2.new(1, -80, 0, 26), UDim2.fromOffset(8, 196))
	label.TextXAlignment = Enum.TextXAlignment.Left
	local minus = text("TextButton", mv, "[-]", UDim2.fromOffset(32, 26), UDim2.new(1, -72, 0, 196))
	local plus = text("TextButton", mv, "[+]", UDim2.fromOffset(32, 26), UDim2.new(1, -38, 0, 196))

	-- reach slider: how far a full charge can throw you
	local REACH_MIN, REACH_MAX, REACH_STEP = 50, 2000, 25
	cfg.reach = math.clamp(tonumber(cfg.reach) or 1000, REACH_MIN, REACH_MAX)
	local reachLabel = text("TextLabel", mv, "", UDim2.new(1, -16, 0, 16), UDim2.fromOffset(8, 226))
	reachLabel.TextXAlignment = Enum.TextXAlignment.Left
	local hit = new("Frame", mv, { Size = UDim2.new(1, -16, 0, 26), Position = UDim2.fromOffset(8, 242),
		BackgroundTransparency = 1, Active = true }) -- tall touch area around the thin track
	local track = new("Frame", hit, { Size = UDim2.new(1, 0, 0, 6), AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0), BackgroundColor3 = Color3.fromRGB(45, 45, 52) })
	local fill = new("Frame", track, { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Color3.fromRGB(120, 230, 130) })
	local knob = new("Frame", track, { Size = UDim2.fromOffset(12, 18), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0), BackgroundColor3 = Color3.fromRGB(235, 235, 235) })
	local function drawReach()
		local a = (cfg.reach - REACH_MIN) / (REACH_MAX - REACH_MIN)
		fill.Size = UDim2.new(a, 0, 1, 0)
		knob.Position = UDim2.new(a, 0, 0.5, 0)
		reachLabel.Text = "reach: " .. cfg.reach .. " studs"
	end

	-- tab: look
	local lk = tabFrames.look
	local jumpLine = row(lk, 0)
	local vfxBtn = row(lk, 28)
	local fxBtn = text("TextButton", lk, "vfx options >", UDim2.new(1, -16, 0, 24), UDim2.fromOffset(8, 56))
	fxBtn.TextXAlignment = Enum.TextXAlignment.Left
	local fxPanel
	local fpBtn = row(lk, 84, 24)
	local themeBtn = row(lk, 112, 26)
	local cinematicBtn = row(lk, 140, 26)
	local shakeBtn = row(lk, 168, 26)

	-- tab: extra features
	local ex = tabFrames.extra
	local cornerBtn = row(ex, 0)
	local recoveryBtn = row(ex, 28)
	local impactBtn = row(ex, 56)
	local webLineBtn = row(ex, 84)
	local wallIdleBtn = row(ex, 112)
	local ceilingIdleBtn = row(ex, 140)
	local hudBtn = row(ex, 168)
	local blendBtn = row(ex, 196)
	local perchMarkBtn = row(ex, 224)
	local photoModeBtn = row(ex, 252)
	local trialBtn = row(ex, 280)

	-- tab: sense (spidersense ESP)
	local sn = tabFrames.sense
	local espBtn = row(sn, 0)
	local hint1 = text("TextLabel", sn, "chat: /spideresp", UDim2.new(1, -16, 0, 16), UDim2.fromOffset(8, 32))
	hint1.TextXAlignment = Enum.TextXAlignment.Left
	hint1.TextColor3 = Color3.fromRGB(130, 130, 138)
	local hint2 = text("TextLabel", sn, "green = friend, red = other", UDim2.new(1, -16, 0, 16), UDim2.fromOffset(8, 50))
	hint2.TextXAlignment = Enum.TextXAlignment.Left
	hint2.TextColor3 = Color3.fromRGB(130, 130, 138)

	local mini = text("TextButton", bar, "-", UDim2.fromOffset(20, 22), UDim2.new(1, -40, 0, 0))
	local small = false
	local currentTab = "move"
	local function fitPanel()
		local camera = workspace.CurrentCamera
		local viewport = camera and camera.ViewportSize or Vector2.new(800, 600)
		local inset = UIS:GetGuiInset()
		-- Keep the same layout and visual style, but scale the whole interface down
		-- on touch-sized screens instead of letting the fixed-pixel menu dominate.
		-- Phones get a deliberately smaller footprint; landscape is constrained by height too.
		-- Touch devices stay compact in both portrait and landscape; viewport width
		-- alone is unreliable because landscape phones report a wide pixel size.
		local phone = UIS.TouchEnabled
		local scale
		if phone then
			scale = viewport.Y < 430 and 0.54 or (viewport.Y < 600 and 0.58 or 0.62)
		else
			scale = viewport.X <= 600 and 0.76 or 1
		end
		panelScale.Scale = scale
		local panelW = math.max(220, math.min(370, (viewport.X - 16) / scale))
		local panelH = math.max(220, math.min(440, (viewport.Y - inset.Y - 16) / scale))
		local renderedW, renderedH = panelW * scale, panelH * scale
		local compact = viewport.X < 600 or panelW < 340
		local railW = compact and 60 or 78
		panel.Size = UDim2.fromOffset(panelW, small and 22 or panelH)
		local px = math.clamp(panel.Position.X.Offset, 8, math.max(8, viewport.X - renderedW - 8))
		local py = math.clamp(panel.Position.Y.Offset, inset.Y + 8, math.max(inset.Y + 8, viewport.Y - renderedH - 8))
		panel.Position = UDim2.fromOffset(px, py)
		navRail.Size = UDim2.new(0, railW, 1, -50)
		tabRow.Size = UDim2.new(0, railW - 6, 0, 144)
		for _, name in ipairs(TABS) do
			tabBtns[name].Size = UDim2.new(1, -4, 0, 29)
			tabFrames[name].Position = UDim2.fromOffset(railW + 6, 50)
			tabFrames[name].Size = UDim2.new(1, -railW - 12, 1, -58)
		end
		navDivider.Position = UDim2.fromOffset(railW, 50)
		if fxPanel and fxPanel.Parent then
			local fxScale = fxPanel:FindFirstChildOfClass("UIScale")
			if fxScale then fxScale.Scale = scale end
			local fw = math.min(190, (viewport.X - 16) / scale)
			local fh = math.min(262, (viewport.Y - inset.Y - 16) / scale)
			local renderedFxW = fw * scale
			local fx = px + renderedW + 8
			if fx + renderedFxW > viewport.X - 8 then fx = math.max(8, viewport.X - renderedFxW - 8) end
			local fy = math.clamp(py + 28 * scale, inset.Y + 8, math.max(inset.Y + 8, viewport.Y - fh * scale - 8))
			fxPanel.Size = UDim2.fromOffset(fw, fh)
			fxPanel.Position = UDim2.fromOffset(fx, fy)
		end
	end
	local function showTab(name)
		currentTab = name
		tabRow.Visible = not small
		for _, t in ipairs(TABS) do
			tabFrames[t].Visible = not small and t == name
			tabBtns[t].TextColor3 = t == name and ON_COL or grey
			tabBtns[t].BackgroundColor3 = t == name and TAB_ON or TAB_OFF
		end
		fitPanel()
	end
	local viewportConnection, cameraConnection
	local function bindViewport()
		if viewportConnection then viewportConnection:Disconnect() viewportConnection = nil end
		local camera = workspace.CurrentCamera
		if camera then viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitPanel) end
		fitPanel()
	end
	bindViewport()
	cameraConnection = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewport)
	for _, t in ipairs(TABS) do
		tabBtns[t].Activated:Connect(function() showTab(t) end)
	end
	mini.Activated:Connect(function()
		small = not small
		mini.Text = small and "+" or "-"
		showTab(currentTab)
	end)

	local function draw()
		glide.Text = "endless glide: " .. (cfg.endless and "on" or "off")
		glide.TextColor3 = cfg.endless and Color3.fromRGB(120, 230, 130) or grey
		jumpLine.Text = "jump line: " .. (cfg.jumpLine and "on" or "off")
		jumpLine.TextColor3 = cfg.jumpLine and Color3.fromRGB(120, 230, 130) or grey
		vfxBtn.Text = "vfx: " .. (cfg.vfx and "on" or "off")
		vfxBtn.TextColor3 = cfg.vfx and Color3.fromRGB(120, 230, 130) or grey
		label.Text = "height: " .. cfg.height
		drawReach()
		airBtn.Text = "air swing: " .. (cfg.airswing and "on" or "off")
		airBtn.TextColor3 = cfg.airswing and Color3.fromRGB(120, 230, 130) or grey
		zipBtn.Text = "double-tap to zip: " .. (cfg.doubleTapZip and "on" or "off")
		zipBtn.TextColor3 = cfg.doubleTapZip and Color3.fromRGB(120, 230, 130) or grey
		swingBtn.Text = "web swing button: " .. (cfg.webSwing and "on" or "off")
		swingBtn.TextColor3 = cfg.webSwing and Color3.fromRGB(120, 230, 130) or grey
		diveBtnRow.Text = "dive button: " .. (cfg.diveBtn ~= false and "on" or "off")
		diveBtnRow.TextColor3 = cfg.diveBtn ~= false and Color3.fromRGB(120, 230, 130) or grey
		sprintBtnRow.Text = "sprint button: " .. (cfg.sprintBtn ~= false and "on" or "off")
		sprintBtnRow.TextColor3 = cfg.sprintBtn ~= false and Color3.fromRGB(120, 230, 130) or grey
		Spider.trickBtn.Text = "auto tricks: " .. (cfg.autoTricks ~= false and "on" or "off")
		Spider.trickBtn.TextColor3 = cfg.autoTricks ~= false and Color3.fromRGB(120, 230, 130) or grey
		espBtn.Text = "spidersense esp: " .. (cfg.sense and "on" or "off")
		espBtn.TextColor3 = cfg.sense and Color3.fromRGB(120, 230, 130) or grey
		fpBtn.Text = "first person: " .. (cfg.fp and "on" or "off")
		fpBtn.TextColor3 = cfg.fp and Color3.fromRGB(120, 230, 130) or grey
		themeBtn.Text = "spiderman theme: " .. (cfg.theme and "on" or "off")
		themeBtn.TextColor3 = cfg.theme and Color3.fromRGB(120, 230, 130) or grey
		cinematicBtn.Text = "cinematic mode: " .. (cfg.cinematic and "on" or "off")
		cinematicBtn.TextColor3 = cfg.cinematic and Color3.fromRGB(120, 230, 130) or grey
		shakeBtn.Text = "cinematic shake: " .. (cfg.cinematicShake ~= false and "on" or "off")
		shakeBtn.TextColor3 = cfg.cinematicShake ~= false and Color3.fromRGB(120, 230, 130) or grey
		local function setRow(btn, label, key) btn.Text = label .. ": " .. (cfg[key] ~= false and "on" or "off"); btn.TextColor3 = cfg[key] ~= false and Color3.fromRGB(120, 230, 130) or grey end
		setRow(cornerBtn, "corner swing", "cornerSwing"); setRow(recoveryBtn, "dive recovery", "diveRecovery")
		setRow(impactBtn, "web surface impacts", "webImpact"); setRow(webLineBtn, "animated web lines", "animatedWebLines")
		setRow(wallIdleBtn, "wall idle", "wallIdle"); setRow(ceilingIdleBtn, "ceiling idle", "ceilingIdle")
		setRow(hudBtn, "spider-man HUD", "spiderHud"); setRow(blendBtn, "animation blending", "animBlend")
		setRow(perchMarkBtn, "mark perch points", "markPerchPoints")
		photoModeBtn.Text = "photo mode: " .. (cfg.photoMode and "on" or "off")
		photoModeBtn.TextColor3 = cfg.photoMode and ON_COL or grey
		pcall(function() writefile("spiderman_cfg.json", game:GetService("HttpService"):JSONEncode(cfg)) end)
	end
	local function lift(step)
		local old = cfg.height
		cfg.height = math.floor(math.clamp(old + step, -2, 5) * 10 + 0.5) / 10
		_G.SpidermanLift = cfg.height
		if Controller then
			for _, part in ipairs({ Controller.Collider, Controller.Floor }) do
				local w = part and part:FindFirstChild("LiftWeld")
				if w then w.C0 = w.C0 - Vector3.new(0, cfg.height - old, 0) end
			end
		end
		draw()
	end

	-- drag by the title bar (finger or mouse)
	local drag, from, start
	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			drag, from, start = input, input.Position, panel.Position
		end
	end)
	trackedInputChanged:Connect(function(input)
		if drag and (input == drag or input.UserInputType == Enum.UserInputType.MouseMovement) then
			local d = input.Position - from
			panel.Position = UDim2.new(start.X.Scale, start.X.Offset + d.X, start.Y.Scale, start.Y.Offset + d.Y)
			fitPanel()
		end
	end)
	trackedInputEnded:Connect(function(input)
		if input == drag or input.UserInputType == Enum.UserInputType.MouseButton1 then drag = nil end
	end)

	close.Activated:Connect(function()
		disconnectInputConnections()
		if viewportConnection then viewportConnection:Disconnect() end
		if cameraConnection then cameraConnection:Disconnect() end
		panel:Destroy()
		if fxPanel then fxPanel:Destroy(); fxPanel = nil end
	end)
	glide.Activated:Connect(function() cfg.endless = not cfg.endless draw() end)
	jumpLine.Activated:Connect(function() cfg.jumpLine = not cfg.jumpLine; if not cfg.jumpLine then hideArc() end; draw() end)
	vfxBtn.Activated:Connect(function() cfg.vfx = not cfg.vfx; draw() end)
	minus.Activated:Connect(function() lift(-0.1) end)
	plus.Activated:Connect(function() lift(0.1) end)

	-- slider input (finger or mouse); saves once when you let go
	local sdrag
	local function setReach(x)
		local a = math.clamp((x - hit.AbsolutePosition.X) / math.max(hit.AbsoluteSize.X, 1), 0, 1)
		cfg.reach = math.floor((REACH_MIN + a * (REACH_MAX - REACH_MIN)) / REACH_STEP + 0.5) * REACH_STEP
		drawReach()
	end
	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			sdrag = input
			setReach(input.Position.X)
		end
	end)
	trackedInputChanged:Connect(function(input)
		if sdrag and (input == sdrag or input.UserInputType == Enum.UserInputType.MouseMovement) then
			setReach(input.Position.X)
		end
	end)
	trackedInputEnded:Connect(function(input)
		if sdrag and (input == sdrag or input.UserInputType == Enum.UserInputType.MouseButton1) then
			sdrag = nil
			draw()
		end
	end)

	-- vfx options window: one switch per effect (the "vfx" button above stays the master switch)
	local FX_LIST = {
		{ "sparks", "charge sparks" }, { "rings", "charge rings" }, { "glow", "body glow" }, { "light", "glow light" },
		{ "focus", "focus tint" }, { "lines", "speed lines" }, { "trails", "wing trails" }, { "ghosts", "afterimages" },
		{ "web", "web thread" }, { "shock", "shock rings" }, { "dust", "dust puffs" }, { "landsparks", "land sparks" },
		{ "fov", "fov punch" }, { "shake", "cam shake" }, { "zoom", "focus zoom" },
		{ "dof", "focus blur" }, { "pulse", "heartbeat" }, { "ready", "ready pop" },
		{ "dpose", "dive pose" }, { "dtrails", "dive streaks" }, { "camdive", "dive camera" }, { "roll", "camera lean" },
	}
	cfg.fx = cfg.fx or {}
	local fdrag, ffrom, fstart
	trackedInputChanged:Connect(function(input)
		if fdrag and fxPanel and (input == fdrag or input.UserInputType == Enum.UserInputType.MouseMovement) then
			local d = input.Position - ffrom
			fxPanel.Position = UDim2.new(fstart.X.Scale, fstart.X.Offset + d.X, fstart.Y.Scale, fstart.Y.Offset + d.Y)
		end
	end)
	trackedInputEnded:Connect(function(input)
		if input == fdrag or input.UserInputType == Enum.UserInputType.MouseButton1 then fdrag = nil end
	end)
	local function openFx()
		if fxPanel and fxPanel.Parent then fxPanel:Destroy() fxPanel = nil return end
		fxPanel = new("Frame", gui, { Size = UDim2.fromOffset(190, 262),
			Position = UDim2.new(panel.Position.X.Scale, panel.Position.X.Offset + 380, panel.Position.Y.Scale, panel.Position.Y.Offset),
			BackgroundColor3 = Color3.fromRGB(15, 15, 17), BorderSizePixel = 1, BorderColor3 = Color3.fromRGB(55, 55, 60), Active = true })
		new("UIScale", fxPanel, { Scale = panelScale.Scale })
		fitPanel()
		local fbar = new("Frame", fxPanel, { Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = Color3.fromRGB(28, 28, 32), Active = true })
		local ftitle = text("TextLabel", fbar, "vfx options", UDim2.new(1, -30, 1, 0), UDim2.fromOffset(8, 0))
		ftitle.TextXAlignment = Enum.TextXAlignment.Left
		local fclose = text("TextButton", fbar, "X", UDim2.fromOffset(20, 22), UDim2.new(1, -20, 0, 0))
		fclose.Activated:Connect(function() if fxPanel then fxPanel:Destroy() fxPanel = nil end end)
		fbar.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				fdrag, ffrom, fstart = input, input.Position, fxPanel.Position
			end
		end)
		local allOn = text("TextButton", fxPanel, "[all on]", UDim2.new(0.5, -10, 0, 22), UDim2.fromOffset(8, 26))
		local allOff = text("TextButton", fxPanel, "[all off]", UDim2.new(0.5, -10, 0, 22), UDim2.new(0.5, 2, 0, 26))
		local list = new("ScrollingFrame", fxPanel, { Size = UDim2.new(1, -8, 1, -54), Position = UDim2.fromOffset(4, 52),
			BackgroundTransparency = 1, ScrollBarThickness = 4, CanvasSize = UDim2.new(0, 0, 0, (#FX_LIST + 1) * 26), Active = true })
		local FP_MODES = { "arms", "full", "off" }
		local fpBodyBtn = text("TextButton", list, "", UDim2.new(1, -8, 0, 24), UDim2.fromOffset(0, 0))
		fpBodyBtn.TextXAlignment = Enum.TextXAlignment.Left
		local function refreshFp()
			cfg.fpBody = cfg.fpBody or "arms"
			fpBodyBtn.Text = "fp body: " .. cfg.fpBody
			fpBodyBtn.TextColor3 = cfg.fpBody == "off" and grey or Color3.fromRGB(120, 230, 130)
		end
		fpBodyBtn.Activated:Connect(function()
			local i = table.find(FP_MODES, cfg.fpBody) or 1
			cfg.fpBody = FP_MODES[i % #FP_MODES + 1]
			refreshFp()
			draw()
		end)
		local rows = {}
		local function refresh()
			refreshFp()
			for _, r in ipairs(rows) do
				local on = cfg.fx[r.key] ~= false
				r.btn.Text = r.label .. ": " .. (on and "on" or "off")
				r.btn.TextColor3 = on and Color3.fromRGB(120, 230, 130) or grey
			end
		end
		for i, e in ipairs(FX_LIST) do
			local btn = text("TextButton", list, "", UDim2.new(1, -8, 0, 24), UDim2.fromOffset(0, i * 26))
			btn.TextXAlignment = Enum.TextXAlignment.Left
			rows[i] = { key = e[1], label = e[2], btn = btn }
			btn.Activated:Connect(function()
				cfg.fx[e[1]] = not (cfg.fx[e[1]] ~= false)
				refresh()
				draw()
			end)
		end
		allOn.Activated:Connect(function() for _, e in ipairs(FX_LIST) do cfg.fx[e[1]] = true end refresh() draw() end)
		allOff.Activated:Connect(function() for _, e in ipairs(FX_LIST) do cfg.fx[e[1]] = false end refresh() draw() end)
		refresh()
	end
	fxBtn.Activated:Connect(openFx)
	fpBtn.Activated:Connect(function() cfg.fp = not cfg.fp draw() end)
	themeBtn.Activated:Connect(function() cfg.theme = not cfg.theme; _G.SpiderTheme(cfg.theme); draw() end)
	cinematicBtn.Activated:Connect(function() cfg.cinematic = not cfg.cinematic; if _G.SpiderCinematicSet then _G.SpiderCinematicSet(cfg.cinematic) end; draw() end)
	shakeBtn.Activated:Connect(function() cfg.cinematicShake = not (cfg.cinematicShake ~= false); if _G.SpiderCinematicShakeSet then _G.SpiderCinematicShakeSet(cfg.cinematicShake) end; draw() end)
	local function toggleExtra(key) cfg[key] = not (cfg[key] ~= false); draw() end
	cornerBtn.Activated:Connect(function() toggleExtra("cornerSwing") end)
	recoveryBtn.Activated:Connect(function() toggleExtra("diveRecovery") end)
	impactBtn.Activated:Connect(function() toggleExtra("webImpact") end)
	webLineBtn.Activated:Connect(function() toggleExtra("animatedWebLines") end)
	wallIdleBtn.Activated:Connect(function() toggleExtra("wallIdle") end)
	ceilingIdleBtn.Activated:Connect(function() toggleExtra("ceilingIdle") end)
	hudBtn.Activated:Connect(function() toggleExtra("spiderHud"); if _G.SpiderHudSet then _G.SpiderHudSet(cfg.spiderHud) end end)
	blendBtn.Activated:Connect(function() toggleExtra("animBlend") end)
	perchMarkBtn.Activated:Connect(function() toggleExtra("markPerchPoints") end)
	photoModeBtn.Activated:Connect(function()
		cfg.photoMode = not (cfg.photoMode == true)
		if _G.SpiderPhotoModeSet then _G.SpiderPhotoModeSet(cfg.photoMode) end
		draw()
	end)
	_G.SpiderPhotoModeRedraw = draw
		trialBtn.Text = "traversal trials >"
		trialBtn.TextColor3 = grey
	trialBtn.Activated:Connect(function()
		if _G.SpiderTraversalTrialToggle then _G.SpiderTraversalTrialToggle() end
	end)
	airBtn.Activated:Connect(function() cfg.airswing = not cfg.airswing draw() end)
	zipBtn.Activated:Connect(function() cfg.doubleTapZip = not cfg.doubleTapZip draw() end)
	swingBtn.Activated:Connect(function() cfg.webSwing = not cfg.webSwing draw() end)
	diveBtnRow.Activated:Connect(function() cfg.diveBtn = not (cfg.diveBtn ~= false) draw() end)
	sprintBtnRow.Activated:Connect(function() cfg.sprintBtn = not (cfg.sprintBtn ~= false) draw() end)
		Spider.trickBtn.Activated:Connect(function() cfg.autoTricks = not (cfg.autoTricks ~= false) draw() end)
	espBtn.Activated:Connect(function()
		if _G.SpiderSenseSet then _G.SpiderSenseSet(not cfg.sense) end
		draw()
	end)
	_G.SpiderSenseRedraw = draw -- chat command keeps the button in sync
	Spider.onFpChanged = draw -- the camera script switches it off when you zoom out
	showTab("move")
	draw()
end

