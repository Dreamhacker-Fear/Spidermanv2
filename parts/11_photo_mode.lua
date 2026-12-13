-- ===== PHOTO MODE =====
-- A local free camera for screenshots and exploring camera angles.
do
    local Players = game:GetService("Players")
    local UIS = game:GetService("UserInputService")
    local RunService = game:GetService("RunService")
    local player = Players.LocalPlayer
    local env = (getgenv and getgenv()) or _G
    local previous = env.SpiderPhotoModeRuntime

    if previous and previous.cleanup then
        pcall(previous.cleanup)
    end

    local runtime = {}
    env.SpiderPhotoModeRuntime = runtime

    local active = false
    local held = {}
    local cameraState
    local photoFov = 70
    local hintGui
    local cameraPosition = Vector3.zero
    local yaw, pitch = 0, 0
    local mouseDelta = Vector2.zero
    local connections = {}

    local function getCamera()
        return workspace.CurrentCamera
    end

    local function currentHumanoid()
        local character = player.Character
        return character and character:FindFirstChildOfClass("Humanoid")
    end

    local function stopPhotoMode(respawned)
        if not active then return end
        active = false
        table.clear(held)
        mouseDelta = Vector2.zero
        pcall(function() RunService:UnbindFromRenderStep("SpiderPhotoMode") end)

        local camera = getCamera()
        if camera then
            camera.CameraType = Enum.CameraType.Custom
            local subject = not respawned and cameraState and cameraState.subject
            if subject and subject.Parent then
                camera.CameraSubject = subject
            else
                camera.CameraSubject = currentHumanoid()
            end
            if not respawned and cameraState then
                camera.FieldOfView = cameraState.fov
            end
        end

        UIS.MouseBehavior = cameraState and cameraState.mouseBehavior or Enum.MouseBehavior.Default
        UIS.MouseIconEnabled = cameraState and cameraState.mouseIconEnabled ~= false
        cameraState = nil
        photoFov = 70
        if hintGui then hintGui:Destroy(); hintGui = nil end

        local cfg = _G.SpiderCfg
        if cfg then cfg.photoMode = false end
        if _G.SpiderPhotoModeRedraw then pcall(_G.SpiderPhotoModeRedraw) end
    end

    local function startPhotoMode()
        local camera = getCamera()
        if not camera then return false end

        cameraState = {
            subject = camera.CameraSubject,
            fov = camera.FieldOfView,
            mouseBehavior = UIS.MouseBehavior,
            mouseIconEnabled = UIS.MouseIconEnabled,
        }

        local x, y = camera.CFrame:ToOrientation()
        yaw, pitch = y, math.clamp(x, math.rad(-85), math.rad(85))
        cameraPosition = camera.CFrame.Position
        photoFov = camera.FieldOfView
        mouseDelta = Vector2.zero
        table.clear(held)
        active = true

        camera.CameraType = Enum.CameraType.Scriptable
        UIS.MouseBehavior = Enum.MouseBehavior.LockCenter
        UIS.MouseIconEnabled = false

        local playerGui = player:FindFirstChildOfClass("PlayerGui")
        if playerGui then
            hintGui = Instance.new("ScreenGui")
            hintGui.Name = "SpiderPhotoModeHint"
            hintGui.ResetOnSpawn = false
            hintGui.DisplayOrder = 100
            hintGui.Parent = playerGui

            local hint = Instance.new("TextLabel")
            hint.Name = "Controls"
            hint.AnchorPoint = Vector2.new(0.5, 1)
            hint.Position = UDim2.new(0.5, 0, 1, -28)
            hint.Size = UDim2.fromOffset(390, 30)
            hint.BackgroundColor3 = Color3.fromRGB(15, 15, 18)
            hint.BackgroundTransparency = 0.18
            hint.BorderSizePixel = 0
            hint.Font = Enum.Font.Code
            hint.TextSize = 13
            hint.TextColor3 = Color3.fromRGB(225, 230, 235)
            hint.Text = "PHOTO MODE   WASD move   Q/E up/down   SHIFT faster   WHEEL FOV   P exit"
            hint.Parent = hintGui
        end

        RunService:BindToRenderStep("SpiderPhotoMode", Enum.RenderPriority.Camera.Value + 2, function(dt)
            local currentCamera = getCamera()
            if not active or not currentCamera then return end
            dt = math.clamp(tonumber(dt) or 1 / 60, 0, 1 / 20)

            local delta = mouseDelta
            mouseDelta = Vector2.zero
            yaw = yaw - delta.X * 0.0025
            pitch = math.clamp(pitch - delta.Y * 0.0025, math.rad(-85), math.rad(85))

            local rotation = CFrame.fromOrientation(pitch, yaw, 0)
            local movement = Vector3.zero
            if held[Enum.KeyCode.W] then movement += Vector3.new(0, 0, -1) end
            if held[Enum.KeyCode.S] then movement += Vector3.new(0, 0, 1) end
            if held[Enum.KeyCode.A] then movement += Vector3.new(-1, 0, 0) end
            if held[Enum.KeyCode.D] then movement += Vector3.new(1, 0, 0) end
            if held[Enum.KeyCode.E] or held[Enum.KeyCode.Space] then movement += Vector3.new(0, 1, 0) end
            if held[Enum.KeyCode.Q] or held[Enum.KeyCode.LeftControl] then movement += Vector3.new(0, -1, 0) end

            if movement.Magnitude > 0 then
                local speed = (held[Enum.KeyCode.LeftShift] or held[Enum.KeyCode.RightShift]) and 90 or 32
                cameraPosition += rotation:VectorToWorldSpace(movement.Unit) * speed * dt
            end

            currentCamera.CFrame = CFrame.new(cameraPosition) * rotation
            currentCamera.FieldOfView = photoFov
        end)

        local cfg = _G.SpiderCfg
        if cfg then cfg.photoMode = true end
        if _G.SpiderPhotoModeRedraw then pcall(_G.SpiderPhotoModeRedraw) end
        return true
    end

    local function setPhotoMode(enabled)
        if enabled == true then
            if active then return end
            if not startPhotoMode() then return end
        else
            stopPhotoMode(false)
        end
    end

    table.insert(connections, UIS.InputBegan:Connect(function(input, processed)
        if processed then return end
        if input.KeyCode == Enum.KeyCode.P then
            setPhotoMode(not active)
            return
        end
        if active then held[input.KeyCode] = true end
    end))

    table.insert(connections, UIS.InputEnded:Connect(function(input)
        held[input.KeyCode] = nil
    end))

    table.insert(connections, UIS.InputChanged:Connect(function(input)
        if active and input.UserInputType == Enum.UserInputType.MouseMovement then
            mouseDelta += input.Delta
        elseif active and input.UserInputType == Enum.UserInputType.MouseWheel then
            photoFov = math.clamp(photoFov - input.Position.Z * 2, 25, 100)
        end
    end))

    table.insert(connections, player.CharacterAdded:Connect(function(character)
        if active then
            task.defer(function()
                stopPhotoMode(true)
                local humanoid = character:WaitForChild("Humanoid", 8)
                local camera = getCamera()
                if camera and humanoid then camera.CameraSubject = humanoid end
            end)
        end
    end))

    _G.SpiderPhotoModeSet = setPhotoMode
    runtime.cleanup = function()
        stopPhotoMode(true)
        for _, connection in ipairs(connections) do
            pcall(function() connection:Disconnect() end)
        end
        table.clear(connections)
        pcall(function() RunService:UnbindFromRenderStep("SpiderPhotoMode") end)
        if _G.SpiderPhotoModeSet == setPhotoMode then _G.SpiderPhotoModeSet = nil end
    end

    local cfg = _G.SpiderCfg
    if cfg then cfg.photoMode = false end
    if _G.SpiderPhotoModeRedraw then pcall(_G.SpiderPhotoModeRedraw) end
end
