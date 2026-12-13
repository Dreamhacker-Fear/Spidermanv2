-- ===== ANTI-FLING + ANTI-FALL =====
task.spawn(function()
	local env = (getgenv and getgenv()) or _G
	if env.ProtectionLoaded then return end
	env.ProtectionLoaded = true

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local Player = Players.LocalPlayer or Players:GetPropertyChangedSignal("LocalPlayer"):Wait() or Players.LocalPlayer

	local saved, savedHrp = nil, nil
	local tracked = {}

	-- Cache every BasePart in each other character. Descendant events keep the
	-- cache current without repeatedly walking every character every frame.
	local function clearCharacter(record)
		if record.added then record.added:Disconnect(); record.added = nil end
		if record.removing then record.removing:Disconnect(); record.removing = nil end
		table.clear(record.parts)
		record.character = nil
	end

	local function watchCharacter(record, character)
		clearCharacter(record)
		if not character then return end
		record.character = character
		for _, descendant in ipairs(character:GetDescendants()) do
			if descendant:IsA("BasePart") then
				record.parts[descendant] = true
			end
		end
		record.added = character.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("BasePart") then
				record.parts[descendant] = true
			end
		end)
		record.removing = character.DescendantRemoving:Connect(function(descendant)
			if descendant:IsA("BasePart") then
				record.parts[descendant] = nil
			end
		end)
	end

	local function trackPlayer(other)
		if other == Player or tracked[other] then return end
		local record = {parts = {}}
		tracked[other] = record
		record.characterAdded = other.CharacterAdded:Connect(function(character)
			watchCharacter(record, character)
		end)
		record.characterRemoving = other.CharacterRemoving:Connect(function()
			clearCharacter(record)
		end)
		if other.Character then
			watchCharacter(record, other.Character)
		end
	end

	local function untrackPlayer(other)
		local record = tracked[other]
		if not record then return end
		clearCharacter(record)
		if record.characterAdded then record.characterAdded:Disconnect() end
		if record.characterRemoving then record.characterRemoving:Disconnect() end
		tracked[other] = nil
	end

	for _, other in ipairs(Players:GetPlayers()) do
		trackPlayer(other)
	end
	Players.PlayerAdded:Connect(trackPlayer)
	Players.PlayerRemoving:Connect(untrackPlayer)

	-- Give velocity back before the wallwalk reads it (it runs later, at Input + 1).
	RunService:BindToRenderStep("AntiFallRestore", Enum.RenderPriority.First.Value, function()
		if saved and savedHrp and savedHrp.Parent then
			local character = Player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if not (humanoid and (humanoid.Sit or humanoid.SeatPart)) then
				savedHrp.AssemblyLinearVelocity = saved
			end
		end
		saved = nil
	end)

	RunService.Heartbeat:Connect(function()
		-- Anti-fling: stop every cached character part on this client.
		if _G.SpiderCfg and _G.SpiderCfg.antifling then
			for _, record in pairs(tracked) do
				for part in pairs(record.parts) do
					if part.Parent then
						part.AssemblyLinearVelocity = Vector3.zero
						part.AssemblyAngularVelocity = Vector3.zero
					else
						record.parts[part] = nil
					end
				end
			end
		end

		-- Anti-fall: zero velocity only after every other Heartbeat script has run.
		task.defer(function()
			local char = Player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hum and (hum.Sit or hum.SeatPart) then
				saved, savedHrp = nil, nil
				return
			end
			if hrp and not saved and _G.SpiderCfg and _G.SpiderCfg.antifall then
				saved, savedHrp = hrp.AssemblyLinearVelocity, hrp
				hrp.AssemblyLinearVelocity = Vector3.zero
			end
		end)
	end)
end)
