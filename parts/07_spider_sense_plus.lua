-- ===== SPIDER SENSE PLUS v3: launcher + esp / sense / focus, ledge-only perch marks =====
task.spawn(function()
	local env = (getgenv and getgenv()) or _G
	if env.SpiderPlusLoaded then return end
	env.SpiderPlusLoaded = true

	local Players = game:GetService("Players")
	local RS = game:GetService("RunService")
	local TS = game:GetService("TweenService")
	local UIS = game:GetService("UserInputService")
	local Haptic = game:GetService("HapticService")
	local LP = Players.LocalPlayer
	local cfg = _G.SpiderCfg

	local RED, BLUE = Color3.fromRGB(235, 55, 65), Color3.fromRGB(70, 170, 255)
	local PERCH_TIME, PLAYER_TIME, SENSE_RANGE, MAX_MARKS, AUTO_HIDE = 10, 3, 70, 10, 5
	local BG, OFF_BG, OFF_TXT, OFF_LINE = Color3.fromRGB(12, 12, 16), Color3.fromRGB(24, 24, 30), Color3.fromRGB(150, 150, 162), Color3.fromRGB(52, 52, 62)

	local sense, focus = false, false

	local gui = Instance.new("ScreenGui")
	gui.Name = "SpiderPlus"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true; gui.DisplayOrder = 50
	pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
	if not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
	local world = Instance.new("Folder"); world.Name = "SpiderPlusWorld"; world.Parent = workspace

	local function corner(o, r) local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r); c.Parent = o; return c end
	local function stroke(o, col, th, tr)
		local s = Instance.new("UIStroke"); s.Color = col; s.Thickness = th; s.Transparency = tr or 0
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; s.Parent = o; return s
	end

	-- ===== launcher (drag it anywhere, tap to open/close the panel, /spiderui hides it) =====
	local launcher = Instance.new("TextButton")
	launcher.Size = UDim2.fromOffset(38, 38); launcher.Position = UDim2.new(1, -52, 0.42, 0)
	launcher.AutoButtonColor = false; launcher.Text = "S"; launcher.Font = Enum.Font.Code; launcher.TextSize = 15
	launcher.TextColor3 = Color3.fromRGB(215, 215, 225); launcher.BackgroundColor3 = BG; launcher.BackgroundTransparency = 0.08
	launcher.BorderSizePixel = 0; launcher.Parent = gui
	stroke(launcher, Color3.fromRGB(55, 55, 60), 1, 0)
	local ind = Instance.new("Frame")
	ind.Size = UDim2.fromOffset(9, 9); ind.AnchorPoint = Vector2.new(1, 0); ind.Position = UDim2.new(1, 1, 0, -1)
	ind.BackgroundColor3 = RED; ind.BorderSizePixel = 0; ind.Visible = false; ind.Parent = launcher
	corner(ind, 5); stroke(ind, BG, 1.5, 0)

	-- ===== panel =====
	local panel = Instance.new("Frame")
	panel.Size = UDim2.fromOffset(190, 0); panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = Color3.fromRGB(15, 15, 17)
	panel.BorderSizePixel = 1; panel.BorderColor3 = Color3.fromRGB(55, 55, 60)
	panel.Active = true; panel.Visible = false; panel.Parent = gui
	local pscale = Instance.new("UIScale"); pscale.Parent = panel
	local lay = Instance.new("UIListLayout"); lay.Padding = UDim.new(0, 2); lay.SortOrder = Enum.SortOrder.LayoutOrder; lay.Parent = panel
	local head = Instance.new("TextLabel")
	head.Size = UDim2.new(1, 0, 0, 22); head.LayoutOrder = 0; head.BorderSizePixel = 0
	head.BackgroundColor3 = Color3.fromRGB(28, 28, 32); head.Text = "  spiderman"
	head.Font = Enum.Font.Code; head.TextSize = 14; head.TextColor3 = Color3.fromRGB(200, 200, 200)
	head.TextXAlignment = Enum.TextXAlignment.Left; head.Parent = panel

	local lastTouch, panelOpen = tick(), false
	local function touched() lastTouch = tick() end

	local function toggle(label, accent, order)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(1, 0, 0, 28); b.LayoutOrder = order; b.BackgroundTransparency = 1
		b.BorderSizePixel = 0; b.Font = Enum.Font.Code; b.TextSize = 14
		b.TextXAlignment = Enum.TextXAlignment.Left; b.Parent = panel
		local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 8); pad.Parent = b
		local api = { button = b }
		function api.set(on)
			b.Text = label .. ": " .. (on and "on" or "off")
			b.TextColor3 = on and Color3.fromRGB(120, 230, 130) or Color3.fromRGB(200, 200, 200)
		end
		api.set(false)
		return api
	end
	local espT, senseT, focusT = toggle("esp", RED, 1), toggle("sense", RED, 2), toggle("focus", BLUE, 3)
	local diveT = toggle("auto dive", Color3.fromRGB(255, 176, 64), 4)
	diveT.set(cfg.dive ~= false)
	_G.SpiderDiveSync = function() diveT.set(cfg.dive ~= false) end -- the dive button on screen keeps this toggle in sync

	local function layout(x, y)
		local vs = workspace.CurrentCamera.ViewportSize
		local ap = launcher.AbsolutePosition
		x, y = x or ap.X, y or ap.Y
		local right = x < vs.X / 2
		panel.AnchorPoint = Vector2.new(right and 0 or 1, 0)
		panel.Position = UDim2.fromOffset(right and x + 46 or x - 8, math.clamp(y, 4, vs.Y - 145))
	end
	local function setPanel(open)
		if open == panelOpen then return end
		panelOpen = open; touched()
		if open then
			layout(); pscale.Scale = 0.85; panel.Visible = true
			TS:Create(pscale, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		else
			TS:Create(pscale, TweenInfo.new(0.1), { Scale = 0.85 }):Play()
			task.delay(0.1, function() if not panelOpen then panel.Visible = false end end)
		end
	end

	local dragging, moved, dragStart, startPos, dragInput = false, false, nil, nil, nil
	launcher.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging, moved, dragInput = true, false, i
			dragStart, startPos = i.Position, launcher.AbsolutePosition
		end
	end)
	UIS.InputChanged:Connect(function(i)
		if dragging and (i == dragInput or i.UserInputType == Enum.UserInputType.MouseMovement) then
			local d = i.Position - dragStart
			if d.Magnitude > 8 then moved = true end
			if moved then
				local vs = workspace.CurrentCamera.ViewportSize
				local x, y = math.clamp(startPos.X + d.X, 4, vs.X - 42), math.clamp(startPos.Y + d.Y, 4, vs.Y - 42)
				launcher.Position = UDim2.fromOffset(x, y)
				if panelOpen then layout(x, y) end
				touched()
			end
		end
	end)
	UIS.InputEnded:Connect(function(i)
		if dragging and (i == dragInput or i.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = false
			if not moved then setPanel(not panelOpen) end
		end
	end)

	-- ===== spidey sense alert: small pill at the top (shows your picture if spidey_sense.png is in the workspace) =====
	local pill = Instance.new("Frame")
	pill.AnchorPoint = Vector2.new(0.5, 0); pill.Position = UDim2.new(0.5, 0, 0, 52); pill.Size = UDim2.fromOffset(200, 40)
	pill.BackgroundColor3 = BG; pill.BackgroundTransparency = 1; pill.BorderSizePixel = 0; pill.Visible = false; pill.Parent = gui
	corner(pill, 20)
	local pillStroke = stroke(pill, Color3.fromRGB(95, 95, 110), 1, 1)
	local pillImg = Instance.new("ImageLabel")
	pillImg.Size = UDim2.fromOffset(56, 32); pillImg.Position = UDim2.fromOffset(6, 4); pillImg.BackgroundTransparency = 1
	pillImg.ImageTransparency = 1; pillImg.ScaleType = Enum.ScaleType.Crop; pillImg.Parent = pill
	corner(pillImg, 8)
	local hasImg = false
	pcall(function()
		if isfile and getcustomasset and isfile("spidey_sense.png") then pillImg.Image = getcustomasset("spidey_sense.png"); hasImg = true end
	end)
	local pillTxt = Instance.new("TextLabel")
	pillTxt.BackgroundTransparency = 1; pillTxt.Font = Enum.Font.GothamBold; pillTxt.TextSize = 12
	pillTxt.TextColor3 = Color3.new(1, 1, 1); pillTxt.TextTransparency = 1; pillTxt.TextXAlignment = Enum.TextXAlignment.Left
	pillTxt.Size = hasImg and UDim2.new(1, -74, 1, 0) or UDim2.new(1, -28, 1, 0)
	pillTxt.Position = hasImg and UDim2.fromOffset(68, 0) or UDim2.fromOffset(14, 0); pillTxt.Parent = pill

	local toastId = 0
	local function toast(msg)
		toastId = toastId + 1
		local id = toastId
		pillTxt.Text = msg; pill.Visible = true
		pill.BackgroundTransparency = 0.1; pillStroke.Transparency = 0.2; pillTxt.TextTransparency = 0
		if hasImg then pillImg.ImageTransparency = 0 end
		pill.Position = UDim2.new(0.5, 0, 0, 42)
		TS:Create(pill, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.new(0.5, 0, 0, 52) }):Play()
		task.delay(1.7, function()
			if id ~= toastId then return end
			local ti = TweenInfo.new(0.35)
			TS:Create(pill, ti, { BackgroundTransparency = 1 }):Play()
			TS:Create(pillStroke, ti, { Transparency = 1 }):Play()
			TS:Create(pillTxt, ti, { TextTransparency = 1 }):Play()
			if hasImg then TS:Create(pillImg, ti, { ImageTransparency = 1 }):Play() end
			task.delay(0.4, function() if id == toastId then pill.Visible = false end end)
		end)
	end

	-- Smart auto-dodge: only reacts to fast, approaching threats while Spider-Sense is enabled.
	local buzz
	local lastDodge, dodgeBusy = 0, false
	local DODGE_COOLDOWN, DODGE_RANGE = 1.15, 17
	local function smartDodge(me, threatPos, threatVel, kind)
		if dodgeBusy or tick() - lastDodge < DODGE_COOLDOWN then return end
		local ch = LP.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		if not hum or not root or hum.Health <= 0 or hum.Sit then return end
		local offset = threatPos - root.Position
		local distance = offset.Magnitude
		if distance > DODGE_RANGE or distance < 0.1 then return end
		local toward = offset.Unit
		local closing = threatVel and threatVel:Dot(-toward) or 0
		if closing < 7 then return end

		-- Classify by attack height and approach angle; avoid interrupting an active swing/zip.
		local horizontal = Vector3.new(toward.X, 0, toward.Z)
		local forward = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		if horizontal.Magnitude > 0.05 and forward.Magnitude > 0.05 and horizontal.Unit:Dot(forward.Unit) < -0.25 then return end
		local move, label
		local relativeY = threatPos.Y - (root.Position.Y + 1.5)
		local side = Vector3.new(-toward.Z, 0, toward.X)
		if side.Magnitude < 0.05 then side = root.CFrame.RightVector end
		side = side.Unit
		local lowAttack = relativeY < -1.2
		local highAttack = relativeY > 2.8
		if highAttack then
			move, label = "duck", "DUCK"
		elseif lowAttack then
			move, label = "highjump", "HIGH JUMP"
		elseif kind == "player" and distance < 11 then
			move, label = "backflip", "BACKFLIP"
		elseif closing > 24 then
			move, label = "sideflip", "SIDE FLIP"
		else
			move, label = "sidezip", "SIDE ZIP"
		end

		lastDodge, dodgeBusy = tick(), true
		local velocity = root.AssemblyLinearVelocity
		if move == "duck" then
			local oldHip = hum.HipHeight
			hum.HipHeight = math.max(0, oldHip - 1.1)
			task.delay(0.42, function() if hum.Parent then hum.HipHeight = oldHip end end)
		elseif move == "highjump" then
			root.AssemblyLinearVelocity = Vector3.new(velocity.X, math.max(velocity.Y, 0) + 52, velocity.Z)
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		elseif move == "sidezip" then
			root.AssemblyLinearVelocity = velocity + side * 48 + (-toward) * 12
		elseif move == "backflip" then
			root.AssemblyLinearVelocity = velocity + (-toward) * 24 + Vector3.new(0, 34, 0)
			root.AssemblyAngularVelocity = root.CFrame.RightVector * 8
		elseif move == "sideflip" then
			root.AssemblyLinearVelocity = velocity + side * 30 + Vector3.new(0, 28, 0)
			root.AssemblyAngularVelocity = root.CFrame.LookVector * 8
		end
		buzz(0.9, "SPIDER-SENSE  ·  " .. label)
		task.delay(0.38, function() dodgeBusy = false end)
	end

	local function scanIncoming(me)
		local ch = LP.Character
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		if not root then return end
		-- First check other players: only a close, fast approach in the player's forward arc counts.
		for _, p in ipairs(Players:GetPlayers()) do
			local other = p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			local otherHum = p ~= LP and p.Character and p.Character:FindFirstChildOfClass("Humanoid")
			if other and otherHum and otherHum.Health > 0 then
				local delta = root.Position - other.Position
				local d = delta.Magnitude
				local towardMe = other.AssemblyLinearVelocity - root.AssemblyLinearVelocity
				if d <= DODGE_RANGE and d > 0.1 and towardMe:Dot(delta.Unit) > 8 then
					smartDodge(root, other.Position, towardMe, "player")
					return
				end
			end
		end
		-- Then inspect nearby moving parts with common projectile / hazard names.
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { ch, world }
		local ok, parts = pcall(function() return workspace:GetPartBoundsInRadius(root.Position, DODGE_RANGE, params) end)
		if not ok then return end
		local words = { "projectile", "bullet", "rocket", "missile", "fireball", "spike", "laser", "orb", "hazard", "damage" }
		for _, part in ipairs(parts) do
			if part:IsA("BasePart") and not part.Anchored then
				local name = part.Name:lower()
				local tagged = false
				for _, word in ipairs(words) do if name:find(word, 1, true) then tagged = true break end end
				if tagged then
					local delta = root.Position - part.Position
					local d = delta.Magnitude
					local v = part.AssemblyLinearVelocity - root.AssemblyLinearVelocity
					if d > 0.1 and v:Dot(delta.Unit) > 10 then smartDodge(root, part.Position, v, "projectile"); return end
				end
			end
		end
	end
	local lastBuzz = 0
	buzz = function(power, msg)
		if tick() - lastBuzz < 2.5 then return end
		lastBuzz = tick()
		pcall(function() -- roblox only exposes controller rumble; a phone may ignore this
			local d = Enum.UserInputType.Gamepad1
			if Haptic:IsVibrationSupported(d) and Haptic:IsMotorSupported(d, Enum.VibrationMotor.Small) then
				Haptic:SetMotor(d, Enum.VibrationMotor.Small, math.clamp(power, 0.2, 1))
				task.delay(0.25, function() pcall(function() Haptic:SetMotor(d, Enum.VibrationMotor.Small, 0) end) end)
			end
		end)
		if msg then toast(msg) end
	end

	-- ===== reticle =====
	local ret = Instance.new("Frame")
	ret.Size = UDim2.fromOffset(26, 26); ret.AnchorPoint = Vector2.new(0.5, 0.5); ret.Position = UDim2.fromScale(0.5, 0.5)
	ret.BackgroundTransparency = 1; ret.Visible = false; ret.Parent = gui
	corner(ret, 13)
	local retStroke = stroke(ret, Color3.new(1, 1, 1), 1.5, 0.15)
	local function retColor(c) retStroke.Color = c end -- the script already draws its own centre dot inside this ring

	-- ===== buttons =====
	espT.button.Activated:Connect(function()
		touched()
		if _G.SpiderSenseSet then _G.SpiderSenseSet(not cfg.sense) end
	end)
	senseT.button.Activated:Connect(function()
		touched(); sense = not sense; senseT.set(sense)
		toast(sense and "SPIDEY SENSE  ·  on" or "SPIDEY SENSE  ·  off")
	end)
	focusT.button.Activated:Connect(function()
		touched(); focus = not focus; focusT.set(focus); ret.Visible = focus
		retColor(Color3.new(1, 1, 1))
		if focus then task.delay(0.6, function() setPanel(false) end) end -- get the panel out of the way
	end)

	diveT.button.Activated:Connect(function()
		touched(); cfg.dive = not (cfg.dive ~= false); diveT.set(cfg.dive)
		pcall(function() writefile("spiderman_cfg.json", game:GetService("HttpService"):JSONEncode(cfg)) end)
	end)

	-- danger ping when someone enters range
	local near = {}
	Players.PlayerRemoving:Connect(function(player)
		near[player] = nil
	end)
	task.spawn(function()
		while task.wait(0.2) do
			if sense then
				local me = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
				if me then scanIncoming(me) end
				if me then
					local count, closest, fresh = 0, SENSE_RANGE, false
					for _, p in ipairs(Players:GetPlayers()) do
						local r = p ~= LP and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
						if r then
							local d = (r.Position - me.Position).Magnitude
							if d < SENSE_RANGE then
								count = count + 1; closest = math.min(closest, d)
								if not near[p] then near[p] = true; fresh = true end
							elseif d > SENSE_RANGE + 30 then near[p] = nil end
						end
					end
					if fresh then buzz(1.2 - closest / SENSE_RANGE, "SPIDEY SENSE  ·  " .. count .. " near") end
				end
			end
		end
	end)

	local function playerOf(part)
		local m = part:FindFirstAncestorOfClass("Model")
		while m do
			local p = Players:GetPlayerFromCharacter(m)
			if p then return p end
			m = m.Parent and m.Parent:FindFirstAncestorOfClass("Model")
		end
	end

	-- ===== player tag: outline + fading line + name/distance =====
	local tagged = {}
	local function tagPlayer(p)
		local ch = p.Character
		if not ch then return end
		local t = tagged[p]
		if t then t.untilT = tick() + PLAYER_TIME; return end
		local hl = Instance.new("Highlight")
		hl.FillTransparency = 1; hl.OutlineColor = RED; hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		hl.Adornee = ch; hl.Parent = world
		local ln = Instance.new("Frame")
		ln.AnchorPoint = Vector2.new(0.5, 0.5); ln.BackgroundColor3 = RED; ln.BorderSizePixel = 0; ln.Parent = gui
		local lbl = Instance.new("TextLabel")
		lbl.AnchorPoint = Vector2.new(0.5, 1); lbl.Size = UDim2.fromOffset(140, 16); lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 12; lbl.TextColor3 = Color3.new(1, 1, 1)
		lbl.TextStrokeTransparency = 0.5; lbl.Parent = gui
		tagged[p] = { hl = hl, ln = ln, lbl = lbl, untilT = tick() + PLAYER_TIME }
	end

	-- ===== perch marks: only real, free ledges / edges / thin tops =====
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude

	local function perchPoint(hit)
		local part = hit.Instance
		if not part:IsA("BasePart") or part:IsA("Terrain") or not part.CanCollide then return end
		local cf, size = part.CFrame, part.Size
		if cf.UpVector.Y < 0.95 or size.X > 400 or size.Z > 400 then return end
		local half = size / 2
		local l = cf:PointToObjectSpace(hit.Position)
		if hit.Normal.Y > 0.9 then -- top face: must be near an edge, or a thin beam / pole
			local dx, dz = half.X - math.abs(l.X), half.Z - math.abs(l.Z)
			if math.min(size.X, size.Z) < 5 then
				l = Vector3.new(l.X, half.Y, l.Z)
			elseif math.min(dx, dz) <= 3 then
				if dx < dz then l = Vector3.new(math.sign(l.X) * half.X, half.Y, l.Z)
				else l = Vector3.new(l.X, half.Y, math.sign(l.Z) * half.Z) end
			else return end
		elseif math.abs(hit.Normal.Y) < 0.25 then -- wall: only close to its top edge
			if half.Y - l.Y > 6 then return end
			l = Vector3.new(l.X, half.Y, l.Z)
		else return end
		local pos = cf:PointToWorldSpace(l)
		local hrp = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
		if hrp and pos.Y < hrp.Position.Y - 6 then return end -- not way below you
		-- blocked? need free space for a body on the spot (a bit inward from the edge)
		local inward = Vector3.new(part.Position.X - pos.X, 0, part.Position.Z - pos.Z)
		inward = inward.Magnitude > 0.1 and inward.Unit * 1.2 or Vector3.zero
		local op = OverlapParams.new()
		op.FilterType = Enum.RaycastFilterType.Exclude
		op.FilterDescendantsInstances = { LP.Character, world }
		for _, o in ipairs(workspace:GetPartBoundsInBox(CFrame.new(pos + inward + Vector3.new(0, 3, 0)), Vector3.new(2.2, 5.4, 2.2), op)) do
			if o ~= part and o.CanCollide then return end
		end
		-- and you must actually see the spot (nothing in front of it)
		local cp = workspace.CurrentCamera.CFrame.Position
		local tgt = pos + Vector3.new(0, 0.6, 0)
		local los = workspace:Raycast(cp, tgt - cp, rp)
		if los and (los.Position - tgt).Magnitude > 2.5 then return end
		return pos
	end

	local marks, markList = {}, {}
	local function killMark(m)
		if m.dying then return end
		m.dying = true; marks[m.key] = nil
		for i, v in ipairs(markList) do if v == m then table.remove(markList, i) break end end
		TS:Create(m.bb, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = UDim2.fromOffset(0, 0) }):Play()
		task.delay(0.3, function() m.pt:Destroy() end)
	end
	local function markPerch(pos)
		local key = math.floor(pos.X / 4) .. "," .. math.floor(pos.Y / 4) .. "," .. math.floor(pos.Z / 4)
		local m = marks[key]
		if m then m.untilT = tick() + PERCH_TIME; return end
		if #markList >= MAX_MARKS then killMark(markList[1]) end
		local pt = Instance.new("Part")
		pt.Anchored = true; pt.CanCollide = false; pt.CanQuery = false; pt.CanTouch = false
		pt.Transparency = 1; pt.Size = Vector3.one * 0.2; pt.Position = pos + Vector3.new(0, 0.6, 0); pt.Parent = world
		local bb = Instance.new("BillboardGui")
		bb.Size = UDim2.fromOffset(0, 0); bb.AlwaysOnTop = true; bb.Adornee = pt; bb.Parent = pt
		local ring = Instance.new("Frame")
		ring.AnchorPoint = Vector2.new(0.5, 0.5); ring.Position = UDim2.fromScale(0.5, 0.5); ring.Size = UDim2.fromScale(0.62, 0.62)
		ring.BackgroundTransparency = 1; ring.Parent = bb
		corner(ring, 20); stroke(ring, BLUE, 2, 0)
		local core = Instance.new("Frame")
		core.AnchorPoint = Vector2.new(0.5, 0.5); core.Position = UDim2.fromScale(0.5, 0.5); core.Size = UDim2.fromOffset(5, 5)
		core.BackgroundColor3 = BLUE; core.BorderSizePixel = 0; core.Parent = bb
		corner(core, 3)
		local pulse = Instance.new("Frame")
		pulse.AnchorPoint = Vector2.new(0.5, 0.5); pulse.Position = UDim2.fromScale(0.5, 0.5); pulse.Size = UDim2.fromScale(0.62, 0.62)
		pulse.BackgroundTransparency = 1; pulse.Parent = bb
		corner(pulse, 20)
		local ps = stroke(pulse, BLUE, 1.5, 0.2)
		local info = TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, -1)
		TS:Create(pulse, info, { Size = UDim2.fromScale(1, 1) }):Play()
		TS:Create(ps, info, { Transparency = 1 }):Play()
		TS:Create(bb, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(32, 32) }):Play()
		m = { pt = pt, bb = bb, untilT = tick() + PERCH_TIME, key = key }
		marks[key] = m; table.insert(markList, m)
	end

	-- ===== chat command: /spiderui hides or shows the launcher =====
	local lastCmd = 0
	local function toggleUi()
		if tick() - lastCmd < 0.4 then return end
		lastCmd = tick()
		launcher.Visible = not launcher.Visible
		if not launcher.Visible then setPanel(false) end
	end
	LP.Chatted:Connect(function(msg)
		if (tostring(msg):lower():gsub("^%s+", ""):gsub("%s+$", "")) == "/spiderui" then toggleUi() end
	end)
	pcall(function()
		local cmd = Instance.new("TextChatCommand")
		cmd.Name = "SpiderUiCommand"; cmd.PrimaryAlias = "/spiderui"
		cmd.Triggered:Connect(toggleUi)
		cmd.Parent = game:GetService("TextChatService")
	end)

	-- ===== main loop =====
	local acc = 0
	RS.RenderStepped:Connect(function(dt)
		local cam = workspace.CurrentCamera
		if not cam then return end
		local vs = cam.ViewportSize
		local now = tick()

		if espT.last ~= cfg.sense then espT.last = cfg.sense; espT.set(cfg.sense) end
		ind.Visible = (cfg.sense or sense or focus) and true or false
		ind.BackgroundColor3 = focus and BLUE or RED
		if panelOpen and now - lastTouch > AUTO_HIDE then setPanel(false) end

		if focus then
			acc = acc + dt
			if acc > 0.1 then
				acc = 0
				rp.FilterDescendantsInstances = { LP.Character, world }
				local ray = cam:ViewportPointToRay(vs.X / 2, vs.Y / 2)
				local hit = workspace:Raycast(ray.Origin, ray.Direction * 500, rp)
				local col = Color3.new(1, 1, 1)
				if hit then
					local p = playerOf(hit.Instance)
					if p and p ~= LP then
						tagPlayer(p); col = RED
					else
						local pos = perchPoint(hit)
						if pos then markPerch(pos); col = BLUE end
					end
				end
				retColor(col)
			end
		end

		for i = #markList, 1, -1 do
			if markList[i].untilT <= now then killMark(markList[i]) end
		end

		for p, t in pairs(tagged) do
			local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			local a = math.clamp(t.untilT - now, 0, 1)
			if not root or a <= 0 then
				t.hl:Destroy(); t.ln:Destroy(); t.lbl:Destroy(); tagged[p] = nil
			else
				t.hl.OutlineTransparency = 1 - a
				local v, on = cam:WorldToViewportPoint(root.Position)
				if on then
					local from, to = Vector2.new(vs.X / 2, vs.Y), Vector2.new(v.X, v.Y)
					local mid = (from + to) / 2
					t.ln.Visible = true
					t.ln.Size = UDim2.fromOffset((to - from).Magnitude, 1.5)
					t.ln.Position = UDim2.fromOffset(mid.X, mid.Y)
					t.ln.Rotation = math.deg(math.atan2(to.Y - from.Y, to.X - from.X))
					t.ln.BackgroundTransparency = 1 - a * 0.85
					t.lbl.Visible = true
					t.lbl.Position = UDim2.fromOffset(v.X, v.Y - 44)
					t.lbl.Text = string.format("%s  %dm", p.DisplayName, (root.Position - cam.CFrame.Position).Magnitude)
					t.lbl.TextTransparency = 1 - a
					t.lbl.TextStrokeTransparency = 1 - a * 0.5
				else
					t.ln.Visible = false; t.lbl.Visible = false
				end
			end
		end
	end)
end)
