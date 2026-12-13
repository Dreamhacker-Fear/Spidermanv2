-- ===== PASSIVE DAMAGE SCANNER =====
-- Client-side observability only: never invokes remotes or reads Script.Source.
task.spawn(function()
    local env = (getgenv and getgenv()) or _G
    if env.SpiderDamageScannerLoaded then return end
    env.SpiderDamageScannerLoaded = true

    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")
    local LP = Players.LocalPlayer
    local RANGE = 120
    local MAX_LOGS = 80
    local running = false
    local connections = {}
    local tracked = {}
    local logs = {}
    local gui, panel, output, statusLabel, startButton
    local scanAccumulator = 0
    local humanoidConnection = nil

    local function disconnectAll()
        for _, connection in ipairs(connections) do
            pcall(function() connection:Disconnect() end)
        end
        table.clear(connections)
    end

    local function addLog(message, color)
        local stamp = os.date("%H:%M:%S")
        table.insert(logs, 1, {text = "[" .. stamp .. "] " .. tostring(message), color = color or Color3.fromRGB(205, 215, 230)})
        while #logs > MAX_LOGS do table.remove(logs) end
        if output then
            output:ClearAllChildren()
            local layout = Instance.new("UIListLayout")
            layout.Padding = UDim.new(0, 4)
            layout.SortOrder = Enum.SortOrder.LayoutOrder
            layout.Parent = output
            for index, entry in ipairs(logs) do
                local label = Instance.new("TextLabel")
                label.BackgroundTransparency = 1
                label.Size = UDim2.new(1, -8, 0, 28)
                label.Font = Enum.Font.Code
                label.TextSize = 12
                label.TextXAlignment = Enum.TextXAlignment.Left
                label.TextWrapped = true
                label.TextColor3 = entry.color
                label.Text = entry.text
                label.LayoutOrder = index
                label.Parent = output
            end
        end
    end

    local function setStatus(text, color)
        if statusLabel then
            statusLabel.Text = "STATUS: " .. text
            statusLabel.TextColor3 = color or Color3.fromRGB(170, 190, 210)
        end
    end

    local function getCharacter()
        return LP.Character
    end

    local function rootOf(model)
        return model and (model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart)
    end

    local function watchHumanoid(character)
        if humanoidConnection then
            pcall(function() humanoidConnection:Disconnect() end)
            humanoidConnection = nil
        end
        if not character or LP.Character ~= character then return end
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid then
            humanoid = character and character:WaitForChild("Humanoid", 8)
        end
        if not humanoid or not running or LP.Character ~= character then return end
        local previous = humanoid.Health
        humanoidConnection = humanoid.HealthChanged:Connect(function(health)
            if not running or LP.Character ~= character or not humanoid.Parent then return end
            local delta = health - previous
            if delta < -0.01 then
                addLog(string.format("LOCAL DAMAGE: -%.1f health (%.1f remaining)", -delta, health), Color3.fromRGB(255, 105, 105))
            elseif delta > 0.01 then
                addLog(string.format("LOCAL HEAL: +%.1f health (%.1f total)", delta, health), Color3.fromRGB(105, 235, 155))
            end
            previous = health
        end)
        addLog("Monitoring local Humanoid health.", Color3.fromRGB(115, 190, 255))
    end

    local function inspectNearby()
        local character = getCharacter()
        local root = rootOf(character)
        if not root then return end
        local found = {}
        local overlap = OverlapParams.new()
        overlap.FilterType = Enum.RaycastFilterType.Exclude
        overlap.FilterDescendantsInstances = {character}
        local nearbyParts = workspace:GetPartBoundsInRadius(root.Position, RANGE, overlap)
        local tokens = {"projectile", "rocket", "missile", "fireball", "spike", "hazard", "damage", "bullet", "orb", "laser"}
        for _, part in ipairs(nearbyParts) do
            if part:IsA("BasePart") then
                local candidate = part
                local ancestor = part.Parent
                local hazard = nil
                while ancestor and ancestor ~= workspace do
                    local ancestorName = string.lower(ancestor.Name)
                    for _, token in ipairs(tokens) do
                        if string.find(ancestorName, token, 1, true) then
                            hazard = ancestor
                            break
                        end
                    end
                    if hazard then break end
                    if ancestor:IsA("Model") then candidate = ancestor end
                    ancestor = ancestor.Parent
                end
                if not hazard then
                    local partName = string.lower(part.Name)
                    for _, token in ipairs(tokens) do
                        if string.find(partName, token, 1, true) then hazard = part break end
                    end
                end
                if hazard then
                    local distance = (part.Position - root.Position).Magnitude
                    local key = hazard:GetFullName()
                    found[key] = true
                    if not tracked[key] then
                        tracked[key] = os.clock()
                        local velocity = part.AssemblyLinearVelocity.Magnitude
                        addLog(string.format("NEARBY HAZARD: %s (%.0f studs, %.0f studs/s)", key, distance, velocity), Color3.fromRGB(255, 190, 100))
                    end
                end
            end
        end
        for _, other in ipairs(Players:GetPlayers()) do
            if other ~= LP and other.Character then
                local otherRoot = rootOf(other.Character)
                if otherRoot then
                    local offset = root.Position - otherRoot.Position
                    local distance = offset.Magnitude
                    if distance > 0.1 and distance <= 60 then
                        local closingSpeed = (otherRoot.AssemblyLinearVelocity - root.AssemblyLinearVelocity):Dot(offset.Unit)
                        local key = "player:" .. tostring(other.UserId)
                        if closingSpeed > 8 then
                            found[key] = true
                            if not tracked[key] then
                                tracked[key] = os.clock()
                                addLog(string.format("APPROACHING PLAYER: %s (%.0f studs, %.0f studs/s closing)", other.Name, distance, closingSpeed), Color3.fromRGB(255, 135, 120))
                            end
                        end
                    end
                end
            end
        end
        for key in pairs(tracked) do
            if not found[key] then tracked[key] = nil end
        end
    end
    local function inventoryRemotes()
        local count, samples = 0, {}
        for _, object in ipairs(game:GetDescendants()) do
            if object:IsA("RemoteEvent") or object:IsA("RemoteFunction") then
                count += 1
                if #samples < 12 then
                    table.insert(samples, object.ClassName .. " " .. object:GetFullName())
                end
            end
        end
        addLog(string.format("CLIENT-VISIBLE REMOTES: %d found (names only; none invoked).", count), Color3.fromRGB(175, 165, 255))
        for _, name in ipairs(samples) do addLog("REMOTE: " .. name, Color3.fromRGB(165, 165, 205)) end
        if count > #samples then addLog(string.format("...and %d more.", count - #samples)) end
    end

    local function stop()
        running = false
        disconnectAll()
        if humanoidConnection then
            pcall(function() humanoidConnection:Disconnect() end)
            humanoidConnection = nil
        end
        if startButton then startButton.Text = "START SCAN" end
        setStatus("STOPPED", Color3.fromRGB(235, 155, 110))
        addLog("Scanner stopped.", Color3.fromRGB(170, 180, 195))
    end

    local function start()
        if running then return end
        running = true
        table.clear(tracked)
        if startButton then startButton.Text = "STOP SCAN" end
        setStatus("SCANNING", Color3.fromRGB(105, 235, 155))
        addLog("Scanner started. Range: " .. RANGE .. " studs.", Color3.fromRGB(105, 235, 155))
        watchHumanoid(getCharacter())
        table.insert(connections, LP.CharacterAdded:Connect(function(character)
            if humanoidConnection then
                pcall(function() humanoidConnection:Disconnect() end)
                humanoidConnection = nil
            end
            task.wait(0.5)
            if running and LP.Character == character then watchHumanoid(character) end
        end))
        table.insert(connections, LP.CharacterRemoving:Connect(function(character)
            if LP.Character == character and humanoidConnection then
                pcall(function() humanoidConnection:Disconnect() end)
                humanoidConnection = nil
            end
        end))
        scanAccumulator = 0
        table.insert(connections, RunService.Heartbeat:Connect(function(dt)
            if not running then return end
            scanAccumulator += dt
            if scanAccumulator >= 1.5 then
                scanAccumulator = 0
                local ok, err = pcall(inspectNearby)
                if not ok then addLog("World scan warning: " .. tostring(err), Color3.fromRGB(255, 150, 100)) end
            end
        end))
        inventoryRemotes()
    end

    local function makeButton(parent, text, position, size, color)
        local button = Instance.new("TextButton")
        button.Position = position
        button.Size = size
        button.BackgroundColor3 = color
        button.BorderSizePixel = 0
        button.Font = Enum.Font.GothamBold
        button.TextSize = 12
        button.TextColor3 = Color3.new(1, 1, 1)
        button.Text = text
        button.Parent = parent
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 7)
        corner.Parent = button
        return button
    end

    local function buildUI()
        local parent
        pcall(function() parent = (gethui and gethui()) or game:GetService("CoreGui") end)
        if not parent then parent = LP:WaitForChild("PlayerGui") end
        gui = Instance.new("ScreenGui")
        gui.Name = "SpiderDamageScanner"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 80
        gui.Parent = parent

        panel = Instance.new("Frame")
        panel.Size = UDim2.fromOffset(360, 310)
        panel.Position = UDim2.new(0, 24, 0.5, -155)
        panel.BackgroundColor3 = Color3.fromRGB(15, 18, 26)
        panel.BorderSizePixel = 0
        panel.Parent = gui
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 12)
        corner.Parent = panel
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(65, 125, 190)
        stroke.Transparency = 0.2
        stroke.Parent = panel

        local title = Instance.new("TextLabel")
        title.BackgroundTransparency = 1
        title.Position = UDim2.fromOffset(14, 8)
        title.Size = UDim2.new(1, -28, 0, 28)
        title.Font = Enum.Font.GothamBold
        title.TextSize = 16
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.TextColor3 = Color3.fromRGB(225, 240, 255)
        title.Text = "SPIDER DAMAGE SCANNER"
        title.Parent = panel

        statusLabel = Instance.new("TextLabel")
        statusLabel.BackgroundTransparency = 1
        statusLabel.Position = UDim2.fromOffset(14, 37)
        statusLabel.Size = UDim2.new(1, -28, 0, 20)
        statusLabel.Font = Enum.Font.Code
        statusLabel.TextSize = 11
        statusLabel.TextXAlignment = Enum.TextXAlignment.Left
        statusLabel.Text = "STATUS: STOPPED"
        statusLabel.TextColor3 = Color3.fromRGB(235, 155, 110)
        statusLabel.Parent = panel

        startButton = makeButton(panel, "START SCAN", UDim2.fromOffset(14, 64), UDim2.fromOffset(150, 30), Color3.fromRGB(25, 115, 75))
        startButton.MouseButton1Click:Connect(function()
            if running then stop() else start() end
        end)
        local clearButton = makeButton(panel, "CLEAR LOG", UDim2.fromOffset(174, 64), UDim2.fromOffset(82, 30), Color3.fromRGB(55, 65, 85))
        clearButton.MouseButton1Click:Connect(function()
            table.clear(logs)
            addLog("Log cleared.")
        end)
        local closeButton = makeButton(panel, "CLOSE", UDim2.fromOffset(266, 64), UDim2.fromOffset(80, 30), Color3.fromRGB(125, 55, 60))
        closeButton.MouseButton1Click:Connect(function()
            stop()
            gui:Destroy()
            gui = nil
            panel = nil
            output = nil
            statusLabel = nil
            startButton = nil
        end)

        output = Instance.new("ScrollingFrame")
        output.Position = UDim2.fromOffset(14, 104)
        output.Size = UDim2.new(1, -28, 1, -118)
        output.BackgroundColor3 = Color3.fromRGB(9, 11, 17)
        output.BorderSizePixel = 0
        output.ScrollBarThickness = 4
        output.CanvasSize = UDim2.new()
        output.AutomaticCanvasSize = Enum.AutomaticSize.Y
        output.Parent = panel
        local outputCorner = Instance.new("UICorner")
        outputCorner.CornerRadius = UDim.new(0, 8)
        outputCorner.Parent = output
        addLog("Ready. Start scan to monitor local health and nearby named hazards.", Color3.fromRGB(150, 185, 220))
    end

    local ok, err = pcall(buildUI)
    if not ok then
        env.SpiderDamageScannerLoaded = nil
        warn("[Spider Damage Scanner] UI failed: " .. tostring(err))
        return
    end
end)
