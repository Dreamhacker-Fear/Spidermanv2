-- ===== SPIDERSENSE ESP (chat: /spideresp) =====
-- outline only (no fill), through walls. friends = green, everyone else = red. change the two colours below.
task.spawn(function()
	local env = (getgenv and getgenv()) or _G
	if env.SpiderSenseLoaded then return end
	env.SpiderSenseLoaded = true

	local FRIEND_COLOR = Color3.fromRGB(90, 255, 130)
	local OTHER_COLOR = Color3.fromRGB(255, 80, 80)

	local Players = game:GetService("Players")
	local LP = Players.LocalPlayer
	local cfg = _G.SpiderCfg

	local host = Instance.new("Folder")
	host.Name = "SpiderSense"
	pcall(function() host.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
	if not host.Parent then host.Parent = LP:WaitForChild("PlayerGui") end

	local marks, friends = {}, {}

	local function colorFor(p) return friends[p] and FRIEND_COLOR or OTHER_COLOR end

	local function checkFriend(p)
		if friends[p] ~= nil then return end
		friends[p] = false
		task.spawn(function() -- IsFriendsWith is a web call: never block on it
			local ok, res = pcall(function() return LP:IsFriendsWith(p.UserId) end)
			-- A friend lookup may finish after the player has already left.
			if p.Parent ~= Players then return end
			if ok and res then
				friends[p] = true
				if marks[p] then marks[p].OutlineColor = FRIEND_COLOR end
			end
		end)
	end

	local function clear(p)
		if marks[p] then marks[p]:Destroy() marks[p] = nil end
	end

	local function attach(p)
		if p == LP or not cfg.sense then return end
		local char = p.Character
		if not char then return end
		checkFriend(p)
		local hl = marks[p]
		if not hl then
			hl = Instance.new("Highlight")
			hl.Name = "Sense_" .. p.UserId
			hl.FillTransparency = 1 -- no fill, outline only
			hl.OutlineTransparency = 0
			hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			hl.Parent = host
			marks[p] = hl
		end
		hl.Adornee = char
		hl.OutlineColor = colorFor(p)
	end

	local function watch(p)
		if p == LP then return end
		p.CharacterAdded:Connect(function() task.wait() attach(p) end)
		p.CharacterRemoving:Connect(function() if marks[p] then marks[p].Adornee = nil end end)
		attach(p)
	end

	local function setOn(on)
		cfg.sense = on
		if on then
			for _, p in ipairs(Players:GetPlayers()) do attach(p) end
		else
			for p in pairs(marks) do clear(p) end
		end
		pcall(function() writefile("spiderman_cfg.json", game:GetService("HttpService"):JSONEncode(cfg)) end)
		pcall(say, "spidersense: " .. (on and "on" or "off"))
		if _G.SpiderSenseRedraw then pcall(_G.SpiderSenseRedraw) end
	end

	for _, p in ipairs(Players:GetPlayers()) do watch(p) end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(p) clear(p) friends[p] = nil end)

	-- friend list changes while you play
	pcall(function()
		LP.FriendStatusChanged:Connect(function(p, status)
			if status == Enum.FriendStatus.Friend then
				friends[p] = true
				if marks[p] then marks[p].OutlineColor = FRIEND_COLOR end
			elseif status == Enum.FriendStatus.NotFriend then
				friends[p] = false
				if marks[p] then marks[p].OutlineColor = OTHER_COLOR end
			end
		end)
	end)

	-- /spideresp (or /spidersense): works with legacy chat and the new TextChatService
	local last = 0
	local function toggle()
		if tick() - last < 0.4 then return end -- both chat systems can fire for one message
		last = tick()
		setOn(not cfg.sense)
	end
	LP.Chatted:Connect(function(msg)
		msg = (tostring(msg):lower():gsub("^%s+", ""):gsub("%s+$", ""))
		if msg == "/spideresp" or msg == "/spidersense" then toggle() end
	end)
	pcall(function()
		local cmd = Instance.new("TextChatCommand")
		cmd.Name = "SpiderEspCommand"
		cmd.PrimaryAlias = "/spideresp"
		cmd.SecondaryAlias = "/spidersense"
		cmd.Triggered:Connect(toggle)
		cmd.Parent = game:GetService("TextChatService")
	end)

	_G.SpiderSenseSet = setOn
	if cfg.sense then setOn(true) end -- was on last session
end)

