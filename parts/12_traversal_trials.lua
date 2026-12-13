-- ===== TRAVERSAL TRIALS =====
-- Local checkpoint routes and time trials. No remotes or server-side effects.
do
    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")
    local UIS = game:GetService("UserInputService")
    local player = Players.LocalPlayer
    local env = (getgenv and getgenv()) or _G
    local previous = env.SpiderTraversalTrialRuntime
    if previous and previous.cleanup then pcall(previous.cleanup) end

    local data = env.SpiderTraversalTrialData or { route = {}, best = nil }
    env.SpiderTraversalTrialData = data
    data.route = type(data.route) == "table" and data.route or {}

    local runtime = {}
    env.SpiderTraversalTrialRuntime = runtime
    local connections = {}
    local markers = {}
    local gui, panel, statusLabel, timerLabel, progressLabel
    local recording, running, visible = false, false, false
    local startedAt, nextCheckpoint, bestTime = 0, 1, data.best
    local lastUi = 0

    local function rootPart()
        local character = player.Character
        return character and character:FindFirstChild("HumanoidRootPart")
    end

    local function formatTime(value)
        value = math.max(0, tonumber(value) or 0)
        return string.format("%02d:%05.2f", math.floor(value / 60), value % 60)
    end

    local function clearMarkers()
        for _, marker in ipairs(markers) do
            pcall(function() marker:Destroy() end)
        end
        table.clear(markers)
    end

    local function addMarker(position, index)
        local marker = Instance.new("Part")
        marker.Name = "SpiderTrialCheckpoint"
        marker.Shape = Enum.PartType.Ball
        marker.Size = Vector3.new(2.2, 2.2, 2.2)
        marker.Material = Enum.Material.Neon
        marker.Color = Color3.fromRGB(90, 220, 255)
        marker.Transparency = 0.12
        marker.Anchored = true
        marker.CanCollide = false
        marker.CanTouch = false
        marker.CanQuery = false
        marker.CFrame = CFrame.new(position)
        marker.Parent = workspace

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "CheckpointNumber"
        billboard.Size = UDim2.fromOffset(48, 24)
        billboard.StudsOffset = Vector3.new(0, 2.1, 0)
        billboard.AlwaysOnTop = true
        billboard.Parent = marker

        local label = Instance.new("TextLabel")
        label.Size = UDim2.fromScale(1, 1)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.Code
        label.TextSize = 16
        label.TextColor3 = Color3.new(1, 1, 1)
        label.TextStrokeTransparency = 0.25
        label.Text = tostring(index)
        label.Parent = billboard

        table.insert(markers, marker)
    end

    local function rebuildMarkers()
        clearMarkers()
        for index, position in ipairs(data.route) do
            if typeof(position) == "Vector3" then addMarker(position, index) end
        end
    end

    local function setStatus(message)
        if statusLabel then statusLabel.Text = message end
    end

    local function updateLabels(now)
        if not gui then return end
        timerLabel.Text = running and formatTime(now - startedAt) or (bestTime and ("BEST  " .. formatTime(bestTime)) or "BEST  --:--.--")
        progressLabel.Text = string.format("CHECKPOINT  %d / %d", running and math.min(nextCheckpoint - 1, #data.route) or 0, #data.route)
    end

    local function stopTrial(message)
        if not running then return end
        local elapsed = os.clock() - startedAt
        running = false
        if not bestTime or elapsed < bestTime then
            bestTime = elapsed
            data.best = elapsed
            setStatus("FINISHED  " .. formatTime(elapsed) .. "  - NEW BEST")
        else
            setStatus("FINISHED  " .. formatTime(elapsed))
        end
        updateLabels(os.clock())
    end

    local function startTrial()
        if recording then recording = false end
        if #data.route == 0 then
            setStatus("NO ROUTE  - record checkpoints first")
            return
        end
        if not rootPart() then
            setStatus("WAITING FOR CHARACTER")
            return
        end
        running = true
        nextCheckpoint = 1
        startedAt = os.clock()
        setStatus("GO  - hit each marker")
        updateLabels(startedAt)
    end

    local function addCheckpoint()
        if not recording then
            setStatus("PRESS RECORD BEFORE ADDING CHECKPOINTS")
            return
        end
        local root = rootPart()
        if not root then setStatus("WAITING FOR CHARACTER"); return end
        if #data.route >= 30 then setStatus("ROUTE FULL  - 30 CHECKPOINT LIMIT"); return end
        local position = root.Position
        local last = data.route[#data.route]
        if last and (position - last).Magnitude < 12 then
            setStatus("TOO CLOSE TO LAST CHECKPOINT")
            return
        end
        table.insert(data.route, position)
        addMarker(position, #data.route)
        setStatus("CHECKPOINT " .. #data.route .. " ADDED")
        updateLabels(os.clock())
    end

    local function setRecording(enabled)
        recording = enabled == true
        if recording then
            running = false
            table.clear(data.route)
            bestTime = nil
            data.best = nil
            clearMarkers()
            setStatus("RECORDING  - move, then add checkpoints")
        else
            setStatus(#data.route > 0 and ("ROUTE SAVED  - " .. #data.route .. " CHECKPOINTS") or "ROUTE EMPTY")
        end
        updateLabels(os.clock())
    end

    local function makeButton(parent, caption, position, callback)
        local button = Instance.new("TextButton")
        button.Size = UDim2.new(0.5, -6, 0, 28)
        button.Position = position
        button.BackgroundColor3 = Color3.fromRGB(34, 39, 46)
        button.BorderSizePixel = 0
        button.Font = Enum.Font.Code
        button.TextSize = 13
        button.TextColor3 = Color3.fromRGB(225, 232, 240)
        button.Text = caption
        button.AutoButtonColor = true
        button.Parent = parent
        button.Activated:Connect(callback)
        return button
    end

    local function buildGui()
        local playerGui = player:FindFirstChildOfClass("PlayerGui")
        if not playerGui then return end
        gui = Instance.new("ScreenGui")
        gui.Name = "SpiderTraversalTrials"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 90
        gui.Enabled = false
        gui.Parent = playerGui

        panel = Instance.new("Frame")
        panel.Size = UDim2.fromOffset(260, 174)
        panel.Position = UDim2.new(1, -276, 0, 100)
        panel.BackgroundColor3 = Color3.fromRGB(15, 17, 21)
        panel.BorderSizePixel = 1
        panel.BorderColor3 = Color3.fromRGB(55, 63, 72)
        panel.Parent = gui

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -16, 0, 24)
        title.Position = UDim2.fromOffset(8, 4)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.Code
        title.TextSize = 15
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.TextColor3 = Color3.fromRGB(235, 240, 245)
        title.Text = "TRAVERSAL TRIAL"
        title.Parent = panel

        statusLabel = Instance.new("TextLabel")
        statusLabel.Size = UDim2.new(1, -16, 0, 22)
        statusLabel.Position = UDim2.fromOffset(8, 29)
        statusLabel.BackgroundTransparency = 1
        statusLabel.Font = Enum.Font.Code
        statusLabel.TextSize = 11
        statusLabel.TextXAlignment = Enum.TextXAlignment.Left
        statusLabel.TextColor3 = Color3.fromRGB(155, 205, 225)
        statusLabel.Text = "RECORD A ROUTE TO BEGIN"
        statusLabel.Parent = panel

        timerLabel = Instance.new("TextLabel")
        timerLabel.Size = UDim2.new(0.5, -8, 0, 30)
        timerLabel.Position = UDim2.fromOffset(8, 53)
        timerLabel.BackgroundTransparency = 1
        timerLabel.Font = Enum.Font.Code
        timerLabel.TextSize = 18
        timerLabel.TextXAlignment = Enum.TextXAlignment.Left
        timerLabel.TextColor3 = Color3.fromRGB(245, 245, 245)
        timerLabel.Text = "BEST  --:--.--"
        timerLabel.Parent = panel

        progressLabel = Instance.new("TextLabel")
        progressLabel.Size = UDim2.new(0.5, -8, 0, 30)
        progressLabel.Position = UDim2.new(0.5, 0, 0, 53)
        progressLabel.BackgroundTransparency = 1
        progressLabel.Font = Enum.Font.Code
        progressLabel.TextSize = 11
        progressLabel.TextXAlignment = Enum.TextXAlignment.Right
        progressLabel.TextColor3 = Color3.fromRGB(175, 190, 205)
        progressLabel.Text = "CHECKPOINT  0 / 0"
        progressLabel.Parent = panel

        makeButton(panel, "RECORD / STOP", UDim2.fromOffset(8, 91), function()
            setRecording(not recording)
        end)
        makeButton(panel, "ADD CHECKPOINT", UDim2.new(0.5, 2, 0, 91), addCheckpoint)
        makeButton(panel, "START TRIAL", UDim2.fromOffset(8, 124), startTrial)
        makeButton(panel, "CLEAR ROUTE", UDim2.new(0.5, 2, 0, 124), function()
            recording, running = false, false
            table.clear(data.route)
            data.best = nil
            bestTime = nil
            clearMarkers()
            setStatus("ROUTE CLEARED")
            updateLabels(os.clock())
        end)

        local hint = Instance.new("TextLabel")
        hint.Size = UDim2.new(1, -16, 0, 16)
        hint.Position = UDim2.fromOffset(8, 154)
        hint.BackgroundTransparency = 1
        hint.Font = Enum.Font.Code
        hint.TextSize = 10
        hint.TextXAlignment = Enum.TextXAlignment.Left
        hint.TextColor3 = Color3.fromRGB(125, 135, 148)
        hint.Text = "F6 toggle panel   F7 add checkpoint   F8 start"
        hint.Parent = panel
        updateLabels(os.clock())
    end

    local function togglePanel()
        if not gui then buildGui() end
        if not gui then return end
        visible = not visible
        gui.Enabled = visible
        if visible then updateLabels(os.clock()) end
    end

    table.insert(connections, UIS.InputBegan:Connect(function(input, processed)
        if processed then return end
        if input.KeyCode == Enum.KeyCode.F6 then
            togglePanel()
        elseif input.KeyCode == Enum.KeyCode.F7 then
            if not visible then togglePanel() end
            addCheckpoint()
        elseif input.KeyCode == Enum.KeyCode.F8 then
            if not visible then togglePanel() end
            startTrial()
        end
    end))

    table.insert(connections, RunService.Heartbeat:Connect(function()
        if not running then return end
        local root = rootPart()
        if not root then
            running = false
            setStatus("TRIAL PAUSED  - CHARACTER UNAVAILABLE")
            return
        end
        local target = data.route[nextCheckpoint]
        if not target then stopTrial("FINISHED"); return end
        if (root.Position - target).Magnitude <= 9 then
            nextCheckpoint = nextCheckpoint + 1
            if nextCheckpoint > #data.route then
                stopTrial("FINISHED")
                return
            end
        end
        local now = os.clock()
        if now - lastUi >= 0.05 then
            lastUi = now
            updateLabels(now)
        end
    end))

    runtime.cleanup = function()
        running, recording = false, false
        for _, connection in ipairs(connections) do pcall(function() connection:Disconnect() end) end
        table.clear(connections)
        clearMarkers()
        if gui then gui:Destroy(); gui = nil end
        if _G.SpiderTraversalTrialToggle then _G.SpiderTraversalTrialToggle = nil end
    end

    _G.SpiderTraversalTrialToggle = togglePanel
    rebuildMarkers()
end
