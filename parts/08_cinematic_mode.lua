-- ===== CINEMATIC CAMERA MODE =====
-- Camera-only effects: does not modify character movement, glide, or leap physics.
do
	local cfg = _G.SpiderCfg
	cfg.cinematic = cfg.cinematic == true
	cfg.cinematicShake = cfg.cinematicShake ~= false

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local player = Players.LocalPlayer
	local env = (getgenv and getgenv()) or _G
	local previous = env.SpiderCinematicRuntime
	if previous then
		if previous.characterConnection then pcall(function() previous.characterConnection:Disconnect() end) end
		if previous.stateConnection then pcall(function() previous.stateConnection:Disconnect() end) end
	end
	pcall(function() RunService:UnbindFromRenderStep("SpiderCinematicCamera") end)
	local runtime = {}
	env.SpiderCinematicRuntime = runtime
	local baseFov, lastAppliedFov
	local trackedHumanoid
	local stateConnection
	local fallingSpeed = 0
	local landingPulse = 0
	local clock = 0

	local function trackCharacter(character)
		if stateConnection then stateConnection:Disconnect(); stateConnection = nil end
		trackedHumanoid = character and character:FindFirstChildOfClass("Humanoid")
		if trackedHumanoid then
			stateConnection = trackedHumanoid.StateChanged:Connect(function(_, newState)
					if newState == Enum.HumanoidStateType.Landed then
						landingPulse = math.clamp(fallingSpeed / 95, 0, 1)
					end
				end)
		end
	end

	if player.Character then trackCharacter(player.Character) end
	runtime.stateConnection = stateConnection
	runtime.characterConnection = player.CharacterAdded:Connect(function(character)
		task.defer(function()
			trackCharacter(character)
			runtime.stateConnection = stateConnection
		end)
	end)

	_G.SpiderCinematicSet = function(enabled)
		cfg.cinematic = enabled == true
	end
	_G.SpiderCinematicShakeSet = function(enabled)
		cfg.cinematicShake = enabled == true
	end

	RunService:BindToRenderStep("SpiderCinematicCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		local camera = workspace.CurrentCamera
		if not camera then return end
		clock = clock + dt
		if not baseFov then
			baseFov = camera.FieldOfView
			lastAppliedFov = baseFov
		elseif lastAppliedFov and math.abs(camera.FieldOfView - lastAppliedFov) > 1.5 then
			-- Respect changes made by another camera effect or the player's camera settings.
			baseFov = camera.FieldOfView
		end

		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local velocity = root and root.AssemblyLinearVelocity or Vector3.zero
		local horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		local airborne = trackedHumanoid and trackedHumanoid.FloorMaterial == Enum.Material.Air
		if airborne and velocity.Y < 0 then
			fallingSpeed = math.max(fallingSpeed, -velocity.Y)
		elseif not airborne then
			fallingSpeed = 0
		end

		local active = cfg.cinematic == true
		local speedBlend = active and math.clamp((horizontalSpeed - 42) / 125, 0, 1) or 0
		local airBoost = active and airborne and speedBlend * 2.5 or 0
		local targetFov = math.clamp(baseFov + speedBlend * 13 + airBoost, 50, 95)
		camera.FieldOfView = camera.FieldOfView + (targetFov - camera.FieldOfView) * math.min(1, dt * 4.5)
		lastAppliedFov = camera.FieldOfView

		landingPulse = math.max(0, landingPulse - dt * 2.8)
		if active and cfg.cinematicShake ~= false then
			local speedShake = speedBlend * 0.002
			local impactShake = landingPulse * 0.012
			local amount = speedShake + impactShake
			if amount > 0.0001 then
				local x = math.sin(clock * 19) * amount
				local y = math.cos(clock * 23) * amount * 0.65
				camera.CFrame = camera.CFrame * CFrame.Angles(x, y, -x * 0.45)
			end
		end
	end)
end
