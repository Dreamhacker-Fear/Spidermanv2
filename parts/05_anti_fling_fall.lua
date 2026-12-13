-- ===== ANTI-FLING + ANTI-FALL =====
task.spawn(function()
	local env = (getgenv and getgenv()) or _G
	if env.ProtectionLoaded then return end
	env.ProtectionLoaded = true

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local Player = Players.LocalPlayer or Players:GetPropertyChangedSignal("LocalPlayer"):Wait() or Players.LocalPlayer

	local saved, savedHrp = nil, nil

	-- give the velocity back before the wallwalk reads it (it runs later, at Input + 1)
	RunService:BindToRenderStep("AntiFallRestore", Enum.RenderPriority.First.Value, function()
		if saved and savedHrp.Parent then
			local character = Player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if not (humanoid and (humanoid.Sit or humanoid.SeatPart)) then
				savedHrp.AssemblyLinearVelocity = saved
			end
		end
		saved = nil
	end)

	RunService.Heartbeat:Connect(function()
		-- anti-fling: stop other players' parts on your client
		for _, other in ipairs(_G.SpiderCfg.antifling and Players:GetPlayers() or {}) do
			if other ~= Player and other.Character then
				for _, part in ipairs(other.Character:GetChildren()) do
					if part:IsA("BasePart") then
						part.AssemblyLinearVelocity = Vector3.zero
						part.AssemblyAngularVelocity = Vector3.zero
					end
				end
			end
		end

		-- anti-fall: zero velocity only after every other Heartbeat script has run
		task.defer(function()
			local char = Player.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hum and (hum.Sit or hum.SeatPart) then
				saved, savedHrp = nil, nil
				return
			end
			if hrp and not saved and _G.SpiderCfg.antifall then
				saved, savedHrp = hrp.AssemblyLinearVelocity, hrp
				hrp.AssemblyLinearVelocity = Vector3.zero
			end
		end)
	end)
end)

