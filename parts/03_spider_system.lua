	local SHORT_LAND_DIST = 25 -- leaps that cover less than this (studs) cut the landing pose dead on touchdown
	local SHORT_DROP = 35      -- falls (swing / flip / glide-fold) shorter than this (studs) cut it too
	local SHORT_TILT = 0       -- body tilt on short leaps (0 = none, 1 = full tilt like a long leap)
	local HOLD_MIN = 0.35      -- shorter than this = normal hop
	local REACH_EASE = 2       -- how the dot follows the charge bar: 1 = in step with the bar, 2 = slower start, faster end
	local FLIP_TIME = 0.85     -- how long the backflip takes (higher = slower); afterwards the normal fall pose takes over
	local FLIP_LAND_MIN = 40   -- after a wall flip, the landing pose only plays if you fall at least this many studs
	local LOOK_MIN_SCALE = 0.15 -- look sensitivity at full charge (1 = normal, lower = slower)

	-- glide (in the air after a leap: push the stick to steer, hold jump to glide)
	local GLIDE_MIN_HEIGHT = 15       -- studs above the ground you need before a glide can start
	local GLIDE_DELAY = 0.25          -- seconds after the leap starts before you can take over
	local GLIDE_START_MIN = 45        -- studs/s: slowest speed a glide can start with
	local GLIDE_START_MAX = 85        -- studs/s: fastest speed a glide can start with
	local GLIDE_FULL_SPEED = 70       -- at or above this speed you get full lift
	local GLIDE_STALL_SPEED = 22      -- below this speed the lift is gone and you drop
	local GLIDE_CLIMB = 28            -- studs/s upward at full lift
	local GLIDE_SINK = 14             -- studs/s downward right before the stall
	local GLIDE_DECAY = 8             -- studs/s of speed lost per second while holding jump (higher = shorter glide)
	local GLIDE_DRAG = 2.5            -- studs/s of speed lost per second while NOT holding jump
	local GLIDE_TURN = math.rad(110)  -- turn speed in rad/s with the stick fully pushed
	local GLIDE_TILT_MAX = math.rad(65) -- how far the body tilts up / down while gliding
	local GLIDE_TILT_SIGN = 1         -- the glide animation is already flat; flip to -1 if looking up tilts you DOWN
	local GLIDE_TILT_REF = 30         -- vertical speed (studs/s) that gives the full tilt
	local IDLE_DELAY = 3     -- seconds standing still before the ceiling idle
	local idleSince = nil
	local HEAD_LIFT = -3.4      -- how far the flipped body moves toward the ceiling
	local HAZARD_WORDS = { "lava", "kill", "death", "deadly", "damage", "spike", "acid", "hazard", "magma", "laser", "void", "trap" }
	local UP = Vector3.new(0, 1, 0)

	local tracks = {}
	local state = "none" -- none | charging | leaping
	local perchCharge = false -- started charging while perched: stay on the perch, keep the perch pose
	local chargeStart, leapStart = 0, 0
	local preLandPlayed = false
	local slipFall, slipFallStart = false, 0 -- any non-leap fall (swing, flip, trick, glide fold, slip, point launch): the landing pose only plays after touchdown
	local needRelease = false
	local freeFall, freeFallStart = false, 0 -- reached the dot in the air: keep the air pose until something solid is under you
	local hbConn = nil
	local aimTimer = 0
	local lastPlan, leapPlan = nil, nil
	local notifyFn = function() end
	local extraForce, extraAtt = nil, nil
	local flip, flipTarget, flipJoint, flipC0 = 0, false, nil, nil
	local flipProp = "C0"
	local dive, bodyYaw, bodyPitch, bodyDirty = 0, 0, 0, false
	local bodyRoll = 0 -- dive banking
	local crouchV = 0 -- charge crouch (code-driven, no animation)
	local chargeSpeed = 1 -- Leap animation speed; drops every loop while charging
	local glideSpeed, glideDir, glideStart = 0, Vector3.new(0, 0, -1), 0
	local glideFromLeap = false -- the glide came out of a charged leap: it gets the landing stance PRELAND_TIME before touchdown
	local glideLift, glideStalled, glideNormal = false, false, nil
	local leapStick0 = Vector3.new(0, 0, 0) -- stick position when the leap started
	local DIVE_MAX = math.rad(170)
	local atan2 = math.atan2 or function(y, x)
		if x > 0 then return math.atan(y / x)
		elseif x < 0 then return math.atan(y / x) + (y >= 0 and math.pi or -math.pi)
		elseif y > 0 then return math.pi / 2
		elseif y < 0 then return -math.pi / 2 end
		return 0
	end
	Spider.session = 0
	Spider.leapActive = false
	Spider.curUp = UP
	Spider.focusUpdate = function() end

	function Spider.setNotify(f) notifyFn = f end

	-- flight time grows with distance (higher numbers = slower leap)
	local function flightTime(dist)
		if dist > 330 then return 3.2 + (dist - 330) / 400 end
		if dist < SHORT_LEAP then return math.clamp(0.3 + dist / 100, 0.45, 0.7) end -- tiny charge: quick hop, not a 0.7s float
		return math.clamp(0.45 + dist / 120, 0.7, 3.2)
	end

	---------------- animations ----------------
	local function applyId(animator, animId, looped)
		local a = Instance.new("Animation")
		a.AnimationId = animId
		local ok, tr = pcall(function() return animator:LoadAnimation(a) end)
		if not ok or not tr then return nil end
		tr.Priority = Enum.AnimationPriority.Action4
		tr.Looped = looped
		return tr
	end

	local function register(name, tr)
		tracks[name] = tr
		if name == "charge" then
			-- every time the Leap animation loops it gets slower
			tr.DidLoop:Connect(function()
				chargeSpeed = math.max(0.1, chargeSpeed * 0.7)
				tr:AdjustSpeed(chargeSpeed)
			end)
		end
	end

	local function loadInto(animator, name, id, looped, session)
		if not id then return end
		task.spawn(function()
			if session ~= Spider.session or not animator.Parent then return end
			local tr = applyId(animator, "rbxassetid://" .. tostring(id), looped)
			if tr then
				local waited = 0
				while tr.Length == 0 and waited < 3 and session == Spider.session and animator.Parent do
					waited = waited + 0.1
					task.wait(0.1)
				end
				-- A respawn can invalidate this load while the asset is still resolving.
				-- Never leave a track from the previous character behind.
				if session ~= Spider.session or not animator.Parent then
					pcall(function() tr:Stop(0); tr:Destroy() end)
					return
				end
				if tr.Length > 0 then
					register(name, tr)
					return
				end
				pcall(function() tr:Stop(0); tr:Destroy() end)
			end
			-- fallback: a catalog id is not always the animation asset id
			if session ~= Spider.session or not animator.Parent then return end
			local okG, objs = pcall(function() return game:GetObjects("rbxassetid://" .. tostring(id)) end)
			if session ~= Spider.session or not animator.Parent then
				if okG and objs then for _, stale in ipairs(objs) do pcall(function() stale:Destroy() end) end end
				return
			end
			local obj = okG and objs and objs[1]
			if obj and not (obj:IsA("Animation") or obj:IsA("KeyframeSequence")) then
				obj = obj:FindFirstChildWhichIsA("Animation", true) or obj:FindFirstChildWhichIsA("KeyframeSequence", true)
			end
			local newId = nil
			if obj then
				if obj:IsA("Animation") then
					newId = obj.AnimationId
				elseif obj:IsA("KeyframeSequence") then
					local okR, hash = pcall(function()
						return game:GetService("KeyframeSequenceProvider"):RegisterKeyframeSequence(obj)
					end)
					if okR then newId = hash end
				end
			end
			if okG and objs then for _, loaded in ipairs(objs) do pcall(function() loaded:Destroy() end) end end
			if session ~= Spider.session or not animator.Parent then return end
			if newId then
				local tr2 = applyId(animator, newId, looped)
				if tr2 then
					if session == Spider.session and animator.Parent then register(name, tr2); return end
					pcall(function() tr2:Stop(0); tr2:Destroy() end)
					return
				end
			end
			if session == Spider.session then notifyFn(name .. " animation did not load") end
		end)
	end

	Spider.wanted = {}
	-- plays the landing pose once; if something interrupts it, it resumes instead of restarting
	function Spider.landOnce(t)
		if t.IsPlaying then return end
		Spider.landStart = Spider.landStart or tick()
		local done = tick() - Spider.landStart
		if done > 0.05 and done >= t.Length - 0.1 then return end
		t:Play(0.2)
		t.TimePosition = done
	end

	local function play(name, speed)
		Spider.wanted[name] = speed or 1
	end

	local function stop(name)
		Spider.wanted[name] = nil
	end

	-- kills the landing pose with NO fade: the default animation takes over on the same frame
	function Spider.cutLand()
		Spider.wanted.preLand = nil
		Spider.linger = 0
		Spider.landStart = nil
		local t = tracks.preLand
		if t and t.IsPlaying then t:Stop(0) end
	end

	-- highest first: only ONE of these is ever playing
	local POSE_ORDER = { "wallFlip", "swing", "preLand", "landIdle", "glide", "air", "jump",
		"wallCharge", "charge", "perch", "wallIdle", "ceilingIdle" }
	function Spider.resolvePose()
		local pick
		for _, name in ipairs(POSE_ORDER) do
			if Spider.wanted[name] and tracks[name] then pick = name break end
		end
		if not pick and tracks.preLand and tick() < (Spider.linger or 0) then pick = "preLand" end
		local fade = _G.SpiderCfg.animBlend == false and 0.04 or (tick() < (Spider.fadeUntil or 0) and 0.06 or 0.16) -- smooth short crossfades
		for name, t in pairs(tracks) do
			if name ~= pick and t.IsPlaying and table.find(POSE_ORDER, name) then t:Stop(fade) end
		end
		if pick ~= "preLand" then Spider.landStart = nil end
		local t = pick and tracks[pick]
		if not t then return end
		if pick == "preLand" then
			Spider.landOnce(t)
			-- still in the air when it ends: hold the last frame instead of dropping the pose
			if t.IsPlaying and (state ~= "none" or slipFall) and t.TimePosition >= t.Length - 0.08 then t:AdjustSpeed(0) end
		elseif not t.IsPlaying then
			t:Play(fade, 1, Spider.wanted[pick] or 1)
		elseif t.WeightTarget < 1 then
			t:AdjustWeight(1, 0.1)
		end
	end

	---------------- body pose: head-stand on the ceiling + dive tilt in the air ----------------
	local function updateBody(dt, c)
		if not flipJoint or not flipJoint.Parent then
			flipJoint = nil
			for _, m in ipairs(c.Character:GetDescendants()) do
				if m:IsA("Motor6D") and m.Part0 == c.HRP then
					flipJoint, flipProp, flipC0 = m, "C0", m.C0
					break
				elseif m:IsA("AnimationConstraint") and m.Attachment0 and m.Attachment0.Parent == c.HRP then
					flipJoint, flipProp, flipC0 = m.Attachment0, "CFrame", m.Attachment0.CFrame
					break
				end
			end
		end
		if not flipJoint then return end
		local k = math.min(1, dt * 10)

		flip = flip + ((flipTarget and 1 or 0) - flip) * k
		if flip < 0.01 then flip = 0 elseif flip > 0.99 then flip = 1 end

		-- in the air: head leads along the flight path (like flying), relaxes when the landing stance starts
		local diveGoal = 0
		if state == "leaping" and leapPlan then
			local left = leapPlan.T - (tick() - leapStart)
			if leapPlan.close then
				diveGoal = SHORT_TILT
			else
				-- Keep the full flight tilt through the landing stance; relax only after touchdown.
				diveGoal = 1
			end
			local lv = c.HRP.CFrame:VectorToObjectSpace(c.HRP.AssemblyLinearVelocity)
			local horiz = math.sqrt(lv.X * lv.X + lv.Z * lv.Z)
			if horiz > 1 then
				local d = (atan2(-lv.X, -lv.Z) - bodyYaw + math.pi) % (2 * math.pi) - math.pi
				bodyYaw = bodyYaw + d * k
			end
			local pitchGoal = math.clamp(atan2(horiz, lv.Y), 0, DIVE_MAX)
			bodyPitch = bodyPitch + (pitchGoal - bodyPitch) * k
		elseif state == "swinging" then
			diveGoal = 1
			local lv = c.HRP.CFrame:VectorToObjectSpace(c.HRP.AssemblyLinearVelocity)
			local horiz = math.sqrt(lv.X * lv.X + lv.Z * lv.Z)
			if horiz > 1 then
				local d = (atan2(-lv.X, -lv.Z) - bodyYaw + math.pi) % (2 * math.pi) - math.pi
				bodyYaw = bodyYaw + d * k
			end
			local kk = tick() < (Spider.swingBlendT or 0) and math.min(1, dt * 16) or k
			bodyPitch = bodyPitch - bodyPitch * kk -- the swing emote has its own lean
		elseif state == "none" and Spider.trickStart then
			diveGoal = 1
			local lv = c.HRP.CFrame:VectorToObjectSpace(c.HRP.AssemblyLinearVelocity)
			if math.sqrt(lv.X * lv.X + lv.Z * lv.Z) > 1 then
				local d = (atan2(-lv.X, -lv.Z) - bodyYaw + math.pi) % (2 * math.pi) - math.pi
				bodyYaw = bodyYaw + d * k
			end
			bodyPitch = bodyPitch + (math.rad(115) - bodyPitch) * k -- past flat = tilted downwards
		elseif state == "diving" then
			-- dive: head first along the fall path
			diveGoal = 1
			local lv = c.HRP.CFrame:VectorToObjectSpace(c.HRP.AssemblyLinearVelocity)
			local horiz = math.sqrt(lv.X * lv.X + lv.Z * lv.Z)
			if horiz > 1 then
				local d = (atan2(-lv.X, -lv.Z) - bodyYaw + math.pi) % (2 * math.pi) - math.pi
				bodyYaw = bodyYaw + d * k
			end
			-- the dive uses the flat flying pose, so the pitch is simply how steeply you fall (nose down);
			-- it flares out close to the ground
			local steep = math.clamp(atan2(-lv.Y, math.max(horiz, 1)), 0, math.rad(88))
			local pitchGoal = tracks.glide and steep * (1 - (Spider.diveFlare or 0)) or math.clamp(atan2(horiz, lv.Y), 0, DIVE_MAX)
			bodyPitch = bodyPitch + (pitchGoal - bodyPitch) * k
		elseif state == "gliding" then
			-- glide: face the way you fly, lean back going up, nose down going down
			diveGoal = 1
			local v = c.HRP.AssemblyLinearVelocity
			local lv = c.HRP.CFrame:VectorToObjectSpace(v)
			local horiz = math.sqrt(lv.X * lv.X + lv.Z * lv.Z)
			if horiz > 1 then
				local d = (atan2(-lv.X, -lv.Z) - bodyYaw + math.pi) % (2 * math.pi) - math.pi
				bodyYaw = bodyYaw + d * k
			end
			local tilt, pitchGoal
			if glideLift then
				-- gliding: the body tilts the way your camera looks (look up = lean back, look down = dive)
				local currentCamera = workspace.CurrentCamera
				local camLook = currentCamera and currentCamera.CFrame.LookVector or c.HRP.CFrame.LookVector
				tilt = math.clamp(math.asin(math.clamp(camLook.Y, -1, 1)), -GLIDE_TILT_MAX, GLIDE_TILT_MAX)
				-- the glide animation is already lying flat, so looking straight ahead adds NO extra tilt
				pitchGoal = -tilt * GLIDE_TILT_SIGN
			else
				-- dropping: tilt follows how fast you fall
				tilt = math.clamp(v.Y / GLIDE_TILT_REF, -1, 1) * GLIDE_TILT_MAX
				-- the air animation is upright, so it still needs the full 90 degrees to lie flat
				pitchGoal = math.clamp(math.pi / 2 - tilt, 0, DIVE_MAX)
			end
			bodyPitch = bodyPitch + (pitchGoal - bodyPitch) * k
		end
		dive = dive + (diveGoal - dive) * k
		if dive < 0.01 then dive = 0 end
		local rollGoal = state == "diving" and (Spider.diveRoll or 0) or state == "swinging" and (Spider.swingRoll or 0)
			or state == "gliding" and (Spider.glideTurn or 0) * (Spider.GLIDE_BANK or 0.45) * (Spider.GLIDE_BANK_SIGN or 1) or 0
		bodyRoll = bodyRoll + (rollGoal - bodyRoll) * math.min(1, dt * 8)
		if math.abs(bodyRoll) < 0.002 then bodyRoll = 0 end

		local spin = 0
		if Spider.flipStart then
			local p = (tick() - Spider.flipStart) / FLIP_TIME
			if p >= 1 then Spider.flipStart = nil
			elseif not (tracks.wallFlip and tracks.wallFlip.Length > 0) then spin = math.pi * 2 * p end
		end
		local twist = 0
		if Spider.trickStart then
			local p = (tick() - Spider.trickStart) / Spider.TRICK_SPIN
			if p < 1 then
				local e = p * p * (3 - 2 * p)
				spin, twist = -math.pi * 2 * e, math.pi * 2 * e
			end
		end
		local side = 0
		local rt = Spider.relTrick
		if rt then
			local p = (tick() - rt.t) / 0.65
			local inLeap = rt.leap and state == "leaping" -- a trick thrown off a charged leap spins while you fly
				if p >= 1 or (state ~= "none" and not inLeap) or (p > 0.3 and not inLeap and c.StateTracker.State == "onRunning") then
				Spider.relTrick = nil
			else
				local a = math.pi * 2 * p * p * (3 - 2 * p)
				if rt.kind == 1 then spin = -a      -- front flip
				elseif rt.kind == 2 then spin = a   -- back flip
				elseif rt.kind == 3 then twist = a * (rt.dir or 1)  -- corkscrew twist
				else side = a * (rt.dir or 1) * (Spider.SIDE_SIGN or 1) end                   -- side flip
			end
		end
		local hv = c.HRP.AssemblyLinearVelocity
		local leaning = Spider.sprintApplied and state == "none" and c.StateTracker.State == "onRunning"
			and Vector3.new(hv.X, 0, hv.Z).Magnitude > 20
		Spider.lean = (Spider.lean or 0) + ((leaning and math.rad(14) or 0) - (Spider.lean or 0)) * math.min(1, dt * 6)
		if Spider.lean < 0.005 then Spider.lean = 0 end
		local crouchGoal = (state == "charging" and not perchCharge and _G.SpiderCfg.vfx ~= false) and Spider.getCharge() or 0
		crouchGoal = crouchGoal * crouchGoal * (3 - 2 * crouchGoal)
		crouchV = crouchV + (crouchGoal - crouchV) * k
		if crouchV < 0.01 then crouchV = 0 end
		if flip == 0 and dive == 0 and spin == 0 and twist == 0 and side == 0 and Spider.lean == 0 and crouchV == 0 and bodyRoll == 0 then
			if bodyDirty then
				flipJoint[flipProp] = flipC0
				bodyDirty = false
			end
			return
		end
		bodyDirty = true
		local crouch = CFrame.new((math.random() - 0.5) * 0.06 * crouchV * crouchV, -0.75 * crouchV + math.sin(tick() * 7) * 0.03 * crouchV, 0) * CFrame.Angles(-0.22 * crouchV, 0, 0)
		flipJoint[flipProp] = crouch * CFrame.new(0, -HEAD_LIFT * flip, 0) * CFrame.Angles(0, 0, math.pi * flip)
			* CFrame.Angles(0, bodyYaw * dive, 0) * CFrame.Angles(-bodyPitch * dive, 0, 0) * CFrame.Angles(0, 0, bodyRoll * dive) * CFrame.Angles(spin, 0, 0) * CFrame.Angles(0, twist, 0) * CFrame.Angles(0, 0, side)
			* CFrame.Angles(-Spider.lean, 0, 0) * flipC0
	end

	---------------- leap planning ----------------
	local function isHazard(part)
		if not part then return false end
		local n = string.lower(part.Name)
		local pn = part.Parent and string.lower(part.Parent.Name) or ""
		for _, w in ipairs(HAZARD_WORDS) do
			if string.find(n, w, 1, true) or string.find(pn, w, 1, true) then return true end
		end
		local lavaMat = false
		pcall(function() lavaMat = part.Material == Enum.Material.CrackedLava end)
		return lavaMat
	end

	local function rayParams(c)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { c.Character }
		params.RespectCanCollide = true
		return params
	end

	---------------- aim helpers ----------------
	local AIM = {}

	-- hats / accessories have CanCollide = false, so a normal ray flies straight through them.
	-- this is what counts as "something you can land or perch on":
	function AIM.isSolid(part)
		if part.CanCollide then return true end
		if part.Transparency >= 1 then return false end
		if part:FindFirstAncestorOfClass("Accessory") then return true end
		local m = part.Parent
		return m ~= nil and m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") ~= nil
	end

	-- raycast that also sees accessories / other players' limbs (skips invisible trigger parts)
	function AIM.cast(c, origin, dir)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.RespectCanCollide = false
		local skip = { c.Character }
		for _ = 1, 12 do
			params.FilterDescendantsInstances = skip
			local res = workspace:Raycast(origin, dir, params)
			if not res then return nil end
			if AIM.isSolid(res.Instance) then return res end
			skip[#skip + 1] = res.Instance
		end
		return nil
	end

	-- the dot travels with the charge bar: tiny charge = close, full charge = far
	function AIM.reach(amount)
		local maxReach = math.clamp(tonumber(_G.SpiderCfg.reach) or MAX_REACH, MIN_REACH + 1, 5000) -- menu slider
		return MIN_REACH + (maxReach - MIN_REACH) * (math.clamp(amount or 0, 0, 1) ^ REACH_EASE)
	end

	-- the dot / landing spot sticks to the thing it was placed on (a hat on a walking player)
	function AIM.track(plan)
		local part = plan.part
		if not part then return end
		if not part.Parent then plan.part = nil return end
		local cf = part.CFrame
		plan.target = cf:PointToWorldSpace(plan.rel)
		plan.normal = cf:VectorToWorldSpace(plan.relN).Unit
	end

	-- seconds until the ground (straight down), for the landing stance
	local function timeToGround(c)
		local hrp = c.HRP
		local res = workspace:Raycast(hrp.Position, Vector3.new(0, -500, 0), rayParams(c))
		if not res then return math.huge end
		local feet = c.Humanoid.HipHeight + hrp.Size.Y / 2
		local d = math.max(0, hrp.Position.Y - res.Position.Y - feet)
		local v = math.max(0, -hrp.AssemblyLinearVelocity.Y)
		local g = workspace.Gravity
		return (-v + math.sqrt(v * v + 2 * g * d)) / g
	end

	-- studs between your feet and whatever is below you (huge if nothing is)
	local function heightAboveGround(c)
		local hrp = c.HRP
		local res = workspace:Raycast(hrp.Position, Vector3.new(0, -500, 0), rayParams(c))
		if not res then return math.huge end
		return hrp.Position.Y - res.Position.Y - (c.Humanoid.HipHeight + hrp.Size.Y / 2)
	end

	-- Ground confirmation follows the controller's current gravity direction, so it
	-- works on floors, walls and ceilings instead of assuming world-down is "ground".
	local function isGrounded(c)
		if not c or not c.HRP or not c.HRP.Parent then return false end
		-- Do not trust onRunning alone: the custom controller can briefly report it
		-- while the character is still airborne. Confirm an actual nearby surface.
		local up = c.GravityUp or Spider.curUp or UP
		if not up or up.Magnitude < 0.5 then up = UP end
		up = up.Unit
		local reach = c.Humanoid.HipHeight + c.HRP.Size.Y * 0.5 + 5
		local hit = workspace:Raycast(c.HRP.Position, -up * reach, rayParams(c))
		if not hit or not hit.Instance or hit.Normal:Dot(up) < 0.45 then return false end
		-- Only count contact as landing when vertical motion along gravity-up is small.
		return c.HRP.AssemblyLinearVelocity:Dot(up) < 6
	end

	-- is something in the way of the arc (other than the landing spot itself)?
	local function blocked(c, p0, v0, gEff, T, target)
		local params = rayParams(c)
		local prev = p0
		local steps = math.max(4, math.floor(T * 15))
		for i = 1, steps do
			local t = T * i / steps
			if t > T - 0.12 then break end
			local pos = p0 + v0 * t + Vector3.new(0, -0.5 * gEff * t * t, 0)
			local seg = pos - prev
			if i > 1 and seg.Magnitude > 0 then
				local res = workspace:Raycast(prev, seg, params)
				if res and (res.Position - target).Magnitude > 8 then return res end
			end
			prev = pos
		end
		return nil
	end

	local function aimTarget(c)
		local cam = workspace.CurrentCamera
		local vp = cam.ViewportSize
		local ray = cam:ViewportPointToRay(vp.X / 2, vp.Y / 2)
		return workspace:Raycast(ray.Origin, ray.Direction * 600, rayParams(c))
	end

	-- exact launch velocity: fixed flight time, so you land ON the circle
	local function solve(c, plan)
		local p0 = c.HRP.Position
		AIM.track(plan)
		local goal = plan.target + plan.normal * 3 -- where the HRP ends up
		local dvec = goal - p0
		local T = flightTime(dvec.Magnitude)
		local gEff = workspace.Gravity * LEAP_GRAVITY
		plan.goal, plan.T, plan.gEff = goal, T, gEff
		plan.close = dvec.Magnitude < SHORT_LEAP
		plan.vel = dvec / T + Vector3.new(0, 0.5 * gEff * T, 0)
		if blocked(c, p0, plan.vel, gEff, T, plan.target) then
			plan.ok, plan.reason = false, "path blocked"
		elseif isHazard(plan.inst) then
			plan.ok, plan.reason = false, "hazard"
		else
			plan.ok = true
			plan.reason = plan.short and "charge more" or "safe"
		end
	end

	-- the circle sits on your sight line, as far out as the charge bar allows.
	-- a surface closer than that: the circle snaps onto it. a surface further out: the circle floats
	-- on the sight line (yellow, "charge more") and slides toward it while you keep charging.
	local function makePlan(c, amount)
		local cam = workspace.CurrentCamera
		local vp = cam.ViewportSize
		local ray = cam:ViewportPointToRay(vp.X / 2, vp.Y / 2)
		local p0 = c.HRP.Position
		local reach = AIM.reach(amount)
		local res = AIM.cast(c, ray.Origin, ray.Direction * 5000)
		local plan = { ok = false, reason = "" }
		if res and (res.Position - p0).Magnitude <= reach then
			plan.target, plan.normal, plan.inst = res.Position, res.Normal, res.Instance
			if plan.inst ~= workspace.Terrain and not plan.inst.Anchored then
				plan.part = plan.inst
				plan.rel = plan.inst.CFrame:PointToObjectSpace(plan.target)
				plan.relN = plan.inst.CFrame:VectorToObjectSpace(plan.normal)
			end
		else
			-- the point on the sight line that is exactly `reach` studs from you
			local oc = ray.Origin - p0
			local b = ray.Direction:Dot(oc)
			local disc = b * b - (oc:Dot(oc) - reach * reach)
			local t = disc > 0 and (-b + math.sqrt(disc)) or reach
			plan.target, plan.normal, plan.air = ray.Origin + ray.Direction * t, UP, true
			plan.short = res ~= nil -- a surface IS under the crosshair, this charge just doesn't reach it yet
		end
		solve(c, plan)
		return plan
	end

	---------------- lifecycle ----------------
	-- focus zoom: slides into first person with the charge, glides back after
	local zoomBack = nil -- camera distance from before the charge
	function Spider.updateZoom(dt, reset)
		pcall(function()
			local cam = embedded:GetCameras().activeCameraController
			if not cam then return end
			local focusOn = _G.SpiderCfg.zoom and (not _G.SpiderCfg.fx or _G.SpiderCfg.fx.zoom ~= false)
			if state == "charging" and tick() - chargeStart > HOLD_MIN and focusOn and not reset then
				local cur = cam:GetCameraToSubjectDistance()
				local ch = Spider.visCharge()
				ch = ch * ch * (3 - 2 * ch) -- eased: the camera leans in softly instead of at a constant crawl
				if not zoomBack then
					zoomBack, Spider.zoomSet = cur, nil
				elseif Spider.zoomSet and math.abs(cur - Spider.zoomSet) > 0.3 then
					-- you zoomed in / out while charging: that becomes the new base distance
					zoomBack = ch < 0.98 and math.max(0.5, (cur - 0.5 * ch) / (1 - ch)) or cur
				end
				cam:SetCameraToSubjectDistance(zoomBack + (0.5 - zoomBack) * ch)
				Spider.zoomSet = cam:GetCameraToSubjectDistance()
			elseif zoomBack then
				local now = cam:GetCameraToSubjectDistance()
				if Spider.zoomSet and math.abs(now - Spider.zoomSet) > 0.5 then
					zoomBack, Spider.zoomSet = nil, nil -- you pinched: your zoom wins
					return
				end
				local nextDist = now + (zoomBack - now) * math.min(1, dt * 4)
				if reset or math.abs(zoomBack - nextDist) < 0.2 then
					cam:SetCameraToSubjectDistance(zoomBack)
					zoomBack = nil
				else
					-- below 1 stud the camera snaps back to first person, so start at 1
					cam:SetCameraToSubjectDistance(math.max(nextDist, 1))
					Spider.zoomSet = cam:GetCameraToSubjectDistance()
				end
			end
		end)
	end

	---------------- FIRST PERSON: camera in your face, arms (or the whole body) stay visible ----------------
	do
		local fpShow, fpChar, fpFull, fpT = {}, nil, nil, 0
		local fpPrev, fpWasOn, fpApplied = nil, false, false
		local fpFade = {} -- per part: how much it is faded out because it is in front of your eyes
		local ARMS = { LeftUpperArm = true, LeftLowerArm = true, LeftHand = true, RightUpperArm = true, RightLowerArm = true,
			RightHand = true, ["Left Arm"] = true, ["Right Arm"] = true }
		local BODY = { UpperTorso = true, LowerTorso = true, LeftUpperLeg = true, LeftLowerLeg = true, LeftFoot = true,
			RightUpperLeg = true, RightLowerLeg = true, RightFoot = true, Torso = true, ["Left Leg"] = true, ["Right Leg"] = true }
		local HEAD_ATT = { HatAttachment = true, HairAttachment = true, FaceFrontAttachment = true, FaceCenterAttachment = true }

		local function setLTM(o, v) o.LocalTransparencyModifier = v end

		local function rebuild(char, full)
			local old = fpShow
			fpShow = {}
			local keep = {}
			local function add(o) fpShow[#fpShow + 1] = o keep[o] = true end
			for _, d in ipairs(char:GetDescendants()) do
				if d:IsA("BasePart") then
					if ARMS[d.Name] or (full and BODY[d.Name]) then
						add(d)
					elseif full and d.Parent and d.Parent:IsA("Accessory") then
						local att = d:FindFirstChildOfClass("Attachment")
						if not (att and HEAD_ATT[att.Name]) then add(d) end
					end
				elseif d:IsA("Decal") or d:IsA("Texture") then
					local par = d.Parent
					if par and par:IsA("BasePart") and (ARMS[par.Name] or (full and BODY[par.Name])) then add(d) end
				end
			end
			for _, o in ipairs(old) do -- e.g. switched from full body back to arms only
				if not keep[o] and o.Parent then pcall(setLTM, o, 1) end
			end
		end

		function Spider.firstPerson(dt)
			local cfg = _G.SpiderCfg
			local c = Controller
			local cam = workspace.CurrentCamera
			local ctrl = embedded:GetCameras().activeCameraController
			if not (c and not c.Destroyed and c.Character and cam and ctrl) then return end

			local cur = ctrl:GetCameraToSubjectDistance()
			if cfg.fp then
				if not fpWasOn then
					fpWasOn, fpPrev = true, (cur > 1.5 and cur or 12.5)
					ctrl:SetCameraToSubjectDistance(0.5) -- zoom into your face
				elseif state ~= "charging" and cur > 1.2 then
					cfg.fp = false -- you pinched / scrolled out: leave first person, keep your zoom
					fpWasOn = false
					if Spider.onFpChanged then Spider.onFpChanged() end
				elseif cur > 0.55 then
					ctrl:SetCameraToSubjectDistance(0.5)
				end
			end
			if not cfg.fp and fpWasOn then
				fpWasOn = false
				if cur < 1.5 then ctrl:SetCameraToSubjectDistance(fpPrev or 12.5) end
			end

			local inFP = ctrl:GetCameraToSubjectDistance() < 1.0
			if not inFP then
				fpApplied = false
				fpFade = {}
				return
			end
			-- eyes: a little forward, so you look out of your face instead of into the back of your head
			cam.CFrame = cam.CFrame * CFrame.new(0, 0, -0.35)

			local mode = cfg.fpBody or "arms"
			local char = c.Character
			if mode ~= "off" then
				local full = mode == "full"
				fpT = fpT - (dt or 0.016)
				if char ~= fpChar or fpFull ~= full or fpT <= 0 then
					fpChar, fpFull, fpT = char, full, 0.5
					rebuild(char, full)
				end
				-- arms / body parts that swing right in front of your eyes (charge, glide, swing poses) fade out
				-- so they never block the view; they come back as soon as they move out of the way
				local camCF = cam.CFrame
				local look, eye = camCF.LookVector, camCF.Position
				local function blockFade(part)
					local rel = part.Position - eye
					local d = rel.Magnitude
					if d > 5 or d < 0.001 then return 0 end
					local cosA = rel:Dot(look) / d -- 1 = dead centre of the screen
					if cosA < 0.7 then return 0 end
					return math.clamp((5 - d) / 3, 0, 1) * math.clamp((cosA - 0.7) / 0.2, 0, 1)
				end
				local k = math.min(1, (dt or 0.016) * 14)
				for _, o in ipairs(fpShow) do
					if o.Parent then
						local part = o:IsA("BasePart") and o or o.Parent
						local goal = (part and part:IsA("BasePart")) and blockFade(part) or 0
						local cur = fpFade[o] or 0
						cur = cur + (goal - cur) * k
						fpFade[o] = cur
						if math.abs(o.LocalTransparencyModifier - cur) > 0.01 then pcall(setLTM, o, cur) end
					end
				end
				fpApplied = true
			elseif fpApplied then
				for _, o in ipairs(fpShow) do
					if o.Parent then pcall(setLTM, o, 1) end
				end
				fpApplied = false
			end
		end
	end

	---------------- VFX: charge aura, focus look, speed lines, trails, impacts ----------------
	-- all client-side, no custom animations needed. SM menu: "vfx" toggles everything off.
	local VFX = { failed = false }
	Spider.vfx = VFX
	do
		local TweenService = game:GetService("TweenService")
		local RED = Color3.fromRGB(235, 40, 45)
		local WHITE = Color3.fromRGB(255, 255, 255)
		local SPARK_TEX = "rbxasset://textures/particles/sparkles_main.dds"
		local SMOKE_TEX = "rbxasset://textures/particles/smoke_main.dds"
		local kp = NumberSequenceKeypoint.new
		local BLUE = Color3.fromRGB(70, 130, 255)
		local Debris = game:GetService("Debris")
		-- per-effect switch from the "vfx options" window (missing = on)
		local function fx(name)
			local f = _G.SpiderCfg.fx
			return not f or f[name] ~= false
		end

		local folder, aura, feetPart, rings, sparks, burst, dust, hl, cc, sgui, vigGrad, linesFrame, light, landSparks, dof
		local trails, trailAtts, lineInfo = {}, {}, {}
		local fovApplied, fovPunch, shake = 0, 0, 0
		local baseFov, lastFov = 70, 70
		local focusV, lineI = 0, 0
		local stagePrev, beatT, dofDist, chargeMem, fullT = 0, 0, 80, 0, 0 -- charge stage ticks, heartbeat, focus distance
		local camTurn, camRoll, camPitch, camPitchApplied, dip, diveV = 0, 0, 0, 0, 0, 0 -- camera work
		local dTrails, dAtts = {}, {} -- dive streaks off hands and feet
		local flash, ghostT, ghostBlue = 0, 0, false
		local prevState, airTime, lastSpeed = "none", 0, 0
		local LINES = 18

		local function approach(v, goal, rate, dt)
			return v + (goal - v) * math.min(1, dt * rate)
		end

		local function newPart(name, size, shape)
			local p = Instance.new("Part")
			p.Name = name
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false
			p.CanTouch = false
			p.CastShadow = false
			p.Transparency = 1
			p.Size = size
			if shape then p.Shape = shape end
			return p
		end

		local function newEmitter(parent, tex)
			local e = Instance.new("ParticleEmitter")
			e.Texture = tex
			e.LightEmission = 1
			e.Rate = 0
			e.Parent = parent
			return e
		end

		local function destroyAll()
			pcall(function()
				local cam = workspace.CurrentCamera
				if cam and fovApplied ~= 0 then cam.FieldOfView = cam.FieldOfView - fovApplied end
			end)
			fovApplied, fovPunch, shake, focusV, lineI = 0, 0, 0, 0, 0
			flash, ghostT = 0, 0
			for _, o in ipairs({ folder, sgui, cc, dof }) do
				if o then pcall(function() o:Destroy() end) end
			end
			for _, o in ipairs(trails) do pcall(function() o:Destroy() end) end
			for _, o in ipairs(trailAtts) do pcall(function() o:Destroy() end) end
			for _, o in ipairs(dTrails) do pcall(function() o:Destroy() end) end
			for _, o in ipairs(dAtts) do pcall(function() o:Destroy() end) end
			dTrails, dAtts = {}, {}
			folder, sgui, cc, aura, feetPart, sparks, burst, dust, hl, vigGrad, linesFrame, light, landSparks = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
			trails, trailAtts, lineInfo = {}, {}, {}
			dof, stagePrev, beatT, dofDist, chargeMem, fullT = nil, 0, 0, 80, 0, 0
			VFX.hrp = nil
		end
		VFX.destroy = destroyAll

		local function build(c)
			local cam = workspace.CurrentCamera
			folder = Instance.new("Folder")
			folder.Name = "SpidermanVFX"
			folder.Parent = cam

			-- sparks gathering into you while you charge, burst when you launch
			aura = newPart("Aura", Vector3.new(7, 7, 7))
			aura.Parent = folder
			sparks = newEmitter(aura, SPARK_TEX)
			sparks.Shape = Enum.ParticleEmitterShape.Sphere
			sparks.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
			sparks.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
			sparks.Speed = NumberRange.new(9, 14)
			sparks.Lifetime = NumberRange.new(0.3, 0.5)
			sparks.Size = NumberSequence.new({ kp(0, 0.55), kp(1, 0) })
			sparks.Transparency = NumberSequence.new({ kp(0, 0), kp(1, 1) })
			sparks.Color = ColorSequence.new(WHITE, RED)
			sparks.Rotation = NumberRange.new(0, 360)

			burst = newEmitter(aura, SPARK_TEX)
			burst.Shape = Enum.ParticleEmitterShape.Sphere
			burst.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
			burst.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
			burst.Speed = NumberRange.new(26, 52)
			burst.Lifetime = NumberRange.new(0.25, 0.5)
			burst.Size = NumberSequence.new({ kp(0, 0.9), kp(1, 0) })
			burst.Transparency = NumberSequence.new({ kp(0, 0), kp(1, 1) })
			burst.Color = ColorSequence.new(WHITE, RED)
			burst.Rotation = NumberRange.new(0, 360)

			-- real light on the character: pulses with the charge, flashes on launch
			light = Instance.new("PointLight")
			light.Name = "SpidermanLight"
			light.Color = RED
			light.Range = 12
			light.Brightness = 0
			light.Shadows = false
			light.Parent = aura

			-- dust puff at your feet (launch / landing)
			feetPart = newPart("Feet", Vector3.new(5, 0.2, 5))
			feetPart.Parent = folder
			dust = newEmitter(feetPart, SMOKE_TEX)
			dust.LightEmission = 0
			dust.EmissionDirection = Enum.NormalId.Top
			dust.SpreadAngle = Vector2.new(85, 85)
			dust.Speed = NumberRange.new(10, 22)
			dust.Lifetime = NumberRange.new(0.5, 0.9)
			dust.Size = NumberSequence.new({ kp(0, 2), kp(1, 7) })
			dust.Transparency = NumberSequence.new({ kp(0, 0.55), kp(1, 1) })
			dust.Color = ColorSequence.new(Color3.fromRGB(225, 225, 230))
			dust.Rotation = NumberRange.new(0, 360)

			-- sparks that spray off the surface on landing
			landSparks = newEmitter(feetPart, SPARK_TEX)
			landSparks.EmissionDirection = Enum.NormalId.Top
			landSparks.SpreadAngle = Vector2.new(70, 70)
			landSparks.Speed = NumberRange.new(24, 48)
			landSparks.Lifetime = NumberRange.new(0.25, 0.55)
			landSparks.Acceleration = Vector3.new(0, -70, 0)
			landSparks.Size = NumberSequence.new({ kp(0, 0.7), kp(1, 0) })
			landSparks.Transparency = NumberSequence.new({ kp(0, 0), kp(1, 1) })
			landSparks.Color = ColorSequence.new(WHITE, RED)
			landSparks.Rotation = NumberRange.new(0, 360)

			-- rings that close in on your feet while charging
			rings = {}
			for i = 1, 2 do
				local r = newPart("Ring" .. i, Vector3.new(0.12, 8, 8), Enum.PartType.Cylinder)
				r.Material = Enum.Material.Neon
				r.Color = RED
				r.Parent = folder
				rings[i] = r
			end

			-- body glow
			hl = Instance.new("Highlight")
			hl.Name = "SpidermanGlow"
			hl.FillColor = RED
			hl.OutlineColor = WHITE
			hl.FillTransparency = 1
			hl.OutlineTransparency = 1
			hl.Adornee = c.Character
			hl.Parent = folder

			-- "focus" colour grade
			cc = Instance.new("ColorCorrectionEffect")
			cc.Name = "SpidermanFocus"
			cc.Enabled = false
			cc.Parent = cam

			-- "focus" depth of field: everything away from the point you are aiming at goes soft
			dof = Instance.new("DepthOfFieldEffect")
			dof.Name = "SpidermanFocusDof"
			dof.Enabled = false
			dof.FarIntensity, dof.NearIntensity, dof.InFocusRadius, dof.FocusDistance = 0, 0, 60, 80
			dof.Parent = cam

			-- wing trails for leaps and glides
			local hrp = c.HRP
			for side = -1, 1, 2 do
				local a0 = Instance.new("Attachment")
				a0.Position = Vector3.new(1.3 * side, 0.7, 0.2)
				a0.Parent = hrp
				local a1 = Instance.new("Attachment")
				a1.Position = Vector3.new(1.3 * side, -0.7, 0.2)
				a1.Parent = hrp
				local tr = Instance.new("Trail")
				tr.Attachment0, tr.Attachment1 = a0, a1
				tr.Lifetime = 0.45
				tr.MinLength = 0.05
				tr.FaceCamera = true
				tr.LightEmission = 0.9
				tr.Color = ColorSequence.new(WHITE, RED)
				tr.Transparency = NumberSequence.new({ kp(0, 0.35), kp(1, 1) })
				tr.WidthScale = NumberSequence.new({ kp(0, 1), kp(1, 0) })
				tr.Enabled = false
				tr.Parent = hrp
				trails[#trails + 1] = tr
				trailAtts[#trailAtts + 1] = a0
				trailAtts[#trailAtts + 1] = a1
			end

			-- dive streaks: thin white lines off hands and feet, only visible at real diving speed
			dTrails, dAtts = {}, {}
			local ch = c.Character
			for _, nm in ipairs({ "RightHand", "LeftHand", "RightFoot", "LeftFoot", "Right Arm", "Left Arm", "Right Leg", "Left Leg" }) do
				local part = ch and ch:FindFirstChild(nm)
				if part and part:IsA("BasePart") then
					local y = nm:find(" ") and -0.9 or 0 -- R6 limbs: from the end of the limb
					local a0 = Instance.new("Attachment")
					a0.Position = Vector3.new(0.18, y, 0)
					a0.Parent = part
					local a1 = Instance.new("Attachment")
					a1.Position = Vector3.new(-0.18, y, 0)
					a1.Parent = part
					local tr = Instance.new("Trail")
					tr.Attachment0, tr.Attachment1 = a0, a1
					tr.Lifetime = 0.25
					tr.MinLength = 0.05
					tr.FaceCamera = true
					tr.LightEmission = 0.8
					tr.Color = ColorSequence.new(WHITE, Color3.fromRGB(190, 215, 255))
					tr.Transparency = NumberSequence.new({ kp(0, 0.3), kp(1, 1) })
					tr.WidthScale = NumberSequence.new({ kp(0, 1), kp(1, 0) })
					tr.Enabled = false
					tr.Parent = part
					dTrails[#dTrails + 1], dAtts[#dAtts + 1], dAtts[#dAtts + 2] = tr, a0, a1
				end
			end

			-- screen layer: dark edges while focusing + speed lines while flying
			sgui = Instance.new("ScreenGui")
			sgui.Name = "SpidermanVFXGui"
			sgui.ResetOnSpawn = false
			sgui.IgnoreGuiInset = true
			sgui.DisplayOrder = 40
			pcall(function() sgui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
			if not sgui.Parent then sgui.Parent = LP:FindFirstChild("PlayerGui") end

			vigGrad = {}
			local edges = {
				{ UDim2.new(1, 0, 0.3, 0), UDim2.new(0, 0, 0, 0), 90 },
				{ UDim2.new(1, 0, 0.3, 0), UDim2.new(0, 0, 0.7, 0), 270 },
				{ UDim2.new(0.24, 0, 1, 0), UDim2.new(0, 0, 0, 0), 0 },
				{ UDim2.new(0.24, 0, 1, 0), UDim2.new(0.76, 0, 0, 0), 180 },
			}
			for _, e in ipairs(edges) do
				local f = Instance.new("Frame")
				f.Size, f.Position = e[1], e[2]
				f.BackgroundColor3 = Color3.new(0, 0, 0)
				f.BorderSizePixel = 0
				f.Active = false
				f.Visible = false
				f.Parent = sgui
				local g = Instance.new("UIGradient")
				g.Rotation = e[3]
				g.Transparency = NumberSequence.new({ kp(0, 1), kp(1, 1) })
				g.Parent = f
				vigGrad[#vigGrad + 1] = { frame = f, grad = g }
			end

			linesFrame = Instance.new("Frame")
			linesFrame.Size = UDim2.new(1, 0, 1, 0)
			linesFrame.BackgroundTransparency = 1
			linesFrame.ClipsDescendants = true
			linesFrame.Active = false
			linesFrame.Visible = false
			linesFrame.Parent = sgui
			for i = 1, LINES do
				local f = Instance.new("Frame")
				f.AnchorPoint = Vector2.new(0.5, 0.5)
				f.BackgroundColor3 = WHITE
				f.BorderSizePixel = 0
				f.BackgroundTransparency = 1
				f.Active = false
				f.Parent = linesFrame
				lineInfo[i] = { f = f, a = (i / LINES) * math.pi * 2 + (math.random() - 0.5) * 0.12, p = math.random(), s = 0.7 + math.random() * 0.6 }
			end

			baseFov = cam.FieldOfView
			lastFov = baseFov
			VFX.hrp = c.HRP
		end

		-- ground point + normal under your feet
		local function ground(c)
			local hrp, up = c.HRP, c.GravityUp
			local reach = c.Humanoid.HipHeight + hrp.Size.Y / 2 + 6
			local res = workspace:Raycast(hrp.Position, -up * reach, rayParams(c))
			if res then return res.Position + res.Normal * 0.12, res.Normal end
			return hrp.Position - up * (reach - 6), up
		end

		local function shockRing(pos, n, from, to, dur, color)
			local r = newPart("Shock", Vector3.new(0.2, from, from), Enum.PartType.Cylinder)
			r.Material = Enum.Material.Neon
			r.Color = color
			r.Transparency = 0.25
			r.CFrame = CFrame.lookAt(pos, pos + n) * CFrame.Angles(0, math.pi / 2, 0)
			r.Parent = folder
			TweenService:Create(r, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = Vector3.new(0.2, to, to), Transparency = 1 }):Play()
			task.delay(dur + 0.05, function() r:Destroy() end)
		end

		-- afterimage: a neon copy of every visible body part that fades out (red / blue, spider-verse style)
		local function spawnGhost(c)
			local char = c.Character
			if not char or not folder then return end
			ghostBlue = not ghostBlue
			local col = ghostBlue and BLUE or RED
			for _, part in ipairs(char:GetChildren()) do
				if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part.Transparency < 0.95 then
					local ok, g = pcall(function() return part:Clone() end)
					if ok and g then
						for _, ch in ipairs(g:GetChildren()) do
							if not ch:IsA("DataModelMesh") then pcall(function() ch:Destroy() end) end
						end
						pcall(function() if g:IsA("MeshPart") then g.TextureID = "" end end)
						g.Anchored = true
						g.CanCollide = false
						g.CanQuery = false
						g.CanTouch = false
						g.CastShadow = false
						g.Material = Enum.Material.Neon
						g.Color = col
						g.Transparency = 0.45
						g.CFrame = part.CFrame
						g.Parent = folder
						TweenService:Create(g, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
							{ Transparency = 1 }):Play()
						Debris:AddItem(g, 0.45)
					end
				end
			end
		end

		-- web thread: a white strand from where you launched to you, thinning out
		function VFX.web(c)
			if not folder then return end
			local anchor = newPart("WebAnchor", Vector3.new(0.2, 0.2, 0.2))
			anchor.CFrame = CFrame.new(c.HRP.Position)
			anchor.Parent = folder
			local a0 = Instance.new("Attachment")
			a0.Parent = anchor
			local a1 = Instance.new("Attachment")
			a1.Parent = aura
			local bm = Instance.new("Beam")
			bm.Attachment0, bm.Attachment1 = a0, a1
			bm.Color = ColorSequence.new(WHITE)
			bm.LightEmission = 1
			bm.LightInfluence = 0
			bm.FaceCamera = true
			bm.Segments = 10
			bm.Width0, bm.Width1 = 0.22, 0.06
			bm.Parent = anchor
			TweenService:Create(bm, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Width0 = 0, Width1 = 0 }):Play()
			Debris:AddItem(anchor, 0.5)
			Debris:AddItem(a1, 0.5)
		end

		function VFX.launch(c)
			if not folder then return end
			local pos, n = ground(c)
			if fx("shock") then
				local cmr = (leapPlan and leapPlan.zip) and 0.7 or chargeMem
				shockRing(pos, n, 4, 14 + 14 * cmr, 0.4, WHITE)
				shockRing(pos, n, 3, 10 + 10 * cmr, 0.3, RED)
			end
			feetPart.CFrame = CFrame.lookAt(pos, pos + n) * CFrame.Angles(-math.pi / 2, 0, 0)
			if fx("dust") then dust:Emit(18) end
			aura.CFrame = CFrame.new(c.HRP.Position)
			-- the harder you charged, the harder it kicks (a zip counts as a good charge)
			local cm = (leapPlan and leapPlan.zip) and 0.7 or chargeMem
			chargeMem = 0
			if fx("sparks") then burst:Emit(math.floor(16 + 30 * cm)) end
			if fx("web") then VFX.web(c) end
			if fx("light") then flash = 2 + 2.5 * cm end
			if fx("fov") then fovPunch = 9 + 9 * cm end
			if fx("shake") then shake = math.max(shake, 0.12 + 0.24 * cm) end
		end

		function VFX.impact(c, k)
			if not folder then return end
			local pos, n = ground(c)
			if fx("shock") then shockRing(pos, n, 3, 12 + 22 * k, 0.35, WHITE) end
			feetPart.CFrame = CFrame.lookAt(pos, pos + n) * CFrame.Angles(-math.pi / 2, 0, 0)
			if fx("dust") then dust:Emit(math.floor(8 + 30 * k)) end
			if fx("landsparks") then landSparks:Emit(math.floor(10 + 34 * k)) end
			if fx("light") then flash = 1 + 2 * k end
			if fx("fov") then fovPunch = -8 * k end
			if fx("shake") then shake = math.max(shake, 0.12 + 0.35 * k) end
			if fx("shake") then dip = math.max(dip, 0.25 + 0.9 * k) end -- the camera sinks with the landing
		end

		-- pulling out of a dive: the fall turns into forward speed. near the ground: ring + dust; always: a g-force squeeze
		function VFX.pullout(c, k, nearGround)
			if not folder then return end
			k = math.clamp(k or 0.6, 0.1, 1)
			if nearGround then
				local pos, n = ground(c)
				if fx("shock") then shockRing(pos, n, 3, 10 + 16 * k, 0.4, WHITE) end
				feetPart.CFrame = CFrame.lookAt(pos, pos + n) * CFrame.Angles(-math.pi / 2, 0, 0)
				if fx("dust") then dust:Emit(math.floor(8 + 22 * k)) end
			end
			if fx("light") then flash = math.max(flash, 0.8 + 1.4 * k) end
			if fx("fov") then fovPunch = -6 * k end
			if fx("shake") then shake = math.max(shake, 0.1 + 0.3 * k) end
		end

		function VFX.update(dt)
			local c = Controller
			local cam = workspace.CurrentCamera
			if _G.SpiderCfg.vfx == false or not (c and not c.Destroyed and c.HRP and c.HRP.Parent and c.Humanoid and cam) then
				if folder or cc then destroyAll() end
				return
			end
			if VFX.failed then return end
			if not folder or folder.Parent ~= cam or VFX.hrp ~= c.HRP then
				destroyAll()
				local ok = pcall(build, c)
				if not ok then
					destroyAll()
					VFX.failed = true
					return
				end
			end

			local hrp = c.HRP
			local speed = hrp.AssemblyLinearVelocity.Magnitude
			local charging = state == "charging" and tick() - chargeStart > HOLD_MIN
			local charge = charging and Spider.visCharge() or 0
			local ce = charge * charge * (3 - 2 * charge) -- smoothstep: leans in gently, then builds
			if charging then chargeMem = charge end

			-- charge stages: soft ticks at 1/3 and 2/3, a clear pop when the charge is full
			local stage = charging and (charge >= 0.999 and 3 or math.floor(charge * 3)) or 0
			if charging and stage > stagePrev then
				if stage < 3 then
					if fx("light") then flash = math.max(flash, 0.45 + 0.35 * stage) end
					if fx("fov") then fovPunch = math.max(fovPunch, 1.5 * stage) end
					if fx("shake") then shake = math.max(shake, 0.015 * stage) end
				elseif fx("ready") then
					fullT = tick()
					if fx("light") then flash = math.max(flash, 2.4) end
					if fx("fov") then fovPunch = math.max(fovPunch, 5) end
					if fx("shake") then shake = math.max(shake, 0.07) end
					if fx("sparks") then sparks:Emit(26) end
					if fx("shock") then
						local gp, gn = ground(c)
						shockRing(gp, gn, 2, 11, 0.32, WHITE)
					end
				end
			end
			stagePrev = stage
			local flying = state == "leaping" or state == "gliding" or state == "diving" or state == "swinging" or Spider.momentum

			-- launch + landing impacts
			if state == "leaping" and prevState ~= "leaping" then VFX.launch(c) end
			if state == "swinging" and prevState ~= "swinging" then
				if fx("fov") then fovPunch = math.max(fovPunch, 7) end
				if fx("shake") then shake = math.max(shake, 0.08) end
			end
			if prevState == "swinging" and state == "none" and fx("fov") then fovPunch = math.max(fovPunch, 6) end -- the fling
			if state == "diving" and prevState ~= "diving" then -- the tuck: quick fov kick + a little rumble
				if fx("fov") then fovPunch = 12 end
				if fx("shake") then shake = math.max(shake, 0.15) end
				if fx("light") then flash = math.max(flash, 1.2) end
				if fx("sparks") then burst:Emit(14) end
			end
			prevState = state
			if c.StateTracker.State == "onRunning" then
				if airTime > 0.3 and lastSpeed > 45 then
					VFX.impact(c, math.clamp((lastSpeed - 45) / 100, 0.15, 1))
				end
				airTime = 0
			else
				airTime = airTime + dt
				lastSpeed = speed
			end

			-- charge aura + converging rings + body glow
			aura.CFrame = CFrame.new(hrp.Position)
			sparks.Rate = (charging and fx("sparks")) and (20 + 140 * charge) or 0
			local pulse = 0.5 + 0.5 * math.sin(tick() * (8 + 14 * charge))
			if charging and fx("rings") then
				local pos, n = ground(c)
				for i, r in ipairs(rings) do
					local p = (tick() * (1.1 + charge) + (i - 1) * 0.5) % 1
					local d = 3 + 11 * (1 - p)
					r.Size = Vector3.new(0.12, d, d)
					r.CFrame = CFrame.lookAt(pos, pos + n) * CFrame.Angles(0, math.pi / 2, 0)
					r.Transparency = 1 - (0.15 + 0.7 * charge) * math.sin(p * math.pi)
					r.Color = RED:Lerp(WHITE, charge)
				end
			else
				for _, r in ipairs(rings) do r.Transparency = 1 end
			end
			if charging and fx("glow") then
				hl.FillColor = (charge >= 0.999) and WHITE:Lerp(RED, pulse) or RED
				hl.FillTransparency = 1 - (0.12 + 0.3 * pulse) * charge
				hl.OutlineTransparency = 1 - (0.3 + 0.7 * charge)
			else
				hl.FillTransparency = approach(hl.FillTransparency, 1, 10, dt)
				hl.OutlineTransparency = approach(hl.OutlineTransparency, 1, 10, dt)
			end
			flash = approach(flash, 0, 7, dt)
			if fx("light") then
				light.Brightness = (charging and (0.6 + 2.6 * charge + ((charge >= 0.999) and 0.8 * pulse or 0)) or 0) + flash
				light.Color = RED:Lerp(WHITE, charge)
				light.Range = 10 + 10 * charge
			else
				light.Brightness = 0
			end

			-- focus look: the world drains of colour and goes soft around the point you aim at, the edges close in
			-- and a heartbeat that speeds up with the charge pulses the vignette
			focusV = approach(focusV, fx("focus") and ce or 0, 7, dt)
			beatT = beatT + dt * (1.2 + 2.4 * focusV) * math.pi * 2
			local thump = (fx("pulse") and focusV > 0.05) and math.max(0, math.sin(beatT)) ^ 7 or 0
			local pop = math.max(0, 1 - (tick() - fullT) / 0.35) * (stagePrev == 3 and 1 or 0) -- ready pop (colour comes back for a blink)
			if focusV > 0.01 then
				cc.Enabled = true
				cc.Saturation = -0.38 * focusV * (1 - 0.8 * pop)
				cc.Contrast = 0.16 * focusV + 0.05 * thump * focusV + 0.1 * pop
				cc.Brightness = -0.05 * focusV + 0.035 * thump * focusV + 0.06 * pop
				cc.TintColor = WHITE:Lerp(Color3.fromRGB(255, 226, 228), focusV):Lerp(WHITE, pop * 0.7)
				local a = 1 - (0.62 + 0.18 * thump) * focusV
				for _, v in ipairs(vigGrad) do
					v.frame.Visible = true
					v.grad.Transparency = NumberSequence.new({ kp(0, a), kp(1, 1) })
				end
			else
				cc.Enabled = false
				for _, v in ipairs(vigGrad) do v.frame.Visible = false end
			end
			-- depth of field: sharp at the aim point, soft everywhere else
			if dof then
				if fx("dof") and focusV > 0.02 then
					local want = 70
					if lastPlan and lastPlan.target then want = (lastPlan.target - cam.CFrame.Position).Magnitude end
					dofDist = approach(dofDist, math.clamp(want, 8, 600), 8, dt)
					dof.Enabled = true
					dof.FocusDistance = dofDist
					dof.InFocusRadius = math.max(14, 45 - 28 * focusV + dofDist * 0.06)
					dof.FarIntensity = 0.5 * focusV
					dof.NearIntensity = 0.22 * focusV
				else
					dof.Enabled = false
					dof.FarIntensity, dof.NearIntensity = 0, 0
				end
			end

			-- speed lines + trails
			lineI = approach(lineI, flying and math.clamp((speed - 55) / 90, 0, 1) or 0, 6, dt)
			local trailOn = fx("trails") and flying and speed > 40
			for _, tr in ipairs(trails) do
				tr.Enabled = trailOn
				tr.Lifetime = 0.3 + 0.3 * lineI
			end
			if fx("lines") and lineI > 0.02 then
				linesFrame.Visible = true
				local diag = cam.ViewportSize.Magnitude / 2
				for _, L in ipairs(lineInfo) do
					L.p = (L.p + dt * (0.9 + 1.6 * lineI) * L.s) % 1
					local r = diag * (0.3 + 0.75 * L.p)
					local len = diag * (0.05 + 0.22 * lineI) * (0.4 + L.p)
					L.f.Position = UDim2.new(0.5, math.cos(L.a) * r, 0.5, math.sin(L.a) * r)
					L.f.Size = UDim2.fromOffset(len, 2)
					L.f.Rotation = math.deg(L.a)
					L.f.BackgroundTransparency = 1 - lineI * 0.55 * math.sin(L.p * math.pi)
				end
			else
				linesFrame.Visible = false
			end

			-- afterimages while flying fast
			ghostT = ghostT - dt
			if fx("ghosts") and flying and speed > 50 and ghostT <= 0 then
				ghostT = 0.07
				spawnGhost(c)
			end

			-- dive: speed streaks off hands + feet, and how deep into the dive we are
			diveV = approach(diveV, state == "diving" and math.clamp((speed - 70) / 140, 0, 1) or 0, 4, dt)
			local dOn = fx("dtrails") and state == "diving" and speed > 105
			local dLife = 0.2 + 0.25 * math.clamp((speed - 105) / 120, 0, 1)
			for _, tr in ipairs(dTrails) do
				tr.Enabled = dOn
				tr.Lifetime = dLife
			end

			-- field of view: tighter while charging, wider with speed, punch on launch / landing
			if math.abs(cam.FieldOfView - lastFov) > 0.05 then baseFov = cam.FieldOfView end -- someone else changed it
			fovPunch = approach(fovPunch, 0, 7, dt)
			local goal = fx("fov") and ((charging and (-11 * ce + 0.8 * thump * focusV) or 0) + 26 * lineI + 9 * diveV - 2.5 * (Spider.diveTell or 0) ^ 2 + fovPunch) or 0
			fovApplied = approach(fovApplied, goal, 9, dt)
			lastFov = math.clamp(baseFov + fovApplied, 20, 120)
			cam.FieldOfView = lastFov

			-- camera shake (position only, so the camera script never drifts)
			local sh = fx("shake") and (shake + (charging and 0.04 * charge * charge or 0) + 0.05 * diveV * diveV) or 0
			if sh > 0.003 then
				cam.CFrame = cam.CFrame * CFrame.new((math.random() - 0.5) * sh, (math.random() - 0.5) * sh, 0)
			end
			shake = approach(shake, 0, 6, dt)

			-- camera work: the camera sells the speed. looks down into a dive, leans into turns, sinks on landings
			local isDive, isGlide = state == "diving", state == "gliding"
			camTurn = approach(camTurn, isDive and (Spider.diveTurn or 0) or (isGlide and (Spider.glideTurn or 0) or 0), 6, dt)
			camRoll = approach(camRoll, fx("roll") and camTurn * (isDive and 0.26 or 0.16) or 0, 8, dt)
			if math.abs(camRoll) > 0.002 then cam.CFrame = cam.CFrame * CFrame.Angles(0, 0, camRoll) end
			dip = approach(dip, 0, 9, dt)
			if dip > 0.01 then cam.CFrame = cam.CFrame * CFrame.new(0, -dip * 0.55, 0) end
			local lookGoal = (isDive and fx("camdive")) and -0.3 * math.clamp((speed - 70) / 120, 0, 1) or 0
			camPitch = approach(camPitch, lookGoal, 3, dt)
			local dP = camPitch - camPitchApplied -- applied as a change, so you can still look around freely
			if math.abs(dP) > 1e-4 then
				camPitchApplied = camPitch
				cam.CFrame = cam.CFrame * CFrame.Angles(dP, 0, 0)
			end
		end
	end


	function Spider.attach(hum)
		Spider.session = Spider.session + 1
		local session = Spider.session
		tracks = {}
		state = "none"
		needRelease = false
		freeFall = false
		slipFall = false
		Spider.pressT, Spider.wallT, Spider.landStart = nil, nil, nil
		Spider.perchLock = nil
		Spider.flipStart, Spider.wallTap, Spider.perchT, Spider.airPose = nil, nil, nil, false
		Spider.momentum, Spider.wallFlipFall = false, false
		pcall(function() -- full pinch range: first person up to far out
			LP.CameraMaxZoomDistance = math.max(LP.CameraMaxZoomDistance, 400)
			LP.CameraMinZoomDistance = 0.5
		end)
		pcall(function() -- no tripping or ragdoll while the script is active
			hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
			hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
		end)
		lastPlan, leapPlan = nil, nil
		flip, flipTarget, flipJoint, flipC0 = 0, false, nil, nil
		dive, bodyYaw, bodyPitch, bodyDirty, chargeSpeed, crouchV = 0, 0, 0, false, 1, 0
		bodyRoll = 0
		glideLift, glideStalled, glideNormal = false, false, nil
		Spider.leapActive = false
		local animator = hum:FindFirstChildOfClass("Animator") or hum:WaitForChild("Animator", 3)
		if animator then
			loadInto(animator, "ceilingIdle", ANIM_IDS.ceilingIdle, true, session)
			loadInto(animator, "charge", ANIM_IDS.charge, true, session)
			loadInto(animator, "wallCharge", ANIM_IDS.wallCharge, true, session)
			loadInto(animator, "wallIdle", ANIM_IDS.wallIdle, true, session)
			loadInto(animator, "preLand", ANIM_IDS.preLand, false, session)
			loadInto(animator, "landIdle", ANIM_IDS.wallIdle, true, session)
			loadInto(animator, "air", ANIM_IDS.air, true, session)
			loadInto(animator, "glide", ANIM_IDS.glide, true, session)
			loadInto(animator, "jump", ANIM_IDS.jump, true, session)
			loadInto(animator, "perch", 83900510950349, true, session) -- Spider-Perch
			loadInto(animator, "swing", 85435476707090, true, session) -- new spiderman swing, looped
			loadInto(animator, "wallFlip", 91583499354581, false, session) -- Backflip
		end
		local hrp = Controller and Controller.HRP
		if hrp then
			extraAtt = Instance.new("Attachment")
			extraAtt.Name = "LeapLiftAtt"
			extraAtt.Parent = hrp
			extraForce = Instance.new("VectorForce")
			extraForce.Name = "LeapLift"
			extraForce.RelativeTo = Enum.ActuatorRelativeTo.World
			extraForce.ApplyAtCenterOfMass = true
			extraForce.Force = Vector3.new(0, 0, 0)
			extraForce.Attachment0 = extraAtt
			extraForce.Parent = hrp
		end
		-- other scripts cancel poses when the Humanoid "walks": report standing still mid-leap
		RUN:UnbindFromRenderStep("SpidermanStill")
		RUN:BindToRenderStep("SpidermanStill", Enum.RenderPriority.Input.Value + 2, function()
			if state ~= "none" then hum:Move(Vector3.zero) end
		end)
		-- last thing each frame: bring back any charge / flight pose something else stopped
		Spider.wanted = {}
		RUN:UnbindFromRenderStep("SpidermanKeepPose")
		RUN:BindToRenderStep("SpidermanKeepPose", Enum.RenderPriority.Last.Value, function() Spider.resolvePose() end)
		if hbConn then hbConn:Disconnect() end
		hbConn = RUN.Heartbeat:Connect(function(dt) Spider.step(dt) end)
		VFX.failed = false
		pcall(function() RUN:UnbindFromRenderStep("SpidermanVFX") end)
		RUN:BindToRenderStep("SpidermanVFX", Enum.RenderPriority.Camera.Value + 1, function(dt) pcall(VFX.update, dt) end)
		pcall(function() RUN:UnbindFromRenderStep("SpidermanFP") end)
		RUN:BindToRenderStep("SpidermanFP", Enum.RenderPriority.Camera.Value + 2, function(dt) pcall(Spider.firstPerson, dt) end)
	end

	function Spider.detach()
		Spider.session = Spider.session + 1
		clearPerchMarkers()
		if hbConn then hbConn:Disconnect() hbConn = nil end
		pcall(function() RUN:UnbindFromRenderStep("SpidermanVFX") end)
		pcall(function() RUN:UnbindFromRenderStep("SpidermanFP") end)
		pcall(function() RUN:UnbindFromRenderStep("SpidermanKeepPose") end)
		pcall(VFX.destroy)
		_G.SpiderFace, _G.SpiderLookScale, _G.SpiderBusy = nil, 1, false -- never stay stuck after dying
		Spider.updateZoom(0, true)
		for _, t in pairs(tracks) do pcall(function() t:Stop(0.1) end) end
		tracks = {}
		if flipJoint and flipC0 then pcall(function() flipJoint[flipProp] = flipC0 end) end
		flip, flipTarget, flipJoint, flipC0 = 0, false, nil, nil
		dive, bodyYaw, bodyPitch, bodyDirty, chargeSpeed, crouchV = 0, 0, 0, false, 1, 0
		if extraForce then pcall(function() extraForce:Destroy() end) extraForce = nil end
		if extraAtt then pcall(function() extraAtt:Destroy() end) extraAtt = nil end
		state = "none"
		needRelease = false
		freeFall = false
		slipFall = false
		glideLift, glideStalled, glideNormal = false, false, nil
		Spider.perchLock = nil
		_G.SpiderLookScale = 1
		_G.SpiderBusy = false
		_G.SpiderEmoting = false
		Spider.leapActive = false
		Spider.focusUpdate(false)
		if Controller then
			Controller.MoveLock = false
			Controller.NoWalkForce = false
		end
	end

	function Spider.endLeap()
		local wasShortLeap = leapPlan and leapPlan.close
		do -- also short if the real flight was short (swing, flip, early cancel...)
			local hrpNow = Controller and Controller.HRP
			if Spider.leapOrigin and hrpNow and (hrpNow.Position - Spider.leapOrigin).Magnitude < SHORT_LAND_DIST then
				wasShortLeap = true
			end
		end
		state = "none"
		freeFall = false
		Spider.leapActive = false
		leapPlan = nil
		glideLift, glideStalled, glideNormal = false, false, nil
		stop("air")
		stop("glide")
		stop("jump")
		Spider.wanted.preLand = nil
		if wasShortLeap then Spider.cutLand() end
		local c = Controller
		if c then
			c.NoWalkForce = false
			c.MoveLock = false
		end
		local t = tracks.preLand
		if t and t.IsPlaying then
			if wasShortLeap then
				-- Short leap: remove the landing stance immediately on touchdown.
				Spider.cutLand()
			else
				-- Long leap: allow the landing stance a brief finish.
				Spider.linger = tick() + 0.35
				task.delay(0.35, function() -- don't cut the pose of a newer leap
					-- the resolver ends it once the linger time is over
				end)
			end
		end
	end

	-- called by the controller whenever jump is held; true = swallow the normal jump
	function Spider.jumpHandler(c)
		if Spider.launchT and tick() - Spider.launchT < 0.3 and (state == "none" or state == "leaping") then
			Spider.pointLaunch(c)
			return true
		end
		if needRelease or state ~= "none" then return true end
		-- sprinted off an edge a moment ago and tap jump in the air: small hop, then head-first dive
		if Spider.ledgeT and tick() - Spider.ledgeT < 0.8 and c.StateTracker.State ~= "onRunning" and Spider.edgeTrick(c) then
			return true
		end
		if c.StateTracker.State == "onRunning" then -- ground, wall or ceiling
			state = "charging"
			perchCharge = Spider.perchLock ~= nil and Spider.perchT ~= nil -- perched when the press came
			idleSince = nil -- the 3 seconds start over after a charge
			chargeStart = tick()
			aimTimer = 0
			lastPlan = nil
			flipTarget = false
			chargeSpeed = 1
			stop("ceilingIdle")
			stop("wallIdle")
			return true
		end
		return false
	end

	function Spider.getCharge()
		if state ~= "charging" then return 0 end
		return math.clamp((tick() - chargeStart - HOLD_MIN) / math.max(CHARGE_TIME, 0.1), 0, 1)
	end

	local function hop(c)
		state = "none"
		c.MoveLock = false
		c.StateTracker:RequestedJump()
		c.HRP.Velocity = c.HRP.Velocity + c.GravityUp * c.Humanoid.JumpPower * 1.2
		-- sprinting + a short jump at an edge: go over it and into a dive
		if (Spider.sprintOn or Spider.sprintHeld) and c.GravityUp.Y > 0.9 and Spider.edgeAhead(c) then
			Spider.pendingDive, Spider.pendingEnd = tick() + 0.16, tick() + 0.9
		end
	end

	function Spider.releaseLeap()
		local c = Controller
		if state ~= "charging" or not c then return end
		local held = tick() - chargeStart
		local amount = Spider.getCharge()
		local fromZip = Spider.zipCharged -- the leap comes off a web-zip perch
		Spider.zipCharged = false
		_G.SpiderLookScale = 1 -- release = normal look speed again
		if perchCharge then -- let go of the perch right before the hop / leap
			perchCharge = false
			Spider.perchLock = nil
			stop("perch")
		end
		stop("charge")
		stop("wallCharge")
		Spider.focusUpdate(false)
		needRelease = true
		if held < HOLD_MIN then
			if math.abs(c.GravityUp.Y) < 0.5 then -- tapped on a wall: a second tap flips off
				Spider.wallTap = { t = tick(), normal = c.GravityUp }
			end
			hop(c)
			return
		end

		-- use the plan you were looking at, so you land exactly on the circle
		local plan = lastPlan
		if plan and plan.target then
			solve(c, plan)
		else
			plan = makePlan(c, amount)
		end
		if not plan.vel then hop(c) return end

		leapPlan = plan
		freeFall = false
		slipFall = false
		Spider.wallFlipFall = false
		bodyYaw, bodyPitch = 0, 0
		state = "leaping"
		leapStart = tick()
		Spider.touchT, Spider.leapAirborne = nil, false
		Spider.leapOrigin = c.HRP.Position
		preLandPlayed = false
		Spider.leapActive = true
		leapStick0 = c.Controls:GetMoveVector()
		c.NoWalkForce = true
		c.MoveLock = true
		c.StateTracker:RequestedJump()
		c.HRP.AssemblyLinearVelocity = plan.vel
		if not Spider.zipping then _G.SpiderSfx("leap") end
		if fromZip then pcall(Spider.launchTrick, c, true, math.max(40, heightAboveGround(c))) end
	end

	---------------- web pull (double tap a spot) ----------------
	do
		local ZIP_SPEED = 220 -- studs per second
		local web, conn

		-- ===== LIMB POSE: bend arms / legs over ANY animation (no new animations needed) =====
		-- Each frame something can ask for a limb to point somewhere (LIMB.req): the web arm points at the anchor,
		-- the dive pulls arms back and legs together. The joint's C0 is turned so that, after the animation's own pose is
		-- applied, the limb ends up pointing the asked way; the forearm / shin straightens out. It eases in and out.
		local LIMB = {}
		Spider.limb = LIMB
		do
			local DEFS = {
				rarm = { "RightUpperArm", "RightShoulder", "RightLowerArm", "RightElbow", "Right Shoulder" },
				larm = { "LeftUpperArm", "LeftShoulder", "LeftLowerArm", "LeftElbow", "Left Shoulder" },
				rleg = { "RightUpperLeg", "RightHip", "RightLowerLeg", "RightKnee", "Right Hip" },
				lleg = { "LeftUpperLeg", "LeftHip", "LeftLowerLeg", "LeftKnee", "Left Hip" },
			}
			local L = {}
			for name in pairs(DEFS) do L[name] = { cur = 0, dirty = false } end
			local jChar
			local function rebuild(char)
				jChar = char
				for name, d in pairs(DEFS) do
					local l = L[name]
					l.sh, l.el, l.c0, l.elC0, l.dirty = nil, nil, nil, nil, false
					local upper = char:FindFirstChild(d[1])
					if upper then -- R15
						l.sh = upper:FindFirstChild(d[2])
						local lower = char:FindFirstChild(d[3])
						l.el = lower and lower:FindFirstChild(d[4])
					else -- R6
						local t = char:FindFirstChild("Torso")
						l.sh = t and t:FindFirstChild(d[5])
					end
					if l.sh then l.c0 = l.sh.C0 end
					if l.el then l.elC0 = l.el.C0 end
				end
			end
			local function restore(l)
				if not l.dirty then return end
				l.dirty = false
				pcall(function()
					if l.sh and l.c0 then l.sh.C0 = l.c0 end
					if l.el and l.elC0 then l.el.C0 = l.elC0 end
				end)
			end
			-- shortest rotation that takes unit vector a onto unit vector b
			local function arc(a, b)
				local d = a:Dot(b)
				if d > 0.9999 then return CFrame.identity end
				local axis = a:Cross(b)
				if d < -0.9999 or axis.Magnitude < 1e-4 then
					axis = a:Cross(Vector3.xAxis)
					if axis.Magnitude < 0.1 then axis = a:Cross(Vector3.zAxis) end
				end
				return CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(d, -1, 1)))
			end
			-- name: rarm / larm / rleg / lleg. w: 0..1 strength. spec: { target = world point } or { dir = direction in the
			-- parent part's space (x = the character's right, -y = towards the feet, +z = backwards) }.
			-- prio: the higher one wins when two things ask for the same limb. rate: how fast it eases in.
			function LIMB.req(name, w, spec, prio, rate)
				local l = L[name]
				if not l then return end
				local now = tick()
				if l.reqW and now - l.reqT < 0.12 and (l.prio or 0) > (prio or 0) then return end
				l.reqW, l.reqT, l.prio, l.rate, l.spec = w, now, prio or 0, rate or 16, spec
			end
			RUN.RenderStepped:Connect(function(dt)
				local char = LP.Character
				if not char then return end
				local stale = jChar ~= char
				if not stale then
					for _, l in pairs(L) do
						if not l.sh or not l.sh.Parent then stale = true end
					end
				end
				if stale then rebuild(char) end
				local now = tick()
				for _, l in pairs(L) do
					local active = l.reqW ~= nil and now - l.reqT < 0.12
					local goal = active and l.reqW or 0
					l.cur = l.cur + (goal - l.cur) * math.min(1, dt * (goal > l.cur and (l.rate or 16) or 9))
					local sh = l.sh
					if sh and sh.Part0 and l.c0 then
						if l.cur < 0.004 then
							restore(l)
							if not active then l.spec, l.reqW = nil, nil end
						elseif l.spec then
							local ok = pcall(function()
								local w = l.cur
								w = w * w * (3 - 2 * w)
								local S = sh.Part0.CFrame * l.c0 -- the joint in the world
								local dj
								if l.spec.target then
									local d = l.spec.target - S.Position
									if d.Magnitude < 0.5 then return end
									dj = S:VectorToObjectSpace(d.Unit)
								else
									dj = l.c0:VectorToObjectSpace(l.spec.dir.Unit)
								end
								local axis = sh.C1:Inverse():VectorToWorldSpace(Vector3.new(0, -1, 0)) -- a limb hangs along its own -Y
								local curDir = sh.Transform:VectorToWorldSpace(axis) -- where the animation points it right now
								sh.C0 = l.c0 * CFrame.identity:Lerp(arc(curDir, dj), w)
								if l.el and l.elC0 then -- straighten the forearm / shin (cancels the animation's bend)
									local te = l.el.Transform
									te = te - te.Position
									l.el.C0 = l.elC0 * CFrame.identity:Lerp(te:Inverse(), w * 0.92)
								end
								l.dirty = true
							end)
							if not ok then restore(l) end
						end
					end
				end
			end)
		end

		local function cut()
			if conn then conn:Disconnect() conn = nil end
			if web then web:Destroy() web = nil end
		end

		-- thin white web line: loose for a moment after the shot, then taut. A web splat sticks where it
		-- lands and the line snaps back into the hand when you let go
		local function drawWeb(c, target, alive, normal)
			cut()
			web = Instance.new("Part")
			web.Name, web.Anchored, web.Transparency = "SpiderWeb", true, 1
			web.CanCollide, web.CanQuery, web.CanTouch = false, false, false
			web.Size = Vector3.new(0.1, 0.1, 0.1)
			web.CFrame = CFrame.new(target)
			web.Parent = workspace.CurrentCamera
			local myWeb = web
			local N, SP = 20, 8
			local function point()
				local a = Instance.new("Attachment")
				a.Parent = myWeb
				return a
			end
			local beams = {}
			local function beam(a0, a1, width, trans)
				local b = Instance.new("Beam")
				b.Attachment0, b.Attachment1 = a0, a1
				b.Width0, b.Width1 = width, width
				b.Color = ColorSequence.new(Color3.new(1, 1, 1))
				b.Transparency = NumberSequence.new(trans)
				b.LightEmission, b.LightInfluence, b.FaceCamera = 0.8, 0, true
				b.Parent = myWeb
				beams[#beams + 1] = { b = b, t = trans }
			end
			local main, side = {}, {}
			for i = 0, N do main[i], side[i] = point(), point() end
			for i = 1, N do
				beam(main[i - 1], main[i], 0.15, 0)
				beam(side[i - 1], side[i], 0.06, 0.5)
			end
			-- splat on the surface (spokes + an inner ring)
			local hasSplat = _G.SpiderCfg.webImpact ~= false and normal ~= nil and normal.Magnitude > 0.1
			local n = hasSplat and normal.Unit or UP
			local t1 = n:Cross(Vector3.new(0, 1, 0))
			if t1.Magnitude < 0.1 then t1 = n:Cross(Vector3.new(1, 0, 0)) end
			t1 = t1.Unit
			local t2 = n:Cross(t1)
			local hub, spoke, ring = point(), {}, {}
			for i = 1, SP do spoke[i], ring[i] = point(), point() end
			for i = 1, SP do
				beam(hub, spoke[i], 0.06, 0.15)
				beam(ring[i], ring[i % SP + 1], 0.05, 0.3)
			end
			local born, dyingT = tick(), nil
			conn = RUN.RenderStepped:Connect(function()
				local char = c.Character
				local hand = char and (char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm") or c.HRP)
				local on = alive and alive() or not alive and state == "leaping" and leapPlan
					and leapPlan.zip and tick() - born <= leapPlan.T + 0.15
				if not hand then return cut() end
				if not on and not dyingT then dyingT = tick() end
				local now = tick()
				local age = now - born
				local k = dyingT and math.min(1, (now - dyingT) / 0.22) or 0
				if not dyingT and _G.SpiderCfg.webArm ~= false then -- the arm points at the anchor while the web is out, drops when it lets go
					Spider.limb.req("rarm", 1, { target = target }, 10, 18)
				end
				if k >= 1 then return cut() end
				local from = hand.Position
				local tip = from:Lerp(target, math.min(1, age / 0.08)) -- shoots out
				local to = tip:Lerp(from, k) -- snaps back when let go
				local line = to - from
				local len = line.Magnitude
				if len < 0.5 then return end
				local frame = CFrame.lookAt(from, to)
				local amp = (_G.SpiderCfg.animatedWebLines ~= false and 2.4 or 0) * math.exp(-age * 7) * (1 - k) -- animated web-line wave toggle
				local turns = math.clamp(len / 16, 1, 4)
				for i = 0, N do
					local p = i / N
					local env = math.sin(p * math.pi)
					local ph = p * turns * math.pi * 2 - age * 28
					local base = from + line * p
					local off = (frame.RightVector * math.sin(ph) + frame.UpVector * math.cos(ph)) * (amp * env)
					main[i].WorldPosition = base + off
					side[i].WorldPosition = base + off + frame.UpVector * (_G.SpiderCfg.animatedWebLines ~= false and math.sin(p * math.pi * 3 + age * 14) * 0.1 * env or 0)
				end
				local sp = hasSplat and math.clamp((age - 0.07) / 0.1, 0, 1) * (1 - k) or 0
				local R = 1.7 * sp
				local hubPos = target + n * 0.06
				hub.WorldPosition = hubPos
				for i = 1, SP do
					local ang = (i / SP) * math.pi * 2
					local dir = t1 * math.cos(ang) + t2 * math.sin(ang)
					spoke[i].WorldPosition = hubPos + dir * R
					ring[i].WorldPosition = hubPos + dir * (R * 0.55)
				end
				if k > 0 then
					for _, bt in ipairs(beams) do
						bt.b.Transparency = NumberSequence.new(bt.t + (1 - bt.t) * k)
					end
				end
			end)
		end

		-- what the middle of the screen is pointing at
		local function aimCenter(c)
			local cam = workspace.CurrentCamera
			local ray = cam:ViewportPointToRay(cam.ViewportSize.X / 2, cam.ViewportSize.Y / 2)
			return AIM.cast(c, ray.Origin, ray.Direction * (_G.SpiderCfg.reach or 1000))
		end

		-- small white dot: faint with nothing in range, solid when you can pull there
		do
			local sg = Instance.new("ScreenGui")
			sg.Name, sg.ResetOnSpawn, sg.IgnoreGuiInset = "SpidermanDot", false, true
			pcall(function() sg.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
			if not sg.Parent then sg.Parent = LP:WaitForChild("PlayerGui") end
			local dot = Instance.new("Frame")
			dot.AnchorPoint, dot.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			dot.Size, dot.BorderSizePixel = UDim2.fromOffset(6, 6), 0
			dot.BackgroundColor3, dot.BackgroundTransparency = Color3.new(1, 1, 1), 0.7
			dot.Parent = sg
			local round = Instance.new("UICorner")
			round.CornerRadius = UDim.new(1, 0)
			round.Parent = dot
			local wait = 0
			RUN.RenderStepped:Connect(function(dt)
				wait = wait + dt
				if wait < 0.1 then return end
				wait = 0
				local c = Controller
				local alive = c and not c.Destroyed and c.HRP and c.HRP.Parent
				dot.Visible = _G.SpiderCfg.doubleTapZip and alive and true or false
				if alive then
					local valid = aimCenter(c) and true or false
					if valid ~= Spider.dotValid then -- the dot pops a little when there is something to zip to
						Spider.dotValid = valid
						game:GetService("TweenService"):Create(dot, TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
							{ Size = UDim2.fromOffset(valid and 10 or 6, valid and 10 or 6), BackgroundTransparency = valid and 0 or 0.7 }):Play()
					end
				end
			end)
		end

		function Spider.webZip()
			local c = Controller
			if not c or c.Destroyed or state == "charging" and tick() - chargeStart > HOLD_MIN then return end
			local res = aimCenter(c)
			if not res then return end
			if state == "swinging" then Spider.swingStop() end
			if state == "leaping" or state == "gliding" or state == "diving" then Spider.endLeap() end
			Spider.wallTap, Spider.perchLock, Spider.flipStart, Spider.momentum = nil, nil, nil, false
			-- reuse the normal leap, then pull it straight and fast
			lastPlan = { target = res.Position, normal = res.Normal, inst = res.Instance, reason = "" }
			state, chargeStart = "charging", tick() - 10
			Spider.zipping = true -- zip has its own sound, not the leap one
			Spider.releaseLeap()
			Spider.zipping = false
			local plan = leapPlan
			if state ~= "leaping" or not plan then return end
			local away = plan.goal - c.HRP.Position
			plan.zip, plan.close, plan.gEff = true, false, 0
			Spider.zipPlan, Spider.launchT, Spider.launchQueued = plan, nil, false
			plan.T = math.clamp(away.Magnitude / ZIP_SPEED, 0.25, 3)
			plan.start = c.HRP.Position
			-- speed profile: eases up to speed (no instant yank), peaks mid-pull, arrives still moving (~60%)
			plan.zipPoly, plan.zipArc = true, math.clamp(away.Magnitude * 0.05, 0, 8)
			c.HRP.AssemblyLinearVelocity = away / plan.T * 0.3 + UP * (plan.zipArc * math.pi / plan.T)
			drawWeb(c, res.Position, nil, res.Normal)
			_G.SpiderSfx("zip")
		end

		-- swing tuning (physics = pendulum on a tether, then a few "spider-man cheats" on top)
		local SW = {
			STEER = 95,            -- studs/s^2 of push toward the stick
			TURN = 2.2,            -- how fast your speed bends toward the stick
			STALL_MIN = 60,        -- below this flat speed you get nudged forward so you never hang still
			DOWNSWING = 45,        -- extra speed gained while falling on the rope
			REEL = 5,              -- studs/s the web slowly reels in (more speed on the way up)
			KEEP = 0.7,            -- speed that survives the web catching you: 1 = arcade, 0 = real pendulum
			CLEAR = 9,             -- studs of clearance above the ground the rope tries to keep
			IDEAL = 85,            -- anchor distance the picker likes best
			MAX = 250,
			ROLL = math.rad(22), ROLL_SIGN = 1, -- lean into turns (flip ROLL_SIGN if it leans out)
		}

		---------------- web swing (hold the WEB button or Q) ----------------
		function Spider.swingStart()
			local c = Controller
			if not c or c.Destroyed or state == "swinging" or state == "charging" then return end
			local hrp = c.HRP
			local camera = workspace.CurrentCamera
			if not camera then return end
			local res, best = nil, math.huge
			local look = camera.CFrame.LookVector
			local ahead = Vector3.new(look.X, 0, look.Z)
			ahead = ahead.Magnitude > 0.01 and ahead.Unit or hrp.CFrame.LookVector
			-- lead the anchor along where you are already going, not only where the camera looks
			local vNow = hrp.AssemblyLinearVelocity
			local vFlat = Vector3.new(vNow.X, 0, vNow.Z)
			if vFlat.Magnitude > 25 then
				local mix = ahead * 0.5 + vFlat.Unit * 0.5
				if mix.Magnitude > 0.1 then ahead = mix.Unit end
			end
			local function try(dir, off)
				local hit = AIM.cast(c, hrp.Position, dir.Unit * 300)
				if not hit or hit.Position.Y < hrp.Position.Y + 10 then return end
				local delta = hit.Position - hrp.Position
				local dist = delta.Magnitude
				local horiz = math.max(1, Vector3.new(delta.X, 0, delta.Z).Magnitude)
				local ang = atan2(delta.Y, horiz) -- a good swing anchors up and ahead (about 35-60 degrees)
				local score = math.abs(dist - SW.IDEAL) * 0.5 + off * 2 + (dist < 30 and (30 - dist) * 3 or 0)
					+ math.abs(ang - math.rad(48)) * 22
				if score < best then res, best = hit, score end
			end
			for _, yaw in ipairs({ 0, -20, 20, -45, 45, -70, 70 }) do
				local flat = CFrame.Angles(0, math.rad(yaw), 0):VectorToWorldSpace(ahead)
				for _, up in ipairs({ 0.5, 1, 1.8 }) do try(flat + UP * up, math.abs(yaw)) end
			end
			if not res then try(UP, 0) end
			if not res and _G.SpiderCfg.airswing then
				res = { Position = hrp.Position + (ahead + UP * 1.2).Unit * 70 }
			end
			if not res then return end
			local fromDive = state == "diving"
			if state == "leaping" or state == "gliding" or state == "diving" then Spider.endLeap() end
			local anchor = res.Position
			local grounded = c.StateTracker.State == "onRunning" and math.abs(vNow.Y) < 12
			-- out of a dive the web starts at full length; from the ground a shorter rope gives a tighter, faster arc
			local len = (anchor - hrp.Position).Magnitude * (fromDive and 1 or (grounded and 0.82 or 0.9))
			local floor = AIM.cast(c, hrp.Position, Vector3.new(0, -500, 0))
			if floor then len = math.min(len, math.max(15, anchor.Y - floor.Position.Y - SW.CLEAR)) end
			local v0 = hrp.AssemblyLinearVelocity
			local toAnc = Vector3.new(anchor.X - hrp.Position.X, 0, anchor.Z - hrp.Position.Z)
			local dirF = toAnc.Magnitude > 1 and toAnc.Unit or ahead
			if grounded then
				-- really on the ground: spring off first, and keep the speed you already have
				c.StateTracker:RequestedJump()
				hrp.AssemblyLinearVelocity = Vector3.new(v0.X, 0, v0.Z) + UP * 52 + dirF * 38
			else
				-- already in the air (small leap, hop...): a web yank, so the swing never starts slow
				local sp = Vector3.new(v0.X, 0, v0.Z).Magnitude
				if sp < 55 then hrp.AssemblyLinearVelocity = v0 + dirF * (55 - sp) end
			end
			Spider.swing = { anchor = anchor, len = len, baseLen = len, born = tick(), blend = fromDive and tick() + 0.5 or nil }
			Spider.swingRoll = 0
			if Spider.diveHeld then Spider.diveBlock = true end -- the web you just fired beats a dive button still held down
			if fromDive then
				Spider.fadeUntil, Spider.swingBlendT = tick() + 0.3, tick() + 0.5
				play("swing"); stop("air"); stop("glide"); stop("jump") -- swing pose requested this frame, no empty gap
				Spider.diveRoll = 0
			end
			state, slipFall, Spider.momentum, Spider.perchLock, Spider.wallTap = "swinging", false, false, nil, nil
			_G.SpiderSfx("swing")
			stop("preLand")
			c.MoveLock, c.NoWalkForce, c.GravityUp = true, true, UP
			needRelease = c.Controls:IsJumping()
			drawWeb(c, anchor, function() return state == "swinging" end, res.Normal)
		end

		function Spider.swingStop()
			local c = Controller
			if state ~= "swinging" or not c then return end
			stop("swing")
			state, needRelease = "none", true
			c.MoveLock, c.NoWalkForce = false, true -- keep the momentum until you land
			Spider.momentum, Spider.momentumT = true, tick()
			slipFall, slipFallStart = true, tick()
			Spider.airPose, Spider.wallFlipFall, Spider.landStart = true, false, nil
			-- Release along the rope's tangent: preserve the actual swing arc instead of
			-- giving every release the same upward kick.
			local hrp = c.HRP
			local v = hrp.AssemblyLinearVelocity
			local sw = Spider.swing
			local tangent = v
			if sw and sw.anchor then
				local radial = hrp.Position - sw.anchor
				if radial.Magnitude > 0.01 then
					local out = radial.Unit
					tangent = v - out * v:Dot(out)
				end
			end
			if tangent.Magnitude < 1 then
				local look = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.LookVector
				tangent = look and Vector3.new(look.X, 0, look.Z) or v
			end
			local launchDir = tangent.Magnitude > 0.01 and tangent.Unit or UP
			local boost = math.clamp(v.Magnitude * 0.08, 8, 20)
			hrp.AssemblyLinearVelocity = v + launchDir * boost + UP * (v.Y > 0 and 8 or 4)
			Spider.swing = nil
			-- any release high enough gets a trick, rising or falling
			local relH = heightAboveGround(c)
			if relH >= Spider.TRICK_MIN_HEIGHT then
				if _G.SpiderCfg.autoTricks == false then
					Spider.trickWin = { t0 = tick(), dur = 2.2 } -- no automatic trick: flick / circle the stick
				else
				local kind = math.random(1, 4)
				Spider.relTrick = { t = tick(), kind = kind }
				pcall(Spider.showTrick, kind, relH)
				end
			end
		end

		function Spider.swingStep(c, dt, want)
			-- Large frame stalls can otherwise turn acceleration into a sudden velocity spike.
			-- Limit one swing integration step while preserving normal 20+ FPS behavior.
			dt = math.min(tonumber(dt) or (1 / 60), 1 / 20)
			local hrp, sw = c.HRP, Spider.swing
			local v = hrp.AssemblyLinearVelocity
			local v0 = v
			local off = hrp.Position - sw.anchor
			local d = off.Magnitude
			-- A character can briefly cross the anchor itself; zero.Unit is not a safe rope direction.
			local out = d > 0.001 and off.Unit or UP
			local rollGoal = 0

			-- steering: bend the speed you have toward the stick (no free energy), plus a gentle push
			if want and want.Magnitude > 0.05 then
				local str = math.min(1, want.Magnitude)
				want = want.Unit
				local flat = Vector3.new(v.X, 0, v.Z)
				if flat.Magnitude > 1 then
					flat = flat:Lerp(want * flat.Magnitude, math.min(1, dt * SW.TURN * str))
					v = Vector3.new(flat.X, v.Y, flat.Z)
					local right = flat.Unit:Cross(UP)
					rollGoal = math.clamp(want:Dot(right) * str, -1, 1) * SW.ROLL * SW.ROLL_SIGN
				end
				v = v + want * (SW.STEER * str * dt)
			end
			Spider.swingRoll = (Spider.swingRoll or 0) + (rollGoal - (Spider.swingRoll or 0)) * math.min(1, dt * 5)
			if v.Y < 0 and v.Magnitude > 1 then v = v + v.Unit * (SW.DOWNSWING * dt) end -- the downswing builds speed
			local run = Vector3.new(v.X, 0, v.Z)
			if want and run.Magnitude < SW.STALL_MIN then v = v + want * (130 * dt) end -- never stall

			-- rope length eases toward its goal (ground clearance, slow reel-in) instead of snapping
			sw.clearT = (sw.clearT or 0) - dt
			if sw.clearT <= 0 then
				sw.clearT = 0.06
				local fl = AIM.cast(c, hrp.Position, Vector3.new(0, -300, 0))
				sw.maxLen = fl and math.max(14, sw.anchor.Y - fl.Position.Y - SW.CLEAR) or math.huge
			end
			sw.baseLen = math.max(15, sw.baseLen - SW.REEL * dt)
			local goalLen = math.min(sw.baseLen, sw.maxLen or math.huge)
			sw.len = sw.len + (goalLen - sw.len) * math.min(1, dt * (goalLen < sw.len and 5 or 2))

			if d > sw.len then -- the web is tight: it redirects you, it doesn't stop you
				local radial = v:Dot(out)
				if radial > 0 then
					local speed = v.Magnitude
					local along = v - out * radial
					local am = along.Magnitude
					v = am > 1 and along.Unit * (am + (speed - am) * SW.KEEP) or along
				end
				v = v - out * math.min(24, (d - sw.len) * 4)
			end

			-- walls: slide along them and get nudged off instead of dead-stopping
			local flatNow = Vector3.new(v.X, 0, v.Z)
			if flatNow.Magnitude > 30 then
				local hit = workspace:Raycast(hrp.Position, flatNow.Unit * 8, rayParams(c))
				if hit and math.abs(hit.Normal.Y) < 0.6 then
					local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
					if n.Magnitude > 0.01 then
						n = n.Unit
						local into = v:Dot(n)
						if into < 0 then
							v = v - n * into * 0.9 + n * math.min(10, -into * 0.2)
							if _G.SpiderCfg.cornerSwing ~= false then
								local tangent = Vector3.new(-n.Z, 0, n.X)
								if tangent:Dot(flatNow) < 0 then tangent = -tangent end
								v = v + tangent * math.min(12, -into * 0.16) -- guide the arc around the edge
							end
						end
					end
				end
			end
			if v.Magnitude > SW.MAX then v = v.Unit * SW.MAX end
			if sw.blend and tick() < sw.blend then v = v0:Lerp(v, math.min(1, dt * 9)) end -- ease the dive speed onto the rope
			hrp.AssemblyLinearVelocity = v

			local flatV, toAnchor = Vector3.new(v.X, 0, v.Z), Vector3.new(-off.X, 0, -off.Z)
			if _G.SpiderCfg.swingChain == true and tick() - sw.born > 0.35 and flatV:Dot(toAnchor) < 0 and -out.Y < 0.8
				and tick() - (sw.retry or 0) > 0.2 then
				sw.retry = tick()
				state = "none"
				Spider.swingStart()
				if state ~= "swinging" then
					state = "swinging" -- nothing new in reach
					if _G.SpiderCfg.swingRelease == true then
						Spider.swingStop() -- let go past the anchor and keep the speed instead of being yanked back
						return
					end
				end
			end
			local feet = c.Humanoid.HipHeight + hrp.Size.Y / 2 + _G.SpidermanLift + 3
			if AIM.cast(c, hrp.Position, Vector3.new(0, -feet, 0)) then -- last-ditch: skim over the floor instead of landing
				local vy = v.Y + (math.max(v.Y, 35) - v.Y) * math.min(1, dt * 12)
				hrp.AssemblyLinearVelocity = Vector3.new(v.X, vy, v.Z)
			end
		end

		do
			local UIS = game:GetService("UserInputService")
			local sg = Instance.new("ScreenGui")
			sg.Name, sg.ResetOnSpawn = "SpidermanSwing", false
			pcall(function() sg.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
			if not sg.Parent then sg.Parent = LP:WaitForChild("PlayerGui") end
			local b = Instance.new("TextButton")
			b.Visible = _G.SpiderCfg.webSwing ~= false
			b.Size, b.Position = UDim2.fromOffset(60, 60), UDim2.new(1, -190, 1, -110)
			b.BackgroundColor3, b.BackgroundTransparency = Color3.fromRGB(15, 15, 17), 0.35
			b.Text, b.Font, b.TextSize, b.TextColor3 = "web", Enum.Font.Code, 15, Color3.new(1, 1, 1)
			b.Parent = sg
			local round = Instance.new("UICorner")
			round.CornerRadius = UDim.new(1, 0)
			round.Parent = b
			local held
			b.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					held = input
					if _G.SpiderCfg.webSwing ~= false then Spider.swingStart() end
				end
			end)
			UIS.InputBegan:Connect(function(input, processed)
				if _G.SpiderCfg.webSwing ~= false and not processed and input.KeyCode == Enum.KeyCode.Q then held = input Spider.swingStart() end
			end)
			UIS.InputEnded:Connect(function(input)
				if held and (input == held or input.KeyCode == Enum.KeyCode.Q) then
					held = nil
					Spider.swingStop()
				end
			end)
			-- sit right above the phone's jump button, whatever the screen size
			task.spawn(function()
				while sg.Parent do
					local pg = LP:FindFirstChild("PlayerGui")
					local jump = pg and pg:FindFirstChild("JumpButton", true)
					if jump and jump.AbsoluteSize.X > 0 then
						b.AnchorPoint = Vector2.new(0.5, 1)
						b.Position = UDim2.fromOffset(jump.AbsolutePosition.X + jump.AbsoluteSize.X / 2, jump.AbsolutePosition.Y - 14)
					end
					if held and _G.SpiderCfg.webSwing ~= false and state ~= "swinging" then Spider.swingStart() end
					if _G.SpiderCfg.webSwing == false then b.Visible = false; if held then held = nil; Spider.swingStop() end else b.Visible = true end
					task.wait(0.15)
				end
			end)
		end

		-- dive + sprint buttons: Roblox's own round touch-button image (the jump button sprite), turned to point
		-- down / forward. HOLD dive = dive, let go = pull out (F on PC). Sprint = toggle (hold left shift on PC)
		do
			local UIS = game:GetService("UserInputService")
			local sg = Instance.new("ScreenGui")
			sg.Name, sg.ResetOnSpawn = "SpidermanActions", false
			pcall(function() sg.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
			if not sg.Parent then sg.Parent = LP:WaitForChild("PlayerGui") end
			local SHEET = "rbxasset://textures/ui/Input/TouchControlsSheetV2.png"
			local NORMAL, PRESSED = Vector2.new(1, 146), Vector2.new(146, 146)
			local function mk(rot, label)
				local b = Instance.new("ImageButton")
				b.Size, b.AnchorPoint, b.Rotation = UDim2.fromOffset(60, 60), Vector2.new(0.5, 1), rot
				b.BackgroundTransparency, b.AutoButtonColor = 1, false
				b.Image, b.ImageRectOffset, b.ImageRectSize = SHEET, NORMAL, Vector2.new(144, 144)
				b.Parent = sg
				local t = Instance.new("TextLabel")
				t.AnchorPoint, t.Size, t.BackgroundTransparency = Vector2.new(0.5, 0), UDim2.fromOffset(60, 12), 1
				t.Text, t.Font, t.TextSize = label, Enum.Font.GothamBold, 10
				t.TextColor3, t.TextStrokeColor3, t.TextStrokeTransparency = Color3.new(1, 1, 1), Color3.new(0, 0, 0), 0.4
				t.Parent = sg
				return b, t
			end
			local diveB, diveL = mk(180, "DIVE")
			local sprintB, sprintL = mk(90, "SPRINT")
			local diveInput
			diveB.InputBegan:Connect(function(input)
				if diveInput or (input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1) then return end
				diveInput = input
				Spider.diveHold(true)
			end)
			sprintB.Activated:Connect(function() Spider.sprintOn = not Spider.sprintOn end)
			UIS.InputBegan:Connect(function(input, processed)
				if processed then return end
				if input.KeyCode == Enum.KeyCode.LeftShift then Spider.sprintHeld = true end
				if input.KeyCode == Enum.KeyCode.F then Spider.diveHold(true) end
			end)
			UIS.InputEnded:Connect(function(input)
				if input.KeyCode == Enum.KeyCode.LeftShift then Spider.sprintHeld = false end
				if input.KeyCode == Enum.KeyCode.F then Spider.diveHold(false) end
				if diveInput and input == diveInput then
					diveInput = nil
					Spider.diveHold(false)
				end
			end)
			task.spawn(function()
				while sg.Parent do
					local cfg = _G.SpiderCfg
					local pg = LP:FindFirstChild("PlayerGui")
					local jump = pg and pg:FindFirstChild("JumpButton", true)
					local x1, y1, x2, y2
					if jump and jump.AbsoluteSize.X > 0 then
						-- left of the phone's jump button
						x1, y1 = jump.AbsolutePosition.X - 46, jump.AbsolutePosition.Y + jump.AbsoluteSize.Y
						x2, y2 = x1, y1 - 70
						diveB.Position, sprintB.Position = UDim2.fromOffset(x1, y1), UDim2.fromOffset(x2, y2)
						diveL.Position, sprintL.Position = UDim2.fromOffset(x1, y1 - 24), UDim2.fromOffset(x2, y2 - 24)
					else
						diveB.Position, sprintB.Position = UDim2.new(1, -270, 1, -40), UDim2.new(1, -270, 1, -110)
						diveL.Position, sprintL.Position = UDim2.new(1, -270, 1, -64), UDim2.new(1, -270, 1, -134)
					end
					local showDive, showSprint = cfg.diveBtn ~= false, cfg.sprintBtn ~= false
					diveB.Visible, diveL.Visible, sprintB.Visible, sprintL.Visible = showDive, showDive, showSprint, showSprint
					local sOn = Spider.sprintOn or Spider.sprintHeld
					sprintL.Text = "SPRINT"
					sprintB.ImageRectOffset = sOn and PRESSED or NORMAL
					sprintB.ImageColor3 = sOn and Color3.fromRGB(255, 190, 110) or Color3.new(1, 1, 1)
					diveB.ImageRectOffset = (Spider.diveHeld or state == "diving") and PRESSED or NORMAL
					diveB.ImageTransparency = 0
					task.wait(0.1)
				end
			end)
		end

		local lastTime, lastPos = 0, nil
		local function tap(pos, processed)
			if processed or _G.SpiderCfg.doubleTapZip == false then lastTime, lastPos = 0, nil; return end
			local p = Vector2.new(pos.X, pos.Y)
			if tick() - lastTime < 0.35 and lastPos and (p - lastPos).Magnitude < 60 then
				lastTime = 0
				Spider.webZip() -- always goes to the dot, wherever you tapped
			else
				lastTime, lastPos = tick(), p
			end
		end
		local UIS = game:GetService("UserInputService")
		UIS.TouchTapInWorld:Connect(tap)
		UIS.InputBegan:Connect(function(input, processed)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then tap(input.Position, processed) end
		end)
	end

	---------------- glide ----------------
	-- stick -> world direction (same mapping the controller uses, with gravity straight down)
	local function stickWorldDir(mv)
		local camera = workspace.CurrentCamera
		local cam = camera and camera.CFrame or (Controller and Controller.HRP and Controller.HRP.CFrame) or CFrame.new()
		local look = cam.LookVector
		local f = (math.abs(look.Y) > 0.5) and (-math.sign(look.Y) * cam.UpVector) or look
		f = Vector3.new(f.X, 0, f.Z)
		if f.Magnitude < 0.01 then return nil end
		f = f.Unit
		return f * (-mv.Z) + f:Cross(UP) * mv.X
	end

	local function startGlide(c, fromLeap)
		glideFromLeap = fromLeap == true
		local hrp = c.HRP
		local vel = hrp.AssemblyLinearVelocity
		local h = Vector3.new(vel.X, 0, vel.Z)
		if h.Magnitude > 1 then
			glideDir = h.Unit
		else
			local lv = hrp.CFrame.LookVector
			local flat = Vector3.new(lv.X, 0, lv.Z)
			glideDir = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
		end
		glideSpeed = math.clamp(h.Magnitude, GLIDE_START_MIN, GLIDE_START_MAX)
		glideStart = tick()
		glideLift, glideStalled, glideNormal = false, false, nil
		state = "gliding"
		needRelease = true -- the hold that started it must be let go before a tap can cancel
		Spider.wallT = nil
		freeFall = false
		Spider.leapActive = false
		leapPlan = nil
		stop("air")
		stop("preLand")
		c.NoWalkForce = true
		c.MoveLock = true
	end

	local function glideStep(c, dt, jumping)
		local cfg, hrp = _G.SpiderCfg, c.HRP
		local vel = hrp.AssemblyLinearVelocity
		local age = tick() - glideStart
		local feet = c.Humanoid.HipHeight + hrp.Size.Y / 2 + _G.SpidermanLift
		local params = rayParams(c)

		-- tap jump again = fold the wings and drop
		if jumping and not needRelease and age > 0.5 then
			needRelease = true
			Spider.endLeap()
			slipFall, slipFallStart = true, tick()
			-- fold the wings but keep flying forward: no walk force eating the speed, air pose while falling
			Spider.momentum, Spider.momentumT = true, tick()
			Spider.wallFlipFall = false
			Spider.airPose, Spider.landStart = true, nil
			c.NoWalkForce = true
			return
		end
		-- only a real floor under your feet ends the glide
		local floor = workspace:Raycast(hrp.Position, Vector3.new(0, -(feet + 1 + math.max(0, -vel.Y) * dt), 0), params)
		if age > 0.3 and vel.Y <= 2 and floor and floor.Normal.Y > 0.6 then
			if vel.Y < -5 then Spider.idleHold = tick() + 0.35 end -- came down onto it: landing pose plays now, on the ground
			Spider.endLeap()
			return
		end

		-- bank towards the stick, smoothly
		Spider.glideTurn = 0
		local mv = c.Controls:GetMoveVector()
		-- no stick: follow the camera. stick: steer relative to it
		local want = stickWorldDir(mv.Magnitude > 0.1 and mv or Vector3.new(0, 0, -1))
		if want and want.Magnitude > 0.05 then
			local strength = math.min(1, want.Magnitude)
			want = want.Unit
			local a = atan2(-(glideDir.X * want.Z - glideDir.Z * want.X), glideDir:Dot(want))
			local maxStep = math.rad(cfg.turn) * strength * dt
			local stepA = math.clamp(a, -maxStep, maxStep)
			glideDir = CFrame.Angles(0, stepA, 0):VectorToWorldSpace(glideDir).Unit
			Spider.glideTurn = dt > 0 and math.clamp(stepA / dt / math.max(0.01, math.rad(cfg.turn)), -1, 1) or 0
		end

		-- walls: head-on and wide = land on it, anything else = slide past
		local ahead = glideDir * math.clamp(glideSpeed * 0.12, 4, 14)
		local hit = workspace:Raycast(hrp.Position, ahead, params)
		if hit and math.abs(hit.Normal.Y) < 0.6 then
			local side = glideDir:Cross(UP) * 3
			if glideDir:Dot(-hit.Normal) > 0.8 and workspace:Raycast(hrp.Position + side, ahead * 1.3, params)
				and workspace:Raycast(hrp.Position - side, ahead * 1.3, params) then
				glideNormal = hit.Normal
				Spider.wallT = Spider.wallT or tick()
				play("landIdle")
				stop("glide")
				if c.StateTracker.State == "onRunning" or tick() - Spider.wallT > 0.4 then
					Spider.endLeap()
				end
				return
			end
			local n = Vector3.new(hit.Normal.X, 0, hit.Normal.Z).Unit
			local slide = glideDir - n * math.min(0, glideDir:Dot(n))
			glideDir = (slide + n * 0.35).Unit
		end
		glideNormal, Spider.wallT = nil, nil

		-- flight model: nose down gains speed, nose up trades speed for height
		local camera = workspace.CurrentCamera
		local look = camera and camera.CFrame.LookVector.Y or hrp.CFrame.LookVector.Y
		local pitch = math.clamp(math.asin(math.clamp(look, -1, 1)) + math.rad(12), math.rad(-60), math.rad(40))
		if glideSpeed < 28 then glideStalled = true elseif glideSpeed > 45 then glideStalled = false end
		if glideStalled then pitch = math.rad(-35) end -- stall: nose drops until you have speed again
		glideSpeed = glideSpeed - (60 * math.sin(pitch) + 1 + glideSpeed * 0.025) * dt
		glideSpeed = math.clamp(glideSpeed, 20, cfg.speed)
		local sink = cfg.sink
		if cfg.endless then -- no speed loss, no sink, no stall: you only go down if you look down
			glideStalled, sink = false, 0
			pitch = math.clamp(math.asin(math.clamp(look, -1, 1)) + math.rad(12), math.rad(-60), math.rad(40))
			if math.abs(pitch) < math.rad(7) then pitch = 0 end
			glideSpeed = math.max(glideSpeed, 75)
		end
		local goal = glideDir * (glideSpeed * math.cos(pitch)) + Vector3.new(0, glideSpeed * math.sin(pitch) - sink, 0)
		hrp.AssemblyLinearVelocity = vel:Lerp(goal, math.min(1, dt * 5))
		glideLift = true

		-- a glide that came out of a leap starts the landing stance PRELAND_TIME before touchdown;
		-- any other glide (dive pull-out etc.) only gets it on the ground, see the floor check above
		if glideFromLeap and vel.Y < -5 and workspace:Raycast(hrp.Position, Vector3.new(0, vel.Y * PRELAND_TIME - feet, 0), params) then
			play("preLand")
			stop("glide")
		else
			play("glide")
			stop("preLand")
		end
		stop("air")
	end

	---------------- DIVE: fall for a moment and you tuck into a head-first dive ----------------
	-- cancelled by: web swing, web zip, jump (pulls out into a glide), landing, or turning it off in the panel
	Spider.GLIDE_BANK, Spider.GLIDE_BANK_SIGN = math.rad(26), 1 -- the glide leans into turns (flip the sign if it leans out)
	local DIVE = { DELAY = 0.9, MIN_H = 80, MAX_SPEED = 230, ACCEL = 170, TUCK = 0.3, BANK = math.rad(38), BANK_SIGN = 1,
		dir = Vector3.new(0, 0, -1), speed = 0, h = 0, h0 = 0, t0 = 0, fallT = 0 }
	-- BANK_SIGN: flip to -1 if the body leans OUT of the turn instead of into it

	function DIVE.start(c)
		local hrp = c.HRP
		local vel = hrp.AssemblyLinearVelocity
		local h = Vector3.new(vel.X, 0, vel.Z)
		if h.Magnitude > 1 then
			DIVE.dir = h.Unit
		else
			local lv = hrp.CFrame.LookVector
			local flat = Vector3.new(lv.X, 0, lv.Z)
			DIVE.dir = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
		end
		-- keep the speed you came in with: a dive out of a swing / leap is a swoop, not a drop
		DIVE.h0 = math.min(h.Magnitude, 80)
		DIVE.h, DIVE.speed, DIVE.t0, DIVE.fallT = DIVE.h0, math.max(-vel.Y, 40), tick(), 0
		state = "diving"
		needRelease = c.Controls:IsJumping() -- a jump held from before must be let go first
		slipFall, Spider.momentum, Spider.airPose = false, false, false
		Spider.wallT, Spider.wallFlipFall, Spider.flipStart, Spider.flipDone = nil, false, nil, nil
		freeFall = false
		Spider.leapActive, leapPlan = false, nil
		stop("wallFlip")
		stop("preLand")
		Spider.diveFlare, Spider.diveRoll, Spider.diveTurn, Spider.diveTell = 0, 0, 0, 0
		DIVE.swooped = false
		c.NoWalkForce, c.MoveLock, c.GravityUp = true, true, UP
	end

	function DIVE.step(c, dt, jumping)
		local cfg, hrp = _G.SpiderCfg, c.HRP
		local vel = hrp.AssemblyLinearVelocity
		local params = rayParams(c)
		local age = tick() - DIVE.t0
		local feet = c.Humanoid.HipHeight + hrp.Size.Y / 2 + _G.SpidermanLift

		-- jump = pull out of the dive into a glide
		if jumping and not needRelease and age > 0.25 then
			startGlide(c)
			return
		end
		

		local floor = workspace:Raycast(hrp.Position, Vector3.new(0, -600, 0), params)
		local dist = floor and (hrp.Position.Y - floor.Position.Y - feet) or math.huge
		if age > 0.25 and (c.StateTracker.State == "onRunning" or dist < 1) then
			Spider.endLeap()
			return
		end

		-- steer with the stick (and bank into the turn); no stick = keep most of the speed you came in with
		local mv = c.Controls:GetMoveVector()
		local want = mv.Magnitude > 0.1 and stickWorldDir(mv) or nil
		local turnRate = 0
		if want and want.Magnitude > 0.05 then
			local strength = math.min(1, want.Magnitude)
			want = want.Unit
			local a = atan2(-(DIVE.dir.X * want.Z - DIVE.dir.Z * want.X), DIVE.dir:Dot(want))
			local maxStep = math.rad(cfg.turn) * strength * dt
			local stepA = math.clamp(a, -maxStep, maxStep)
			DIVE.dir = CFrame.Angles(0, stepA, 0):VectorToWorldSpace(DIVE.dir).Unit
			turnRate = dt > 0 and stepA / dt or 0
			DIVE.h = DIVE.h + (math.max(DIVE.h0 * 0.85, 46) - DIVE.h) * math.min(1, dt * 3)
		else
			DIVE.h = DIVE.h + (math.max(DIVE.h0 * 0.6, 14) - DIVE.h) * math.min(1, dt * 1.2)
		end
		if DIVE.h > 1 and workspace:Raycast(hrp.Position, DIVE.dir * 5, params) then DIVE.h = 0 end -- don't grind along a wall
		local rollGoal = math.clamp(turnRate / math.max(0.01, math.rad(cfg.turn)), -1, 1) * DIVE.BANK * DIVE.BANK_SIGN
		Spider.diveRoll = (Spider.diveRoll or 0) + (rollGoal - (Spider.diveRoll or 0)) * math.min(1, dt * 6)
		Spider.diveTurn = math.clamp(turnRate / math.max(0.01, math.rad(cfg.turn)), -1, 1) -- -1..1, + = turning left (the camera leans with it)

		-- gravity-like pull: a short hang in the tuck, then it drops harder and harder, easing off near top speed
		local tuck = math.clamp(age / DIVE.TUCK, 0, 1)
		local safe = math.clamp(dist * 2.2, 28, DIVE.MAX_SPEED)
		if DIVE.speed < safe then
			local ease = 1 - (DIVE.speed / DIVE.MAX_SPEED) ^ 2
			DIVE.speed = math.min(safe, DIVE.speed + DIVE.ACCEL * (0.3 + 0.7 * tuck) * (0.4 + ease) * dt)
		else
			-- pulling out near the ground: the fall turns into forward speed (a swoop) instead of just braking
			local cut = math.min(DIVE.speed - safe, 650 * dt)
			if not DIVE.swooped and cut > 0 and dist < 26 then -- the pull-out: dust, ring and a g-force squeeze
				DIVE.swooped = true
				pcall(function() Spider.vfx.pullout(c, math.clamp(DIVE.speed / DIVE.MAX_SPEED, 0.25, 1), true) end)
			end
			DIVE.speed = DIVE.speed - cut
			DIVE.h = math.min(DIVE.h + cut * 0.65, 120)
		end
		hrp.AssemblyLinearVelocity = vel:Lerp(DIVE.dir * DIVE.h + Vector3.new(0, -DIVE.speed, 0), math.min(1, dt * (age < DIVE.TUCK and 9 or 7)))

		-- dive pose: the flat "Fly Me" pose, pitched nose-down along the fall; flares out close to the ground
		Spider.diveFlare = dist < 45 and math.clamp(1 - dist / 45, 0, 1) * 0.8 or 0
		-- streamlined body: arms swept back along the sides, legs straight and together. This is what makes a dive look
		-- different from a glide (spread wings). Near the ground the pose lets go and the wings open to catch the air.
		if (cfg.fx == nil or cfg.fx.dpose ~= false) and Spider.limb then
			local pw = math.clamp(age / 0.2, 0, 1) * (1 - Spider.diveFlare / 0.8)
			if pw > 0.02 then
				Spider.limb.req("rarm", pw, { dir = Vector3.new(0.14, -1, 0.1) }, 1, 14)
				Spider.limb.req("larm", pw, { dir = Vector3.new(-0.14, -1, 0.1) }, 1, 14)
				Spider.limb.req("rleg", pw, { dir = Vector3.new(-0.03, -1, 0.04) }, 1, 12)
				Spider.limb.req("lleg", pw, { dir = Vector3.new(0.03, -1, 0.04) }, 1, 12)
			end
		end
		if tracks.glide then play("glide") stop("air") else play("air") end
		stop("preLand")
	end

	---------------- LEDGE DIVE + DIVE BUTTON ----------------
	-- nothing to stand on a few studs ahead of you = you are at an edge
	function Spider.edgeAhead(c)
		local hrp = c.HRP
		local v = hrp.AssemblyLinearVelocity
		local flat = Vector3.new(v.X, 0, v.Z)
		if flat.Magnitude < 12 then return false end
		local feet = c.Humanoid.HipHeight + hrp.Size.Y / 2 + _G.SpidermanLift
		return workspace:Raycast(hrp.Position + flat.Unit * 9, Vector3.new(0, -(feet + 22), 0), rayParams(c)) == nil
	end

	-- a small hop up and out, then head-first down
	function Spider.ledgeDive(c, minHeight)
		if Spider.perchLock or Spider.flipStart then return false end
		if state ~= "none" or c.StateTracker.State == "onRunning" then return false end
		if heightAboveGround(c) < (minHeight or 14) then return false end
		local hrp = c.HRP
		local vel = hrp.AssemblyLinearVelocity
		DIVE.start(c)
		DIVE.speed = 12 -- eases into the fall instead of snapping straight down
		hrp.AssemblyLinearVelocity = Vector3.new(vel.X, math.max(vel.Y, 0) + 22, vel.Z)
		Spider.ledgeT, Spider.pendingDive = nil, nil
		return true
	end

	-- leaving a dive: glide if there is room, otherwise keep flying on your momentum
	function Spider.pullOut(c)
		pcall(function() Spider.vfx.pullout(c, 0.6, heightAboveGround(c) < 26) end)
		if _G.SpiderCfg.diveRecovery ~= false and heightAboveGround(c) >= 14 then
			startGlide(c)
			return
		end
		local v = c.HRP.AssemblyLinearVelocity
		Spider.endLeap()
		c.HRP.AssemblyLinearVelocity = Vector3.new(v.X, math.max(v.Y * 0.3, -20) + 18, v.Z)
		c.NoWalkForce = true -- the walk force would eat the forward speed
		Spider.momentum, Spider.momentumT = true, tick()
		slipFall, slipFallStart = true, tick()
		Spider.airPose, Spider.wallFlipFall, Spider.landStart = true, false, nil
	end

	-- edge jump: corkscrew flip, hang tilted nose-down for a second, then dive
	Spider.TRICK_SPIN, Spider.TRICK_HANG = 0.7, 1.0 -- seconds
	Spider.TRICK_MIN_HEIGHT = 10 -- studs above the ground you need when you let go of a swing to get a trick (rising or falling)
	Spider.TRICK_NAMES = { "FRONT FLIP", "BACK FLIP", "CORKSCREW", "SIDE FLIP" } -- index = relTrick.kind

	-- trick popup: a praise word (bigger praise the higher you are) over the trick name.
	-- pops in with a little overshoot, holds, then fades up and away. A newer trick replaces the old popup.
	function Spider.showTrick(kind, height)
		local tiers = {
			{ max = 30, color = Color3.fromRGB(120, 205, 255), words = { "NICE!", "COOL!", "SWEET!" } },
			{ max = 80, color = Color3.fromRGB(255, 214, 80), words = { "SUPER!", "GREAT!", "AWESOME!" } },
			{ max = math.huge, color = Color3.fromRGB(255, 80, 80), words = { "AMAZING!", "INCREDIBLE!", "SPECTACULAR!" } },
		}
		local tier = tiers[#tiers]
		for _, t in ipairs(tiers) do
			if height < t.max then tier = t break end
		end

		local g = Spider.trickGui
		if not g or not g.sg.Parent then
			local sg = Instance.new("ScreenGui")
			sg.Name, sg.ResetOnSpawn, sg.IgnoreGuiInset, sg.DisplayOrder = "SpidermanTrick", false, true, 40
			pcall(function() sg.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
			if not sg.Parent then
				local pg = LP:FindFirstChild("PlayerGui")
				if not pg then return end
				sg.Parent = pg
			end
			local box = Instance.new("Frame")
			box.Name, box.AnchorPoint, box.BackgroundTransparency = "Box", Vector2.new(0.5, 0.5), 1
			box.Size, box.Position = UDim2.fromOffset(260, 40), UDim2.fromScale(0.5, 0.24)
			box.Parent = sg
			local scale = Instance.new("UIScale")
			scale.Parent = box
			local function mk(y, h, size)
				local l = Instance.new("TextLabel")
				l.BackgroundTransparency = 1
				l.Position, l.Size = UDim2.fromOffset(0, y), UDim2.new(1, 0, 0, h)
				l.Font, l.TextSize, l.Text = Enum.Font.Code, size, "" -- same font as the menu
				l.TextColor3 = Color3.new(1, 1, 1)
				l.Parent = box
				local st = Instance.new("UIStroke")
				st.Thickness, st.Color = 1, Color3.fromRGB(12, 12, 18)
				st.Parent = l
				return l, st
			end
			local praise, praiseStroke = mk(0, 15, 11)
			local title, titleStroke = mk(15, 24, 15)
			g = { sg = sg, box = box, scale = scale, praise = praise, praiseStroke = praiseStroke,
				title = title, titleStroke = titleStroke, token = 0, tweens = {} }
			Spider.trickGui = g
		end

		-- stop whatever the previous popup was still doing
		for _, tw in ipairs(g.tweens) do tw:Cancel() end
		g.tweens = {}
		g.token = g.token + 1
		local my = g.token

		g.praise.Text = tier.words[math.random(1, #tier.words)]
		g.title.Text = Spider.TRICK_NAMES[kind] or "TRICK"
		g.praise.TextColor3 = tier.color
		g.box.Position = UDim2.fromScale(0.5, 0.24)
		g.box.Rotation = (math.random() - 0.5) * 8 -- a little tilt so it feels thrown on
		g.scale.Scale = 0.4
		for _, o in ipairs({ g.praise, g.title }) do o.TextTransparency = 1 end
		for _, o in ipairs({ g.praiseStroke, g.titleStroke }) do o.Transparency = 1 end

		local TS = game:GetService("TweenService")
		local function tween(obj, t, props, style, dir)
			local tw = TS:Create(obj, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
			g.tweens[#g.tweens + 1] = tw
			tw:Play()
		end
		tween(g.scale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back)
		tween(g.box, 0.22, { Rotation = 0 }, Enum.EasingStyle.Back)
		for _, o in ipairs({ g.praise, g.title }) do tween(o, 0.12, { TextTransparency = 0 }) end
		for _, o in ipairs({ g.praiseStroke, g.titleStroke }) do tween(o, 0.12, { Transparency = 0 }) end

		task.delay(1.15, function()
			if g.token ~= my or not g.sg.Parent then return end -- a newer trick took over
			local In = Enum.EasingDirection.In
			tween(g.box, 0.45, { Position = UDim2.fromScale(0.5, 0.19) }, Enum.EasingStyle.Quad, In)
			tween(g.scale, 0.45, { Scale = 1.1 }, Enum.EasingStyle.Quad, In)
			for _, o in ipairs({ g.praise, g.title }) do tween(o, 0.45, { TextTransparency = 1 }, Enum.EasingStyle.Quad, In) end
			for _, o in ipairs({ g.praiseStroke, g.titleStroke }) do tween(o, 0.45, { Transparency = 1 }, Enum.EasingStyle.Quad, In) end
		end)
	end
	function Spider.edgeTrick(c)
		if Spider.trickStart or Spider.perchLock or Spider.flipStart then return false end
		if state ~= "none" or c.StateTracker.State == "onRunning" then return false end
		if heightAboveGround(c) < 14 then return false end
		local v = c.HRP.AssemblyLinearVelocity
		local flat = Vector3.new(v.X, 0, v.Z)
		if flat.Magnitude > 1 then flat = flat.Unit * math.max(flat.Magnitude, 40) end
		c.HRP.AssemblyLinearVelocity = flat + UP * math.max(v.Y, 45)
		Spider.trickStart = tick()
		c.NoWalkForce = true
		Spider.momentum, Spider.momentumT = true, tick()
		slipFall, slipFallStart = true, tick()
		Spider.airPose, Spider.wallFlipFall, Spider.landStart, Spider.flipDone = true, false, nil, nil
		Spider.ledgeT, Spider.pendingDive = nil, nil
		Spider.noAutoDiveUntil = tick() + Spider.TRICK_SPIN + Spider.TRICK_HANG
		pcall(Spider.showTrick, 3, heightAboveGround(c)) -- the edge flip is the corkscrew
		return true
	end

	function Spider.trickStep(c)
		if not Spider.trickStart then return end
		local age = tick() - Spider.trickStart
		if state ~= "none" or (age > 0.25 and c.StateTracker.State == "onRunning") then
			Spider.trickStart = nil -- a web, a dive or the ground took over
		elseif age >= Spider.TRICK_SPIN + Spider.TRICK_HANG then
			Spider.trickStart = nil
			if _G.SpiderCfg.dive ~= false and heightAboveGround(c) >= 14 then DIVE.start(c) end
		end
	end

	-- point launch: tap jump as a web zip arrives and you get catapulted off the spot
	function Spider.pointLaunch(c)
		local plan = Spider.zipPlan
		Spider.zipPlan, Spider.launchT, Spider.launchQueued = nil, nil, false
		if not plan then return end
		if state == "leaping" then
			Spider.endLeap()
		elseif state == "charging" then
			stop("charge")
			stop("wallCharge")
			Spider.focusUpdate(false)
			_G.SpiderLookScale = 1
			state = "none"
		end
		local currentCamera = workspace.CurrentCamera
		local look = currentCamera and currentCamera.CFrame.LookVector or c.HRP.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		flat = flat.Magnitude > 0.05 and flat.Unit or c.HRP.CFrame.LookVector
		local vel
		if plan.normal.Y < 0.5 then -- off a wall: up and slightly away from it
			vel = UP * 115 + plan.normal * 30
		else
			vel = flat * 115 + UP * 70
		end
		Spider.perchLock, Spider.wallTap = nil, nil
		c.GravityUp, c.MoveLock, c.NoWalkForce = UP, false, true
		c.StateTracker:RequestedJump()
		c.HRP.AssemblyLinearVelocity = vel
		Spider.momentum, Spider.momentumT = true, tick()
		slipFall, slipFallStart = true, tick()
		Spider.airPose, Spider.wallFlipFall, Spider.landStart, Spider.flipDone = true, false, nil, nil
		Spider.noAutoDiveUntil = tick() + 1.2
		pcall(Spider.launchTrick, c, false, math.max(40, heightAboveGround(c)))
		needRelease = true
		_G.SpiderSfx("leap")
	end

	-- ===== web zip + HOLD jump: the zip ends on a perch with the leap already fully charged =====
	-- (a quick tap of jump at the end of the zip is still the point launch)
	Spider.ZIP_HOLD = 0.2        -- seconds jump has to be held when the zip arrives to count as a hold
	Spider.ZIP_PERCH_LOOK = 0.5  -- look speed while you sit on the charged perch (1 = normal, a normal charge ends at LOOK_MIN_SCALE)
	Spider.SIDE_SIGN = 1         -- flip to -1 if the left / right side flips roll the wrong way
	function Spider.zipHold(c)
		return c.Controls:IsJumping() and Spider.jumpDownT ~= nil and tick() - Spider.jumpDownT >= Spider.ZIP_HOLD
	end

	function Spider.zipPerch(c, plan)
		local hrp = c.HRP
		Spider.zipPlan, Spider.launchT, Spider.launchQueued = nil, nil, false
		Spider.wallTap, Spider.flipStart, Spider.momentum = nil, nil, false
		slipFall, Spider.airPose, Spider.wallFlipFall, Spider.landStart = false, false, false, nil
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		local up = plan.normal
		perchCharge = false
		Spider.perchLock = nil
		if up.Y > 0.75 then -- floor, ledge or pole tip: sit on it like a perch and ride it if it moves
			local lock = { pos = hrp.Position, up = up }
			local reach = c.Humanoid.HipHeight + hrp.Size.Y / 2 + _G.SpidermanLift + 4
			local hit = AIM.cast(c, hrp.Position, -up * reach)
			if hit and hit.Instance and hit.Instance ~= workspace.Terrain then
				lock.part = hit.Instance
				lock.relPos = hit.Instance.CFrame:PointToObjectSpace(hrp.Position)
				lock.relUp = hit.Instance.CFrame:VectorToObjectSpace(up)
			end
			Spider.perchLock, perchCharge = lock, true
		end -- wall / ceiling: the normal wall charge pose takes over
		state = "charging"
		chargeStart = tick() - HOLD_MIN - CHARGE_TIME - 1 -- fully charged straight away
		aimTimer, lastPlan, flipTarget, chargeSpeed, idleSince = 0, nil, false, 1, nil
		Spider.zipCharged, Spider.zipChargeT = true, tick()
		Spider.cutLand()
		stop("landIdle")
		stop("air")
		stop("jump")
		c.MoveLock = true
	end

	-- charge as the camera / glow effects see it: a zip perch is full at once, so the zoom eases in instead of snapping
	function Spider.visCharge()
		local ch = Spider.getCharge()
		if Spider.zipCharged and Spider.zipChargeT then ch = math.min(ch, (tick() - Spider.zipChargeT) / 0.45) end
		return ch
	end

	-- ===== tricks =====
	-- automatic tricks ON : a launch / swing release throws a random trick with the popup
	-- automatic tricks OFF: the stick decides. flick up = front flip, down = back flip, left / right = side flip,
	--                       a circle = corkscrew (it turns the way you circled)
	function Spider.launchTrick(c, leap, height)
		if _G.SpiderCfg.autoTricks ~= false then
			local kind = math.random(1, 4)
			Spider.relTrick = { t = tick(), kind = kind, leap = leap }
			pcall(Spider.showTrick, kind, height or 40)
		else
			Spider.trickWin = { t0 = tick(), leap = leap, dur = leap and 4 or 2.2 }
		end
	end

	function Spider.padTrick(c, kind, dir)
		local win = Spider.trickWin
		Spider.relTrick = { t = tick(), kind = kind, dir = dir, leap = win and win.leap }
		Spider.stickHist = nil
		if win then win.pend, win.hold = nil, tick() + 0.5 end
		pcall(Spider.showTrick, kind, heightAboveGround(c))
	end

	function Spider.trickPad(c)
		if _G.SpiderCfg.autoTricks ~= false then
			Spider.trickWin, Spider.stickHist = nil, nil
			return
		end
		local now = tick()
		local mv = c.Controls:GetMoveVector()
		local H = Spider.stickHist
		if not H then
			H = {}
			Spider.stickHist = H
		end
		H[#H + 1] = { t = now, x = mv.X, y = -mv.Z } -- x right, y forward
		while H[1] and now - H[1].t > 1.8 do table.remove(H, 1) end

		local win = Spider.trickWin
		if not win then return end
		local airborne = state == "none" or (win.leap and state == "leaping")
		if not airborne or now - win.t0 > (win.dur or 2.2)
			or (state == "none" and now - win.t0 > 0.3 and c.StateTracker.State == "onRunning") then
			Spider.trickWin = nil
			return
		end
		if Spider.relTrick then return end -- one trick at a time
		if heightAboveGround(c) < 8 then return end

		-- circle: the stick keeps turning one way (about 290 degrees)
		local from = win.t0 - 0.25
		local sum, prev = 0, nil
		for i = 1, #H do
			local s = H[i]
			if s.t >= from then
				if s.x * s.x + s.y * s.y >= 0.25 then
					local a = atan2(s.y, s.x)
					if prev then sum = sum + ((a - prev + math.pi) % (2 * math.pi) - math.pi) end
					prev = a
				else
					prev, sum = nil, 0
				end
			end
		end
		if math.abs(sum) >= 5 then
			Spider.padTrick(c, 3, sum > 0 and 1 or -1)
			return
		end

		-- flick: the stick goes from the middle out to the rim. wait a moment so the start of a circle is not taken for a flick
		local cur = H[#H]
		local pend = win.pend
		if not pend then
			if now >= (win.hold or 0) and cur and cur.x * cur.x + cur.y * cur.y >= 0.64 then
				for i = #H, 1, -1 do
					local s = H[i]
					if now - s.t > 0.3 or s.t < from then break end
					if s.x * s.x + s.y * s.y <= 0.1225 then
						win.pend = { t = now, x = cur.x, y = cur.y }
						break
					end
				end
			end
		else
			-- is the stick still turning (last 0.1s)? then it is the start of a circle, not a flick
			local sweeping, da = false, 0
			if cur and cur.x * cur.x + cur.y * cur.y >= 0.25 then
				da = math.abs((atan2(cur.y, cur.x) - atan2(pend.y, pend.x) + math.pi) % (2 * math.pi) - math.pi)
				for i = #H - 1, 1, -1 do
					local s = H[i]
					if now - s.t >= 0.1 then
						if s.x * s.x + s.y * s.y >= 0.25 then
							local d2 = math.abs((atan2(cur.y, cur.x) - atan2(s.y, s.x) + math.pi) % (2 * math.pi) - math.pi)
							sweeping = d2 > 0.25
						end
						break
					end
				end
			end
			if da > 1 or (now - pend.t > 0.6 and sweeping) then
				win.pend, win.hold = nil, now + 0.4 -- sweeping round the rim: that is a circle, not a flick
			elseif now - pend.t >= 0.15 and not sweeping then
				win.pend = nil
				if math.abs(pend.x) > math.abs(pend.y) then
					Spider.padTrick(c, 4, pend.x < 0 and 1 or -1)
				else
					Spider.padTrick(c, pend.y > 0 and 1 or 2)
				end
			end
		end
	end

	-- the automatic edge trick (hop over a drop while sprinting): with automatic tricks off it only opens the stick window
	function Spider.autoEdgeTrick(c)
		if _G.SpiderCfg.autoTricks ~= false then return Spider.edgeTrick(c) end
		if state == "none" and c.StateTracker.State ~= "onRunning" and heightAboveGround(c) >= 14 then
			Spider.trickWin = { t0 = tick(), dur = 2.2 }
			return true
		end
		return false
	end

	-- dive button / F key: HOLD = dive (from the air, a swing, a leap or a glide), let go = pull out
	function Spider.diveHold(down)
		Spider.diveHeld = down and true or false
		if down then Spider.diveBlock = false end -- a new press is a new decision
		if down then
			-- manual dive always works; the panel toggle only controls the automatic one
		elseif Controller and not Controller.Destroyed and state == "diving" then
			Spider.pullOut(Controller)
			Spider.noAutoDiveUntil = tick() + 2 -- you pulled out on purpose: no automatic dive right away
		end
	end

	-- pins you to the perch (and rides it if it moves)
	local perchMarkers = {}
	local lastPerchScan = 0
	local function clearPerchMarkers()
		for _, marker in ipairs(perchMarkers) do pcall(function() marker:Destroy() end) end
		table.clear(perchMarkers)
	end
	local function updatePerchMarker(c)
		local enabled = _G.SpiderCfg and _G.SpiderCfg.markPerchPoints == true
		if not enabled or not c or not c.HRP or not c.Character then
			if #perchMarkers > 0 then clearPerchMarkers() end
			return
		end
		if tick() - lastPerchScan < 0.35 then return end
		lastPerchScan = tick()
		local candidates, seen = {}, {}
		local function addCandidate(part, position, active)
			if part and position and part:IsA("BasePart") and part.CanCollide
				and part:IsDescendantOf(workspace) and not part:IsDescendantOf(c.Character)
				and not seen[part] and #candidates < 6 then
					seen[part] = true
					table.insert(candidates, {part = part, position = position, active = active == true})
			end
		end
		local lock = Spider.perchLock
		if lock and lock.part and lock.part.Parent then
			local lockPosition = lock.part.CFrame:PointToWorldSpace(lock.relPos)
			addCandidate(lock.part, lockPosition, true)
		end
		local origin = c.HRP.Position
		local params = rayParams(c)
		local down = Vector3.new(0, -7, 0)
		local offsets = {
			Vector3.new(1.35, 0, 0), Vector3.new(-1.35, 0, 0),
			Vector3.new(0, 0, 1.35), Vector3.new(0, 0, -1.35)
		}
		for _, radius in ipairs({ 3.5, 6 }) do
			for _, direction in ipairs({
				Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0),
				Vector3.new(0, 0, 1), Vector3.new(0, 0, -1)
			}) do
				if #candidates >= 6 then break end
				local sample = origin + direction * radius + Vector3.new(0, 2.5, 0)
				local hit = workspace:Raycast(sample, down, params)
				local part = hit and hit.Instance
				if hit and part and part:IsA("BasePart") and part.CanCollide and hit.Normal.Y > 0.85 then
					local hasEdge = false
					for _, offset in ipairs(offsets) do
						if not workspace:Raycast(hit.Position + offset + Vector3.new(0, 0.8, 0), Vector3.new(0, -2.2, 0), params) then
							hasEdge = true
							break
						end
					end
					if hasEdge then addCandidate(part, hit.Position + hit.Normal * 0.12, false) end
				end
			end
			if #candidates >= 6 then break end
		end
		for i = #perchMarkers + 1, #candidates do
			local marker = Instance.new("SphereHandleAdornment")
			marker.Name = "SpiderPerchPointMarker"
			marker.Radius = 0.42
			marker.Color3 = Color3.fromRGB(70, 235, 155)
			marker.Transparency = 0.12
			marker.AlwaysOnTop = false
			marker.ZIndex = 2
			marker.Parent = workspace
			table.insert(perchMarkers, marker)
		end
		for i, marker in ipairs(perchMarkers) do
			local candidate = candidates[i]
			if candidate and candidate.part.Parent then
				marker.Adornee = candidate.part
				marker.CFrame = candidate.part.CFrame:ToObjectSpace(CFrame.new(candidate.position))
				marker.Color3 = candidate.active and Color3.fromRGB(255, 220, 95) or Color3.fromRGB(70, 235, 155)
				marker.Radius = candidate.active and 0.58 or 0.42
				marker.Transparency = candidate.active and 0.04 or 0.12
			else
				marker.Adornee = nil
			end
		end
		for i = #perchMarkers, #candidates + 1, -1 do
			perchMarkers[i]:Destroy()
			table.remove(perchMarkers, i)
		end
	end

	local function holdPerchLock(c)
		local L = Spider.perchLock
		if not L then return end
		local ph = c.HRP
		ph.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
		if L.part and L.part.Parent then
			L.pos = L.part.CFrame:PointToWorldSpace(L.relPos)
			L.up = L.part.CFrame:VectorToWorldSpace(L.relUp)
			ph.AssemblyLinearVelocity = L.part.AssemblyLinearVelocity
		else
			L.part = nil -- object gone (or nothing under us): plain fixed lock
			ph.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
		end
		local delta = L.pos - ph.Position
		if delta.Magnitude > 0.05 then ph.CFrame = ph.CFrame + delta end
	end

	function Spider.step(dt)
		local c = Controller
		_G.SpiderMode = state
		if not c or c.Destroyed then return end
		dt = dt or 0.016
		updatePerchMarker(c)
		-- landIdle is re-requested every frame it is needed (plus a short hold after touchdown)
		Spider.wanted.landIdle = (state == "none" and tick() < (Spider.idleHold or 0)) and 1 or nil
		HOLD_MIN, CHARGE_TIME, IDLE_DELAY = _G.SpiderCfg.hold, _G.SpiderCfg.charge, _G.SpiderCfg.idle
		Spider.updateZoom(dt)
		_G.SpiderFace = state == "gliding" and glideDir or nil
		if Spider.flipStart then _G.SpiderFace = -Spider.flipNormal end -- face the wall while flipping away
		_G.SpiderBusy = state ~= "none" -- no emotes while charging / leaping
		-- the longer you charge, the slower you can look around (resets on release)
		if state == "charging" and tick() - chargeStart > HOLD_MIN then
			local lc = Spider.visCharge()
			lc = lc * lc * (3 - 2 * lc)
			_G.SpiderLookScale = math.max(1 - (1 - LOOK_MIN_SCALE) * lc, Spider.zipCharged and Spider.ZIP_PERCH_LOOK or 0)
		else
			_G.SpiderLookScale = 1
		end
		local jumping = c.Controls:IsJumping()
		if state ~= "none" and not (state == "charging" and perchCharge) then Spider.perchLock = nil end
		if needRelease and not jumping then needRelease = false end

		-- wall flip off: second tap within 0.45s of a tap on a wall
		local pressed = jumping and not Spider.prevJump
		if pressed then Spider.jumpDownT = tick() elseif not jumping then Spider.jumpDownT = nil end
		if state ~= "charging" then Spider.zipCharged = false end
		Spider.prevJump = jumping

		-- point launch window around the end of a web zip
		local zp = Spider.zipPlan
		if zp then
			local live = state == "leaping" and leapPlan == zp
			local near = (zp.goal - c.HRP.Position).Magnitude < 6
			local left = live and zp.T - (tick() - leapStart) or 0
			if Spider.launchT then
				if tick() - Spider.launchT > 0.3 or (state ~= "none" and state ~= "leaping") then
					Spider.zipPlan, Spider.launchT = nil, nil
				elseif pressed then
					Spider.pointLaunch(c)
				end
			elseif live and left > -0.25 then
				if pressed and left <= 0.35 then Spider.launchQueued = true end -- a bit early counts too
				if Spider.launchQueued and (near or left <= 0.03) and not Spider.zipHold(c) then Spider.pointLaunch(c) end -- holding jump = perch instead
			elseif near and state == "none" then
				if Spider.launchQueued then Spider.pointLaunch(c) else Spider.launchT = tick() end
			else
				Spider.zipPlan, Spider.launchQueued = nil, false -- zip was cancelled
			end
		end

		local tap = Spider.wallTap
		if pressed and tap and tick() - tap.t > 0.03 and tick() - tap.t < 0.45 then
			Spider.wallTap = nil
			stop("charge")
			stop("wallCharge")
			stop("wallIdle")
			Spider.focusUpdate(false)
			state, needRelease = "none", true
			c.MoveLock, c.NoWalkForce = false, true -- walk force would eat the push-off
			Spider.flipStart, Spider.flipNormal, Spider.airPose = tick(), tap.normal, true
			Spider.flipDone = tick() + FLIP_TIME
			Spider.wallFlipFall, Spider.flipFallH = true, nil
			-- Begin the backflip animation on the same frame as the wall push-off.
			local earlyFlip = tracks.wallFlip
			if earlyFlip then
				local rate = earlyFlip.Length > 0 and math.clamp(earlyFlip.Length / FLIP_TIME, 0.3, 3) or 1
				Spider.wanted.wallFlip = rate
				pcall(function() earlyFlip:Play(0.025, 1, rate) end)
			end
			c.GravityUp = UP
			slipFall, slipFallStart = true, tick()
			c.HRP.AssemblyLinearVelocity = tap.normal * 55 + UP * 50
		end

		if Spider.flipDone and tick() >= Spider.flipDone then
			Spider.flipDone = nil
			local fh = workspace:Raycast(c.HRP.Position, Vector3.new(0, -500, 0), rayParams(c))
			Spider.flipFallH = fh and (c.HRP.Position.Y - fh.Position.Y - c.Humanoid.HipHeight - c.HRP.Size.Y / 2) or math.huge
			if state == "none" and not Spider.momentum then c.NoWalkForce = false end
		end

		-- after a cancelled glide: carry the speed until something solid is under you
		if Spider.momentum then
			if state ~= "none" then
				Spider.momentum = false
			elseif c.StateTracker.State == "onRunning" and tick() - (Spider.momentumT or 0) > 0.15 then
				Spider.momentum = false
				c.NoWalkForce = false
			else
				c.NoWalkForce = true
			end
		end

		-- lower gravity while leaping (works along whatever "down" the controller is using)
		if extraForce then
			if state == "swinging" then -- lighter on the web: longer, smoother arcs
				extraForce.Force = Vector3.new(0, 0.4 * workspace.Gravity * c.CharacterMass, 0)
			elseif state == "gliding" then
				-- holding jump = lift: cancel gravity, the glide code sets the climb / sink speed
				extraForce.Force = glideLift and Vector3.new(0, workspace.Gravity * c.CharacterMass, 0) or Vector3.new(0, 0, 0)
			elseif Spider.leapActive and leapPlan and leapPlan.zip and not freeFall then
				extraForce.Force = Spider.curUp * workspace.Gravity * c.CharacterMass -- pulled by the web: no sagging
			elseif Spider.leapActive and (not freeFall or (leapPlan and leapPlan.air)) then
				extraForce.Force = Spider.curUp * (1 - LEAP_GRAVITY) * workspace.Gravity * c.CharacterMass
			else
				extraForce.Force = Vector3.new(0, 0, 0)
			end
		end

		-- sprint: faster on the ground (toggle button, or hold left shift)
		do
			local hum, cfg = c.Humanoid, _G.SpiderCfg
			if (Spider.sprintOn or Spider.sprintHeld) and state == "none" then
				if not Spider.sprintApplied then Spider.baseWalk = hum.WalkSpeed end
				local target = cfg.sprintSpeed or 34
				_G.SpiderAnimCap = Spider.baseWalk or 16 -- set before the speed changes
				Spider.sprintApplied = true
				if math.abs(hum.WalkSpeed - target) > 0.1 then
					local from = math.max(hum.WalkSpeed, Spider.baseWalk or 16)
					hum.WalkSpeed = from + (target - from) * math.min(1, dt * 4)
				end
			elseif Spider.sprintApplied then
				hum.WalkSpeed = Spider.baseWalk or 16
				Spider.sprintApplied = false
				_G.SpiderAnimCap = nil
			end
		end

		-- sprint over an edge: for a moment a jump tap turns into a dive (Spider.jumpHandler)
		do
			local st = c.StateTracker.State
			if state == "none" and Spider.wasGround and st == "onFreeFall" and (Spider.sprintOn or Spider.sprintHeld) then
				local hv = c.HRP.AssemblyLinearVelocity
				if Vector3.new(hv.X, 0, hv.Z).Magnitude > 20 and hv.Y < 8 then Spider.ledgeT = tick() end
			end
			Spider.wasGround = st == "onRunning" and c.GravityUp.Y > 0.9
			if Spider.ledgeT and (tick() - Spider.ledgeT > 0.8 or state ~= "none") then Spider.ledgeT = nil end
			if Spider.pendingDive then -- short hop taken at an edge: dive as soon as you are over the drop
				if state ~= "none" or tick() > (Spider.pendingEnd or 0) then
					Spider.pendingDive = nil
				elseif tick() >= Spider.pendingDive and Spider.autoEdgeTrick(c) then
					Spider.pendingDive = nil
				end
			end
		end

		-- dive button held: dive as soon as you are in the air (also out of a swing / leap / glide)
		if Spider.diveHeld and not Spider.diveBlock and state ~= "diving" and state ~= "charging" then
			if state == "swinging" then Spider.swingStop()
			elseif (state == "leaping" or state == "gliding") and c.StateTracker.State ~= "onRunning"
				and heightAboveGround(c) >= 8 then Spider.endLeap() end
			if state == "none" and Spider.ledgeDive(c, 8) then Spider.noAutoDiveUntil = nil end
		end

		Spider.trickStep(c)

		Spider.trickPad(c) -- stick flick / circle tricks (only when automatic tricks are off)

		-- falling for a while with nothing else going on: tuck into a dive
		do
			local hv = c.HRP.AssemblyLinearVelocity
			if state == "none" and _G.SpiderCfg.dive ~= false and not Spider.perchLock and not Spider.flipStart
				and tick() > (Spider.noAutoDiveUntil or 0)
				and not isGrounded(c) and hv.Y < -35 then
				DIVE.fallT = DIVE.fallT + dt
				local h, g = heightAboveGround(c), workspace.Gravity
				local tLeft = (hv.Y + math.sqrt(hv.Y * hv.Y + 2 * g * math.max(h, 0))) / g -- seconds to the ground
				local landing = tLeft <= PRELAND_TIME + 0.15 or (tracks.preLand and tracks.preLand.IsPlaying) or Spider.wanted.landIdle
				local delay = math.clamp(DIVE.DELAY - (-hv.Y - 35) / 160 * 0.5, 0.4, DIVE.DELAY) -- a hard fall tucks sooner
				Spider.diveTell = (h >= DIVE.MIN_H and not landing) and math.clamp(DIVE.fallT / delay, 0, 1) or 0
				if DIVE.fallT > delay and h >= DIVE.MIN_H and not landing then
					DIVE.fallT = 0
					DIVE.start(c)
				end
			else
				DIVE.fallT = 0
				Spider.diveTell = 0
			end
		end

		if state == "none" then
			local st = c.StateTracker
			local onCeiling = c.GravityUp.Y < -0.5
			local onWall = not onCeiling and c.GravityUp.Y < 0.75

			local idle = (onCeiling or onWall) and not jumping and not _G.SpiderEmoting and c.Controls:GetMoveVector().Magnitude < 0.1
			if idle then idleSince = idleSince or tick() else idleSince = nil end
			local afk = idle and tick() - idleSince >= IDLE_DELAY
			if afk and onCeiling and _G.SpiderCfg.ceilingIdle ~= false then play("ceilingIdle") else stop("ceilingIdle") end
			if afk and onWall and _G.SpiderCfg.wallIdle ~= false then play("wallIdle") else stop("wallIdle") end
			flipTarget = afk and onCeiling and _G.SpiderCfg.flip

			-- perch: standing still on a pole tip, railing or ledge
			local perch = false
			if c.GravityUp.Y > 0.9 and st.State == "onRunning" and not jumping and not _G.SpiderEmoting
				and c.Controls:GetMoveVector().Magnitude < 0.1 then
				local hrp = c.HRP
				local depth = Vector3.new(0, -(c.Humanoid.HipHeight + hrp.Size.Y / 2 + _G.SpidermanLift + 2.5), 0)
				local params = rayParams(c)
				for _, off in ipairs({ Vector3.new(1.4, 0, 0), Vector3.new(-1.4, 0, 0), Vector3.new(0, 0, 1.4), Vector3.new(0, 0, -1.4) }) do
					if not workspace:Raycast(hrp.Position + off, depth, params) then perch = true break end
				end
			end
			if perch then Spider.perchT = Spider.perchT or tick() else Spider.perchT = nil end
			if Spider.perchT and tick() - Spider.perchT > 0.4 then play("perch") else stop("perch") end

			-- stick to the perch (or wall / ceiling spot) until the stick is moved
			local stickMoved = c.Controls:GetMoveVector().Magnitude >= 0.1
			local sitting = st.State == "onRunning" and not slipFall
				and (perch or (idle and idleSince and tick() - idleSince > 0.25))
			if sitting and not Spider.perchLock and not stickMoved and not jumping then
				local lock = { pos = c.HRP.Position, up = c.GravityUp }
				-- remember what we are perched on so we ride it when it moves
				local reach = c.Humanoid.HipHeight + c.HRP.Size.Y / 2 + _G.SpidermanLift + 4
				local hit = AIM.cast(c, c.HRP.Position, -c.GravityUp * reach)
				if not (hit and hit.Instance and hit.Instance ~= workspace.Terrain) then
					-- the controller counts non-collidable parts (hats) as floor too: use what it is touching
					hit = nil
					local okT, touching = pcall(function() return c.Floor:GetTouchingParts() end)
					if okT and touching then
						for _, p in ipairs(touching) do
							if not p:IsDescendantOf(c.Character) and p ~= workspace.Terrain then hit = { Instance = p } break end
						end
					end
				end
				if hit and hit.Instance and hit.Instance ~= workspace.Terrain then
					lock.part = hit.Instance
					lock.relPos = hit.Instance.CFrame:PointToObjectSpace(c.HRP.Position)
					lock.relUp = hit.Instance.CFrame:VectorToObjectSpace(c.GravityUp)
				end
				Spider.perchLock = lock
			elseif Spider.perchLock and (stickMoved or jumping) then
				Spider.perchLock = nil
			end
			holdPerchLock(c)

			-- any non-leap fall (swing, flip, trick, slip off a wall / ceiling...): the landing pose starts when you touch the ground
			if slipFall then
				stop("ceilingIdle")
				stop("wallIdle")
				-- a normal wall flip (short drop) gets no landing pose
				local skipLand = Spider.wallFlipFall and (Spider.flipFallH or math.huge) < FLIP_LAND_MIN
				if not Spider.flipDone and tick() - slipFallStart > 0.15 and st.State == "onRunning"
					and workspace:Raycast(c.HRP.Position, Vector3.new(0, -(c.Humanoid.HipHeight + c.HRP.Size.Y / 2 + _G.SpidermanLift + 2), 0), rayParams(c)) then
					slipFall = false
					Spider.wallFlipFall = false
					local fell = (Spider.slipTop or c.HRP.Position.Y) - c.HRP.Position.Y
					Spider.slipTop = nil
					if fell < SHORT_DROP then skipLand = true end
					if skipLand then Spider.cutLand() end
					if not skipLand then
						Spider.idleHold = tick() + 0.35 -- keep it for a moment after touchdown
						play("landIdle")
					end
				else
					local hrp = c.HRP
					if not Spider.slipTop or tick() - slipFallStart < 0.2 then Spider.slipTop = hrp.Position.Y end
					Spider.slipTop = math.max(Spider.slipTop, hrp.Position.Y)
					-- no landing pose in the air: only leaps start it before touchdown. Swing / flip / trick / slip
					-- falls get it only once you are on the ground (the touchdown check above)
					stop("preLand")
				end
			end

		elseif state == "charging" then
			local held = tick() - chargeStart
			if not jumping then
				Spider.releaseLeap()
				updateBody(dt, c)
				return
			end
			if perchCharge then holdPerchLock(c) end -- stay exactly where you are
			-- a short tap stays a normal jump: nothing locks or animates before HOLD_MIN
			if held > HOLD_MIN then
				c.MoveLock = true
				if perchCharge then -- perched: keep the perch pose instead of the charge crouch
					stop("charge")
					stop("wallCharge")
					play("perch")
				elseif c.GravityUp.Y > 0.75 then -- ground
					stop("wallCharge")
					play("charge", chargeSpeed)
				else -- wall or ceiling
					stop("charge")
					play("wallCharge")
				end
			else
				stop("charge")
				stop("wallCharge")
			end
			if held > HOLD_MIN then
				aimTimer = aimTimer - dt
				if aimTimer <= 0 or not lastPlan then
					aimTimer = 0 -- re-aim every frame so the dot never lags behind the crosshair
					lastPlan = makePlan(c, Spider.getCharge())
				end
				Spider.focusUpdate(true, lastPlan, Spider.visCharge())
			end

		elseif state == "swinging" then
			stop("perch")
			play("swing")
			stop("air")
			local mv = c.Controls:GetMoveVector() -- no stick: swing where the camera looks
			Spider.swingStep(c, dt, stickWorldDir(mv.Magnitude > 0.1 and mv or Vector3.new(0, 0, -1)))
			if jumping and not needRelease then Spider.swingStop() end -- jump also lets go
		elseif state == "leaping" then
			stop("perch")
			local hrp = c.HRP
			local plan = leapPlan
			local age = tick() - leapStart
			local left = plan.T - age
			-- something solid under you? (the controller reports "onRunning" on any surface)
			local touching = isGrounded(c)
			-- landed early (short leaps often touch down before the planned flight time is over): end it now
			if not touching then Spider.leapAirborne = true end
			local vup = hrp.AssemblyLinearVelocity:Dot(Spider.curUp or UP) -- positive = still rising
			if not plan.zip and touching and Spider.leapAirborne and age > 0.25 and vup < 3 then
				Spider.touchT = Spider.touchT or tick()
			else
				Spider.touchT = nil
			end
			if Spider.touchT and tick() - Spider.touchT > 0.2 then
				Spider.touchT = nil
				Spider.endLeap()
				updateBody(dt, c)
				return
			end

			-- take over in the air: push the stick (a new direction) or hold jump
			if age > GLIDE_DELAY and heightAboveGround(c) >= GLIDE_MIN_HEIGHT and not (plan.zip and not freeFall) then -- holding jump in a zip = perch, not glide
				if jumping and not needRelease then Spider.pressT = Spider.pressT or tick() else Spider.pressT = nil end
				if Spider.pressT and tick() - Spider.pressT > 0.15 then
					Spider.pressT = nil
					startGlide(c, true)
					updateBody(dt, c)
					return
				end
			end

			if plan.part then -- landing on something that moves: follow it
				AIM.track(plan)
				plan.goal = plan.target + plan.normal * 3
			end
			if not freeFall then
				-- keep the flight on the exact arc to the circle
				-- walls / ceilings switch gravity in the last 0.2s, so only floor and air dots are steered to the end
				local steerUntil = plan.normal.Y > 0.75 and 0.05 or 0.2
				if plan.zip and plan.start then
					-- web pull: yanked off fast, eases a little on arrival, always arrives exactly at T
					local u = math.clamp(age / plan.T, 0, 1)
					local pos = 0.3 * u + 1.8 * u * u - 1.1 * u * u * u -- distance covered (0..1)
					local spd = 0.3 + 3.6 * u - 3.3 * u * u              -- its speed relative to the average
					local arc = plan.zipArc or 0                          -- slight bow upward so it is not a ruler line
					local want = plan.start + (plan.goal - plan.start) * pos + UP * (arc * math.sin(math.pi * u))
					local vReq = (plan.goal - plan.start) / plan.T * spd + UP * (arc * math.pi / plan.T * math.cos(math.pi * u))
						+ (want - hrp.Position) * 8
					hrp.AssemblyLinearVelocity = hrp.AssemblyLinearVelocity:Lerp(vReq, math.clamp(dt * (age < 0.12 and 14 or 25), 0, 1))
				elseif left > steerUntil then
					local vel = hrp.AssemblyLinearVelocity
					local vReq = (plan.goal - hrp.Position) / left + Vector3.new(0, 0.5 * plan.gEff * left, 0)
					hrp.AssemblyLinearVelocity = vel:Lerp(vReq, math.clamp(dt * 12, 0, 1))
				end -- after the planned arc time, preserve momentum instead of homing/braking at the marker
			end

			if plan.zip then -- web pull: only the tilted in-air pose
				play("air")
				stop("jump")
				stop("preLand")
			elseif plan.close then
				-- short leap: use the jump animation; never play the landing stance
				play("jump")
				stop("air")
				stop("preLand")
			elseif plan.air then -- open-sky dot: estimate touchdown and start the stance 0.9s early
				local h = heightAboveGround(c)
				local vy = hrp.AssemblyLinearVelocity.Y
				local g = math.max(1, workspace.Gravity * LEAP_GRAVITY)
				local tGround = h < math.huge and math.max(0, (-vy + math.sqrt(vy * vy + 2 * g * math.max(0, h))) / g) or math.huge
				if freeFall and tGround <= PRELAND_TIME then
					play(plan.zip and "landIdle" or "preLand")
					stop("air")
				else
					play("air")
					stop("preLand")
				end
				stop("jump")
			elseif left > PRELAND_TIME then
				play("air") -- tilted flight pose
				stop("jump")
			else
				play(plan.zip and "landIdle" or "preLand") -- restarts it if something stopped it
				stop("air")
				stop("jump")
			end

			local atGoal = (plan.goal - hrp.Position).Magnitude < 4
			if age > 0.3 and (atGoal or left < 0) then
				if touching then
					-- landed on something solid: the leap is over
						if plan.zip and Spider.zipHold(c) then -- jump held through the zip: sit on the perch, leap already charged
							Spider.endLeap()
							Spider.zipPerch(c, plan)
							updateBody(dt, c)
							return
						end
					if atGoal and not freeFall then
						if plan.zip and plan.normal.Y > 0.75 then
							-- web pull onto a floor / ledge: carry on running with the pull's momentum
							local v = hrp.AssemblyLinearVelocity
							hrp.AssemblyLinearVelocity = Vector3.new(v.X, 0, v.Z) * 0.55 + UP * 6 -- flow into a run, small pop over the lip
						else
							hrp.AssemblyLinearVelocity = Vector3.zero
						end
					end
					Spider.endLeap()
					updateBody(dt, c)
					return
				elseif not freeFall then
					-- optional (airglide = true in SpiderCfg): auto-glide at an air dot. Default: plain jump arc, hold jump to glide
					if plan.air and _G.SpiderCfg.airglide == true and heightAboveGround(c) >= GLIDE_MIN_HEIGHT then
						startGlide(c, true)
						updateBody(dt, c)
						return
					end
					-- reached the dot but nothing solid is under you: let go, keep the air pose
					freeFall, freeFallStart = true, tick() -- keep current velocity; gravity carries the leap naturally
					-- Do not zero velocity at the green target: that would brake the jump mid-air.
				end
			end
			if freeFall and tick() - freeFallStart > 20 then
				Spider.endLeap() -- safety net
			end

		elseif state == "gliding" then
			glideStep(c, dt, jumping)
		elseif state == "diving" then
			DIVE.step(c, dt, jumping)
		end

		if state ~= "none" and not (state == "charging" and perchCharge) then stop("perch") end
		if Spider.airPose then -- flight pose after a flip, until the landing pose takes over
			local flipTrack = tracks.wallFlip
			local flipping = flipTrack and Spider.flipDone and state == "none" and slipFall
			if flipping then
				stop("air")
				-- starts right away (short fade) and plays the whole flip in FLIP_TIME seconds
				local sp = math.clamp(flipTrack.Length / FLIP_TIME, 0.3, 3)
				Spider.wanted.wallFlip, Spider.landStart = sp, nil
				if not flipTrack.IsPlaying then flipTrack:Play(0.05, 1, sp) else flipTrack:AdjustSpeed(sp) end
			else
				stop("wallFlip")
				if state == "none" and slipFall and not Spider.landStart and not Spider.wanted.landIdle then play("air") else stop("air") end
			end
			if not slipFall or state ~= "none" then Spider.airPose = false end
		end

		-- safety net: standing on something with no flight state running = no flight pose
		if state == "none" then
			if isGrounded(c) then
				Spider.groundT = Spider.groundT or tick()
			else
				Spider.groundT = nil
			end
			if Spider.groundT and tick() - Spider.groundT > 0.3 then
				if slipFall or Spider.airPose then
					slipFall, Spider.airPose, Spider.wallFlipFall, Spider.slipTop = false, false, false, nil
					Spider.cutLand()
				end
				stop("air")
				stop("jump")
				stop("swing")
				stop("glide")
			end
		else
			Spider.groundT = nil
		end

		updateBody(dt, c)
	end

	-- gravity while leaping: straight down (so the arc stays exact), landing surface only for the last 0.2s
	function Spider.gravityUp(self, old)
		local up
		if Spider.perchLock and (state == "none" or (state == "charging" and perchCharge)) then
			up = Spider.perchLock.up -- perched: stay on this surface until the stick moves
			Spider.lastGround = tick()
		elseif state == "swinging" then
			up = UP
			Spider.lastGround = tick()
		elseif state == "diving" then
			up = UP
			Spider.lastGround = tick()
		elseif state == "gliding" then
			up = glideNormal or UP -- straight down while flying, the surface you are about to land on at the end
			Spider.lastGround = tick()
		elseif Spider.flipStart and tick() - Spider.flipStart < FLIP_TIME then
			up = UP -- don't snap back to the wall mid-flip
			Spider.lastGround = tick()
		elseif Spider.leapActive and leapPlan then
			local left = leapPlan.T - (tick() - leapStart)
			up = (freeFall or left <= 0.2) and leapPlan.normal or UP
			-- missed the surface: if nothing is there to land on, use world gravity again
			if freeFall and up.Y < 0.9 and not workspace:Raycast(self.HRP.Position, -up * 8, rayParams(self)) then
				up = UP
			end
		else
			up = GetGravityUp(self, old)
			-- sprinting off a ledge: do not wrap round the edge onto the wall below, just go over it
			if (Spider.sprintOn or Spider.sprintHeld) and old.Y > 0.9 and up.Y < 0.9 then
				local hv = self.HRP.AssemblyLinearVelocity
				local flat = Vector3.new(hv.X, 0, hv.Z)
				if flat.Magnitude > 8 and up:Dot(flat.Unit) > 0.25 then up = old end
			end
			local now = tick()
			if self.StateTracker.State == "onRunning" then
				Spider.lastGround = now
			elseif up.Y < 0.9 and (now - (Spider.lastGround or now) > 1.0
				or (now - (Spider.lastGround or now) > 0.4
					and not workspace:Raycast(self.HRP.Position, -up * 25, rayParams(self)))) then
				-- No nearby surface in the direction we're attached to (wall or ceiling):
				-- release the custom gravity and fall with normal world gravity.
				up = UP
				if not slipFall and state == "none" then -- slipped off: start the Fall animation
					slipFall, slipFallStart = true, now
					Spider.wallFlipFall = false
					Spider.landStart = nil
				end
			end
		end
		if Spider.leapActive then Spider.lastGround = tick() end
		Spider.curUp = up
		return up
	end
end

-- one automatic tap on W after the walker starts, so walking works right away (also after respawn)
local function nudgeWalk()
	task.spawn(function()
		task.wait(0.6)
		pcall(function()
			local vim = game:GetService("VirtualInputManager")
			vim:SendKeyEvent(true, Enum.KeyCode.W, false, game)
			task.wait(0.1)
			vim:SendKeyEvent(false, Enum.KeyCode.W, false, game)
		end)
	end)
end

local function startWalker()
	if Controller or Spider.starting or not walkerOn then return end
	local char = LP.Character
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return end

	-- let the walker's animation set take over from the character's own Animate script
	local animate = char:FindFirstChild("Animate")
	if animate and animate:IsA("LocalScript") then animate.Disabled = true end
	local animator = hum:FindFirstChildOfClass("Animator")
	if animator then
		for _, t in ipairs(animator:GetPlayingAnimationTracks()) do t:Stop(0.1) end
	end

	Spider.starting = true
	setCamAndControls(true)
	local ok, result = pcall(function() return GravityController.new(LP) end)
	Spider.starting = false
	if ok and result then
		Controller = result
		Controller.GetGravityUp = Spider.gravityUp
		Controller.Transition = CFG.rotate
		Controller.JumpHandler = Spider.jumpHandler
		pcall(function() embedded:GetCameras().TransitionRate = CFG.rotate end)
		Spider.attach(hum)
		nudgeWalk()
		-- Let Roblox handle normal seats; the custom gravity controller must not
		-- fight the SeatWeld / Humanoid.Seated state.
		local seatConn
		seatConn = hum.Seated:Connect(function(active)
			if active then
				if Controller == result then
					Spider.detach()
					Controller = nil
					pcall(function() result:Destroy() end)
					local animateScript = char:FindFirstChild("Animate")
					if animateScript and animateScript:IsA("LocalScript") then animateScript.Disabled = false end
					setCamAndControls(false)
				end
			else
				task.delay(0.25, function()
					if LP.Character == char and hum.Parent and not hum.Sit and not hum.SeatPart and not Controller then
						startWalker()
					end
				end)
			end
		end)
		-- if the character dies the controller destroys itself; hand everything back
		hum.Died:Connect(function()
			if seatConn then seatConn:Disconnect(); seatConn = nil end
			if Controller == result then
				Spider.detach()
				Controller = nil
				setCamAndControls(false)
			end
		end)
	else
		warn("[Spiderman] could not start:", result)
		if animate and animate:IsA("LocalScript") then animate.Disabled = false end
		setCamAndControls(false)
	end
end

-- restart automatically after every respawn
LP.CharacterAdded:Connect(function(c)
	Spider.detach()
	if Controller then
		pcall(function() Controller:Destroy() end)
		Controller = nil
	end
	setCamAndControls(false)
	c:WaitForChild("Humanoid")
	c:WaitForChild("HumanoidRootPart")
	c:WaitForChild("Animate", 5)
	task.wait(0.5)
	startWalker()
end)

----------------------------------------------------------------------
-- UI: crosshair + landing circle + charge bar under the jump button
----------------------------------------------------------------------
local GuiService = game:GetService("GuiService")

local gui = Instance.new("ScreenGui")
gui.Name = "SpidermanUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 50
pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end

local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 8)
	c.Parent = o
end

-- small toast for "animation did not load"
local toast = Instance.new("TextLabel")
toast.AnchorPoint = Vector2.new(0.5, 0)
toast.Position = UDim2.new(0.5, 0, 0, 12)
toast.Size = UDim2.fromOffset(280, 28)
toast.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
toast.BackgroundTransparency = 0.2
toast.TextColor3 = Color3.new(1, 1, 1)
toast.Font = Enum.Font.Gotham
toast.TextSize = 13
toast.Visible = false
toast.Parent = gui
corner(toast, 8)
local toastId = 0
Spider.setNotify(function(msg)
	toastId = toastId + 1
	local id = toastId
	toast.Text = msg
	toast.Visible = true
	task.delay(3, function()
		if toastId == id then toast.Visible = false end
	end)
end)

-- crosshair ring + reason text (only while charging)
local focusRoot = Instance.new("Frame")
focusRoot.Size = UDim2.fromScale(1, 1)
focusRoot.BackgroundTransparency = 1
focusRoot.Visible = false
focusRoot.Parent = gui

local ring = Instance.new("Frame")
ring.AnchorPoint = Vector2.new(0.5, 0.5)
ring.Position = UDim2.fromScale(0.5, 0.5)
ring.Size = UDim2.fromOffset(64, 64)
ring.BackgroundTransparency = 1
ring.Parent = focusRoot
corner(ring, 32)
local ringStroke = Instance.new("UIStroke")
ringStroke.Thickness = 3
ringStroke.Color = Color3.fromRGB(70, 230, 110)
ringStroke.Parent = ring
local dot = Instance.new("Frame")
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.fromScale(0.5, 0.5)
dot.Size = UDim2.fromOffset(6, 6)
dot.BackgroundColor3 = Color3.new(1, 1, 1)
dot.BorderSizePixel = 0
dot.Parent = ring
corner(dot, 3)

local reasonLabel = Instance.new("TextLabel")
reasonLabel.AnchorPoint = Vector2.new(0.5, 0)
reasonLabel.Position = UDim2.new(0.5, 0, 0.5, 42)
reasonLabel.Size = UDim2.fromOffset(200, 20)
reasonLabel.BackgroundTransparency = 1
reasonLabel.Font = Enum.Font.GothamBold
reasonLabel.TextSize = 14
reasonLabel.Text = ""
reasonLabel.Parent = focusRoot

-- charge bar under the jump button
local chargeBg = Instance.new("Frame")
chargeBg.AnchorPoint = Vector2.new(0.5, 0)
chargeBg.Size = UDim2.fromOffset(90, 8)
chargeBg.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
chargeBg.BackgroundTransparency = 0.25
chargeBg.BorderSizePixel = 0
chargeBg.Visible = false
chargeBg.Parent = gui
corner(chargeBg, 4)
local chargeFill = Instance.new("Frame")
chargeFill.Size = UDim2.new(0, 0, 1, 0)
chargeFill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
chargeFill.BorderSizePixel = 0
chargeFill.Parent = chargeBg
corner(chargeFill, 4)

local jumpBtn, lastSearch = nil, 0
local function findJumpButton()
	if jumpBtn and jumpBtn.Parent and jumpBtn.AbsoluteSize.X > 0 then return jumpBtn end
	jumpBtn = nil
	if tick() - lastSearch < 1 then return nil end
	lastSearch = tick()
	local pg = LP:FindFirstChild("PlayerGui")
	if pg then
		for _, d in ipairs(pg:GetDescendants()) do
			if d.Name == "JumpButton" and d:IsA("GuiButton") and d.Visible and d.AbsoluteSize.X > 0 then
				jumpBtn = d
				break
			end
		end
	end
	return jumpBtn
end

local function placeBar()
	local b = findJumpButton()
	if b then
		local sg = b:FindFirstAncestorOfClass("ScreenGui")
		local inset = Vector2.new(0, 0)
		if sg and not sg.IgnoreGuiInset then inset = GuiService:GetGuiInset() end
		local p, s = b.AbsolutePosition + inset, b.AbsoluteSize
		chargeBg.Size = UDim2.fromOffset(math.max(s.X, 70), 8)
		chargeBg.Position = UDim2.fromOffset(p.X + s.X / 2, p.Y + s.Y + 8)
	else
		chargeBg.Size = UDim2.fromOffset(160, 8)
		chargeBg.Position = UDim2.new(0.5, 0, 0.88, 0)
	end
end

-- landing circle in the world (only you see it)
local marker = Instance.new("Part")
marker.Name = "SpidermanMarker"
marker.Anchored = true
marker.CanCollide = false
marker.CanQuery = false
marker.CanTouch = false
marker.Shape = Enum.PartType.Cylinder
marker.Size = Vector3.new(0.2, 5, 5)
marker.Material = Enum.Material.Neon
marker.Transparency = 0.35

-- jump arc preview: a curved line from you to the dot (only you see it)
local ARC_SEGS = 28
local arcFolder = Instance.new("Folder")
arcFolder.Name = "SpidermanArc"
local arcParts = {}
for i = 1, ARC_SEGS do
	local seg = Instance.new("Part")
	seg.Name = "ArcSeg"
	seg.Anchored = true
	seg.CanCollide = false
	seg.CanQuery = false
	seg.CanTouch = false
	seg.CastShadow = false
	seg.Material = Enum.Material.Neon
	seg.Transparency = 0.3
	seg.Size = Vector3.new(0.2, 0.2, 1)
	seg.Parent = arcFolder
	arcParts[i] = seg
end

local function hideArc()
	arcFolder.Parent = nil
end

local function drawArc(plan, col)
	local c = Controller
	if not _G.SpiderCfg.jumpLine or not (c and c.HRP and plan and plan.goal and plan.T and plan.gEff) or plan.T <= 0 then
		hideArc()
		return
	end
	local p0 = c.HRP.Position
	local T, g = plan.T, plan.gEff
	local v0 = (plan.goal - p0) / T + Vector3.new(0, 0.5 * g * T, 0) -- same arc the leap flies
	local width = math.clamp((plan.goal - p0).Magnitude / 150, 0.12, 0.6)
	local prev = p0
	for i = 1, ARC_SEGS do
		local t = T * i / ARC_SEGS
		local pos = p0 + v0 * t + Vector3.new(0, -0.5 * g * t * t, 0)
		local seg = arcParts[i]
		local len = (pos - prev).Magnitude
		if len > 0.01 then
			seg.Size = Vector3.new(width, width, len)
			seg.CFrame = CFrame.lookAt((prev + pos) / 2, pos)
		end
		seg.Color = col
		prev = pos
	end
	arcFolder.Parent = workspace.CurrentCamera
end

Spider.focusUpdate = function(active, plan, amount)
	focusRoot.Visible = false -- no screen-center circle, only the world marker
	chargeBg.Visible = active and true or false
	if not active then
		marker.Parent = nil
		hideArc()
		return
	end
	placeBar()
	local col = (plan and plan.ok) and Color3.fromRGB(70, 230, 110) or Color3.fromRGB(240, 70, 70)
	if plan and plan.ok and plan.short then col = Color3.fromRGB(255, 200, 60) end
	ringStroke.Color = col
	reasonLabel.Text = plan and plan.reason or ""
	reasonLabel.TextColor3 = col
	chargeFill.Size = UDim2.new(amount or 0, 0, 1, 0)
	chargeFill.BackgroundColor3 = Color3.fromRGB(255, 255, 255):Lerp(Color3.fromRGB(70, 230, 110), amount or 0)
	if (amount or 0) >= 0.999 then -- full: the bar breathes white
		chargeFill.BackgroundColor3 = chargeFill.BackgroundColor3:Lerp(Color3.new(1, 1, 1), (0.5 + 0.5 * math.sin(tick() * 14)) * 0.6)
	end
	if plan and plan.target then
		local n = plan.normal
		local pos = plan.target + n * 0.1
		local goalCF = CFrame.lookAt(pos, pos + n) * CFrame.Angles(0, math.pi / 2, 0)
		local camera = workspace.CurrentCamera
		local cameraPosition = camera and camera.CFrame.Position or (pos + n * 10)
		if plan.air then -- face the camera so it stays visible
			goalCF = CFrame.lookAt(pos, cameraPosition) * CFrame.Angles(0, math.pi / 2, 0)
		end
		marker.CFrame = marker.Parent and marker.CFrame:Lerp(goalCF, 0.6) or goalCF
		local size = math.clamp((pos - cameraPosition).Magnitude / 20, 3, 60)
		marker.Size = Vector3.new(0.2, size, size) -- grows with distance
		marker.Color = col
		marker.Parent = workspace.CurrentCamera
		drawArc(plan, col)
	else
		marker.Parent = nil
		hideArc()
	end
end

----------------------------------------------------------------------
-- start right away (no on/off button)
----------------------------------------------------------------------
walkerOn = true
if LP.Character then
	task.spawn(function()
		local char = LP.Character
		char:WaitForChild("Humanoid")
		char:WaitForChild("HumanoidRootPart")
		char:WaitForChild("Animate", 5)
		task.wait(0.5)
		startWalker()
	end)
end

----------------------------------------------------------------------
-- WATCHDOG: keep the joystick alive and retry if the walker ever stops
----------------------------------------------------------------------
local function say(msg)
	toastId = toastId + 1
	local id = toastId
	toast.Text = msg
	toast.Visible = true
	task.delay(4, function()
		if toastId == id then toast.Visible = false end
	end)
end

local function repairTouch()
	if not UIS_.TouchEnabled then return end
	local okC, cm = pcall(function() return embedded:GetControls() end)
	if not okC or not cm then return end
	local pg = LP:FindFirstChildOfClass("PlayerGui")
	if not pg then return end
	local missing = (not cm.touchGui) or (not cm.touchGui.Parent) or (not cm.touchGui.Enabled)
		or (cm.touchControlFrame ~= nil and #cm.touchControlFrame:GetChildren() == 0)
	if not missing then return end
	if not cm.touchGui or not cm.touchGui.Parent then
		pcall(function() cm:CreateTouchGuiContainer() end)
	end
	if cm.touchGui then
		cm.touchGui.Enabled = true
		if cm.touchGui.Parent ~= pg then cm.touchGui.Parent = pg end
	end
	pcall(function() cm:OnLastInputTypeChanged(Enum.UserInputType.Touch) end)
	pcall(function() cm:Enable(true) end)
end

task.spawn(function()
	local fails = 0
	while true do
		task.wait(1.5)
		local char = LP.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if Controller then
			fails = 0
			repairTouch()
		elseif walkerOn and hum and hum.Health > 0 and char:FindFirstChild("HumanoidRootPart") and fails < 5 then
			fails = fails + 1
			startWalker()
			if not Controller and fails >= 5 then
				say("Spiderman could not start")
			end
		end
	end
end)

