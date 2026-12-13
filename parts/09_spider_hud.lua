-- ===== SPIDER-MAN HUD =====
do
 local cfg = _G.SpiderCfg
 local env = (getgenv and getgenv()) or _G
 local previous = env.SpiderHudRuntime
 if previous then
  if previous.connection then pcall(function() previous.connection:Disconnect() end) end
  if previous.gui then pcall(function() previous.gui:Destroy() end) end
 end
 local Players = game:GetService("Players")
 local RunService = game:GetService("RunService")
 local player = Players.LocalPlayer
 local gui = Instance.new("ScreenGui")
 gui.Name, gui.ResetOnSpawn, gui.IgnoreGuiInset = "SpiderManHUD", false, true
 pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
 if not gui.Parent then gui.Parent = player:WaitForChild("PlayerGui") end
 local panel = Instance.new("Frame")
 panel.AnchorPoint, panel.Position, panel.Size = Vector2.new(1,0), UDim2.new(1,-18,0,18), UDim2.fromOffset(168,64)
 panel.BackgroundColor3, panel.BackgroundTransparency, panel.BorderSizePixel = Color3.fromRGB(12,15,22), 0.28, 0
 panel.Parent = gui
 local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0,6); corner.Parent = panel
 local function label(y, size)
  local t=Instance.new("TextLabel"); t.BackgroundTransparency=1; t.Position=UDim2.fromOffset(8,y); t.Size=UDim2.new(1,-16,0,size)
  t.Font=Enum.Font.Code; t.TextSize=12; t.TextColor3=Color3.fromRGB(235,240,255); t.TextXAlignment=Enum.TextXAlignment.Left; t.Parent=panel; return t
 end
 local title=label(5,16); title.Text="SPIDER-MAN // STATUS"; title.TextColor3=Color3.fromRGB(255,80,80)
 local mode=label(24,14); local speed=label(40,14)
 local function set(on) cfg.spiderHud=on==true; panel.Visible=cfg.spiderHud end
 _G.SpiderHudSet=set
 set(cfg.spiderHud)
 local elapsed=0
 local updateConnection = RunService.Heartbeat:Connect(function(dt)
  if not gui or not gui.Parent then return end
  elapsed=elapsed+dt; if elapsed<0.12 then return end; elapsed=0
  local ch=player.Character; local root=ch and ch:FindFirstChild("HumanoidRootPart")
  local v=root and root.AssemblyLinearVelocity or Vector3.zero
  mode.Text="MODE  "..string.upper(tostring(_G.SpiderMode or "READY"))
  speed.Text=string.format("SPEED  %03d studs/s", math.floor(v.Magnitude+0.5))
 end)
 env.SpiderHudRuntime = { gui = gui, connection = updateConnection }
end
