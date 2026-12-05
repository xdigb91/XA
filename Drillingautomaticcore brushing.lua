local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local VirtualInputManager
pcall(function()
	VirtualInputManager = game:GetService("VirtualInputManager")
end)

local LP = Players.LocalPlayer
local camera = workspace.CurrentCamera
local scriptRunning = false
local statusText
local progressText = nil
local frag = { relic = 0, relicSeen = {}, rare = { VoidChest = true, DiamondChest = true, GoldChest = true } }

local CFG_PATH = "DrillAutoConfig.txt"
local cfg = { core = true, loaded = false }

local function cfgLoad()
	pcall(function()
		if type(isfile) ~= "function" or not isfile(CFG_PATH) then return end
		local raw = readfile(CFG_PATH)
		if type(raw) ~= "string" then return end
		cfg.loaded = true
		for k, v in string.gmatch(raw, "([%w_]+)=([01])") do
			if k == "core" then cfg.core = v == "1" end
		end
	end)
end

local function cfgSave()
	pcall(function()
		if type(writefile) ~= "function" then return end
		writefile(CFG_PATH, string.format("core=%d\n", cfg.core and 1 or 0))
	end)
end

cfgLoad()
local farCF = nil
local archiveCF = nil
local lobbyGuardRef = nil
local lobbyLockUntil = 0
local defaultGravity = workspace.Gravity
if defaultGravity <= 1 then defaultGravity = 196.2 end

local function setAllPromptDurationZero()
	for _, prompt in ipairs(workspace:GetDescendants()) do
		if prompt:IsA("ProximityPrompt") then
			prompt.HoldDuration = 0
		end
	end
end

local function hideLoading()
	pcall(function()
		local targets = {}
		local okCg, cg = pcall(function() return game:GetService("CoreGui") end)
		if okCg and cg then table.insert(targets, cg) end
		local okHui, hui = pcall(function() return gethui and gethui() end)
		if okHui and hui then table.insert(targets, hui) end
		table.insert(targets, LP:FindFirstChild("PlayerGui"))
		for _, root in ipairs(targets) do
			if root then
				for _, obj in ipairs(root:GetDescendants()) do
					if obj:IsA("ScreenGui") then
						local n = string.lower(obj.Name)
						if string.find(n, "loading", 1, true) or string.find(n, "pause", 1, true) then
							obj.Enabled = false
						end
					end
				end
			end
		end
	end)
end

local lastPromptScan = 0

RunService.Heartbeat:Connect(function()
	local now = os.clock()
	if now - lastPromptScan < 0.5 then return end
	lastPromptScan = now
	pcall(hideLoading)
	if not scriptRunning then return end
	pcall(setAllPromptDurationZero)
end)

setAllPromptDurationZero()

local dead = false
local runLoop = nil
local moveActive = false
local noclipConn = nil

local SERVER_1 = "钻探至地球核心"
local SERVER_2 = "地球"
local currentServerName = ""

local function srvMode()
	local raw = currentServerName
	if not raw or raw == "" then return 0 end
	local clean = raw:gsub("\226\128\139", ""):gsub("\194\160", " "):gsub("\227\128\128", " ")
	clean = string.match(clean, "^%s*(.-)%s*$") or clean
	if clean == SERVER_2 then return 2 end
	if string.find(clean, SERVER_1, 1, true) then return 1 end
	return 0
end

task.spawn(function()
	pcall(function()
		local info = MarketplaceService:GetProductInfo(game.PlaceId)
		currentServerName = info.Name
	end)
end)

local TARGET_X = 35537.891
local TARGET_PLACE_ID = 101906032112547
local FIX_START_Y = 102.41
local STEP_DIST = 7.891
local MOVE_CHUNK = 80
local MOVE_CHUNK_WAIT = 0.1
local MOVE_SPEED = 441.0584
local GATE_STEPS = { 378.91, 520.1314, 666.66 }
local GATE_STEP_GAP = 0.78

local LOCK_Z = -770.78
local ROTATE_DELAY = 0.178
local Z_LIMIT = -74
local CALL_GAP = 0.0178
local CHECK_RANGE = 5
local startPos = nil
local currentPoint = nil
local lockedPos = nil
local nextTouchSearch = 0

local pointList = {
	{
		pos = Vector3.new(52.46, 2.67, -63.39),
		callback = function()
			local args = {
				[1] = workspace.Lobby.Drills.Model:GetChildren()[2].QueueSpot,
				[2] = 1,
				[3] = "Earth",
				[4] = true,
				[5] = false
			}
			ReplicatedStorage.Packages._Index["sleitnick_knit@1.4.6"].knit.Services.TeleportManagerService.RF.CreatedZone:InvokeServer(unpack(args))
		end
	},
	{
		pos = Vector3.new(17.46, 2.67, -63.39),
		callback = function()
			local args = {
				[1] = workspace.Lobby.Drills.Model.Model.QueueSpot,
				[2] = 1,
				[3] = "Earth",
				[4] = true,
				[5] = false
			}
			ReplicatedStorage.Packages._Index["sleitnick_knit@1.4.6"].knit.Services.TeleportManagerService.RF.CreatedZone:InvokeServer(unpack(args))
		end
	},
	{
		pos = Vector3.new(-15.54, 2.67, -63.39),
		callback = function()
			local args = {
				[1] = workspace.Lobby.Drills.Model:GetChildren()[4].QueueSpot,
				[2] = 1,
				[3] = "Earth",
				[4] = true,
				[5] = false
			}
			ReplicatedStorage.Packages._Index["sleitnick_knit@1.4.6"].knit.Services.TeleportManagerService.RF.CreatedZone:InvokeServer(unpack(args))
		end
	},
	{
		pos = Vector3.new(-48.54, 2.67, -63.39),
		callback = function()
			local args = {
				[1] = workspace.Lobby.Drills.Model:GetChildren()[3].QueueSpot,
				[2] = 1,
				[3] = "Earth",
				[4] = true,
				[5] = false
			}
			ReplicatedStorage.Packages._Index["sleitnick_knit@1.4.6"].knit.Services.TeleportManagerService.RF.CreatedZone:InvokeServer(unpack(args))
		end
	}
}

local function hasPlayerNear(pos)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then
			local ch = plr.Character
			if ch then
				local part = ch:FindFirstChild("HumanoidRootPart")
				if part then
					local dx = part.Position.X - pos.X
					local dz = part.Position.Z - pos.Z
					if math.sqrt(dx * dx + dz * dz) <= CHECK_RANGE then
						return true
					end
				end
			end
		end
	end
	return false
end

local touchCache = {}
local touchCacheTime = 0

local function entryHasMe(entry)
	local char = LP.Character
	if not char then return false end
	if char:IsDescendantOf(entry.model) then return true end
	local root = char:FindFirstChild("HumanoidRootPart")
	if not root then return false end
	local rp = root.Position
	for _, q in ipairs(entry.parts) do
		local qp = q.Position
		local dx = qp.X - rp.X
		local dy = qp.Y - rp.Y
		local dz = qp.Z - rp.Z
		if dx * dx + dy * dy + dz * dz <= 64 then
			return true
		end
	end
	return false
end

local function entryHasOther(entry)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then
			local ch = plr.Character
			if ch then
				if ch:IsDescendantOf(entry.model) then return true end
				local root = ch:FindFirstChild("HumanoidRootPart")
				if root then
					local rp = root.Position
					for _, q in ipairs(entry.parts) do
						local qp = q.Position
						local dx = qp.X - rp.X
						local dy = qp.Y - rp.Y
						local dz = qp.Z - rp.Z
						if dx * dx + dy * dy + dz * dz <= 64 then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

local function buildTouchCache()
	local list = {}
	local char = LP.Character
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("Model") and obj ~= char then
			local parts = {}
			local touch = nil
			for _, q in ipairs(obj:GetDescendants()) do
				local cls = q.ClassName
				if cls == "TouchInterest" or cls == "TouchTransmitter" then
					local holder = q.Parent
					if holder and holder:IsA("BasePart") then
						touch = touch or holder
					end
				elseif q:IsA("BasePart") then
					parts[#parts + 1] = q
				end
			end
			if touch then
				parts[#parts + 1] = touch
				list[#list + 1] = { model = obj, touch = touch, parts = parts }
			end
		end
	end
	touchCache = list
	touchCacheTime = os.clock()
end

local function touchCacheList()
	if #touchCache == 0 or os.clock() - touchCacheTime > 1.5 then
		buildTouchCache()
	end
	return touchCache
end

local function currentInAnyTouchModel()
	touchCacheList()
	for _, e in ipairs(touchCache) do
		if e.model.Parent and entryHasMe(e) then
			return true
		end
	end
	return false
end

local function findTouchModel(origin, nth)
	touchCacheList()
	local cands = {}
	for _, e in ipairs(touchCache) do
		if e.model.Parent and not entryHasOther(e) then
			local pos = e.touch.Position
			local dx = pos.X - origin.X
			local dz = pos.Z - origin.Z
			cands[#cands + 1] = { e = e, d = dx * dx + dz * dz }
		end
	end
	if #cands == 0 then
		return nil, nil
	end
	table.sort(cands, function(a, b)
		return a.d < b.d
	end)
	local want = nth or 1
	if want > #cands then want = #cands end
	if want < 1 then want = 1 end
	local pick = cands[want]
	return pick.e.model, pick.e.touch
end

local function currentTouchModel()
	touchCacheList()
	for _, e in ipairs(touchCache) do
		if e.model.Parent and entryHasMe(e) then
			return e.model, e.touch
		end
	end
	return nil, nil
end

local function findTouchModelExcept(origin, skip)
	touchCacheList()
	local cands = {}
	for _, e in ipairs(touchCache) do
		if e.model.Parent and e.model ~= skip and not entryHasOther(e) then
			local pos = e.touch.Position
			local dx = pos.X - origin.X
			local dz = pos.Z - origin.Z
			cands[#cands + 1] = { e = e, d = dx * dx + dz * dz }
		end
	end
	if #cands == 0 then
		return nil, nil
	end
	table.sort(cands, function(a, b)
		return a.d < b.d
	end)
	return cands[1].e.model, cands[1].e.touch
end

local function getNearestFreePoint(origin)
	local best = nil
	local bestDist = nil
	for _, cand in ipairs(pointList) do
		if not hasPlayerNear(cand.pos) then
			local dx = cand.pos.X - origin.X
			local dz = cand.pos.Z - origin.Z
			local dist = dx * dx + dz * dz
			if not bestDist or dist < bestDist then
				bestDist = dist
				best = cand
			end
		end
	end
	return best
end

local function runRemoteOnce()
	for i = 1, #pointList do
		if dead then return end
		pcall(pointList[i].callback)
		task.wait(CALL_GAP)
	end
end

local zoneCallActive = false

local function startZoneCallLoop()
	if zoneCallActive then return end
	zoneCallActive = true
	task.spawn(function()
		while not dead and scriptRunning do
			if lockedPos then
				for i = 1, #pointList do
					if dead or not scriptRunning then break end
					pcall(pointList[i].callback)
					task.wait(CALL_GAP)
				end
			end
			task.wait(0.38)
		end
		zoneCallActive = false
	end)
end

local callsActive = false

local function doCalls()
	while scriptRunning and lockedPos and not dead do
		for i = 1, #pointList do
			if not (scriptRunning and lockedPos) then
				return
			end
			pcall(pointList[i].callback)
			task.wait(CALL_GAP)
		end
	end
end

local lastCheck = 0
local CHECK_INTERVAL = 0.15
local currentChest = nil
local teleporting = false
local scanConn = nil
local lastUsedChestId = nil
local saveOriginCFrame = nil
local CHEST_WAIT_AFTER_TELEPORT = 0.456
local CHEST_STAY = 0
local CHEST_RESULT_MAX = 3.8
local CHEST_RESULT_GAP = 0.078
local DIG_STAY = 0.38
local DIG_WAIT = 0
local DIG_RANGE = math.huge
local CHEST_TRY_GAP = 0.01
local DIG_TRY_GAP = 0.01

local function hasLockIcon(model)
	local lockGui = model:FindFirstChild("LockGui", true)
	if not lockGui then return false end
	return lockGui:FindFirstChild("Icon") ~= nil
end

local failCooldown = {}
local gateSaved = {}
local chestBusy = false
local skippedChests = {}
local lastTeleportAt = 0
local gateCooldownUntil = 0
local function isPathName(name)
	local nm = string.lower(name)
	nm = string.gsub(nm, "[%s_%-%./%(%)]", "")
	return string.find(nm, "tiercrystal", 1, true) ~= nil
end

local function isTierObj(obj)
	if isPathName(obj.Name) then return true end
	local p = obj.Parent
	return p ~= nil and isPathName(p.Name)
end

local function tierLoadedNear(pos, cur)
	local ok, found = pcall(function()
		for _, obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("BasePart") and isTierObj(obj) and obj ~= cur and obj.Parent ~= cur and not gateSaved[obj] then
				if obj.Size.Magnitude > 0 then
					return true
				end
			end
		end
		return false
	end)
	return ok and found == true
end

local chestNames = { CommonChest = true, VoidChest = true, DiamondChest = true, GoldChest = true }

local function isChestTarget(obj)
	return chestNames[obj.Name] == true and (obj:IsA("Model") or obj:IsA("BasePart"))
end

local function chestModelOf(obj)
	if obj:IsA("Model") then
		return obj
	end
	return obj:FindFirstAncestorOfClass("Model") or obj
end

local function getChestPrompt(model)
	local fallback = nil
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("ProximityPrompt") then
			if d.Enabled then
				return d
			end
			fallback = fallback or d
		end
	end
	return fallback
end

local treasureDone = {}
local treasureChestDone = {}

local function isTreasureRoom(obj)
	return obj.Name:find("TreasureRoomProps", 1, true) ~= nil and (obj:IsA("Model") or obj:IsA("BasePart"))
end


local chestCacheTime = 0
local chestCacheRoom = nil
local chestCacheChest = nil
local chestCacheAny = nil

local function scanChests()
	local now = os.clock()
	if now - chestCacheTime < 0.178 then
		return chestCacheRoom, chestCacheChest, chestCacheAny
	end
	chestCacheTime = now
	local roomHit = nil
	local roomChest = nil
	local anyChest = nil
	local anyDist = nil
	local refPos = hrp and hrp.Position or Vector3.zero
	for _, obj in ipairs(workspace:GetDescendants()) do
		local cd = failCooldown[obj]
		if isChestTarget(obj) and obj ~= lastUsedChestId and not skippedChests[obj] and not (cd and now < cd) then
			local m = chestModelOf(obj)
			if m and not hasLockIcon(m) then
				local prompt = getChestPrompt(m)
				if prompt and prompt.Enabled then
					local opos = obj:IsA("BasePart") and obj.Position or obj:GetPivot().Position
					local od = (opos - refPos).Magnitude
					if not anyDist or od < anyDist then
						anyDist = od
						anyChest = obj
					end
					if not roomChest then
						local anc = obj.Parent
						while anc and anc ~= workspace do
							if isTreasureRoom(anc) and not treasureDone[anc] then
								roomHit = anc
								roomChest = obj
								break
							end
							anc = anc.Parent
						end
					end
				end
			end
		end
	end
	chestCacheRoom = roomHit
	chestCacheChest = roomChest
	chestCacheAny = anyChest
	return roomHit, roomChest, anyChest
end

local function countChestsNear(pos, radius)
	local n = 0
	pcall(function()
		for _, obj in ipairs(workspace:GetDescendants()) do
			if isChestTarget(obj) and obj ~= lastUsedChestId and not skippedChests[obj] then
				local m = chestModelOf(obj)
				if m and not hasLockIcon(m) then
					local prompt = getChestPrompt(m)
					if prompt and prompt.Enabled then
						local opos = obj:IsA("BasePart") and obj.Position or obj:GetPivot().Position
						if (opos - pos).Magnitude <= radius then
							n = n + 1
						end
					end
				end
			end
		end
	end)
	return n
end

local function findTreasureChest()
	for _, room in ipairs(workspace:GetDescendants()) do
		if isTreasureRoom(room) and not treasureDone[room] then
			local found = nil
			for _, d in ipairs(room:GetDescendants()) do
				if isChestTarget(d) and not treasureChestDone[d] then
					local m = chestModelOf(d)
					local prompt = getChestPrompt(m)
					if prompt then
						found = d
						break
					end
				end
			end
			if found then
				return room, found
			end
		end
	end
	return nil, nil
end


local function isChestOpened(chestNode)
	if not chestNode or chestNode.Parent == nil then return true end
	local model = chestModelOf(chestNode)
	local prompt = getChestPrompt(model)
	if prompt and prompt.Enabled then return false end
	if hasLockIcon(model) then return false end
	return true
end

local function interactChest(chestNode)
	local char = LP.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local model = chestModelOf(chestNode)
	local prompt = getChestPrompt(model)
	if not prompt then return end
	local holder = prompt.Parent
	if holder and holder:IsA("BasePart") then
		if (hrp.Position - holder.Position).Magnitude > prompt.MaxActivationDistance + 2 then
			return
		end
	end
	pcall(function()
		fireproximityprompt(prompt)
	end)
end

local function findAnyInteractChest()
	for _, obj in ipairs(workspace:GetDescendants()) do
		if isChestTarget(obj) then
			local parentModel = chestModelOf(obj)
			if parentModel and not hasLockIcon(parentModel) then
				local prompt = getChestPrompt(parentModel)
				if prompt and prompt.Enabled then
					return obj
				end
			end
		end
	end
	return nil
end

local function findAnyChestGlobal(rareOnly)
	local now = os.clock()
	for _, obj in ipairs(workspace:GetDescendants()) do
		local hit = false
		if rareOnly then
			if frag.rare[obj.Name] and (obj:IsA("Model") or obj:IsA("BasePart")) then
				hit = true
			end
		elseif isChestTarget(obj) then
			hit = true
		end
		if hit and obj ~= lastUsedChestId and not skippedChests[obj] then
			local cd = failCooldown[obj]
			if not (cd and now < cd) then
				local m = chestModelOf(obj)
				if m and not hasLockIcon(m) then
					local p = getChestPrompt(m)
					if p and p.Enabled then
						return obj
					end
				end
			end
		end
	end
	return nil
end

local function findNearChest(origin, range)
	local best = nil
	local bestDist = nil
	for _, obj in ipairs(workspace:GetDescendants()) do
		if isChestTarget(obj) then
			local parentModel = chestModelOf(obj)
			if parentModel and not hasLockIcon(parentModel) then
				local prompt = getChestPrompt(parentModel)
				if prompt and prompt.Enabled then
					local pos = obj:IsA("BasePart") and obj.Position or obj:GetPivot().Position
					local d = (pos - origin).Magnitude
					if d <= range and (not bestDist or d < bestDist) then
						bestDist = d
						best = obj
					end
				end
			end
		end
	end
	return best
end

local function normName(nm)
	return (string.gsub(string.lower(nm), "[%s_%-%./%(%)]", ""))
end

local function teleportToChest(chestNode)
	if teleporting then return end
	local char = LP.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	if chestNode == lastUsedChestId then return end
	local cd = failCooldown[chestNode]
	if cd and os.clock() < cd then return end

	local model = chestModelOf(chestNode)
	local prompt = getChestPrompt(model)
	local anchor = prompt and prompt.Parent
	if not (anchor and anchor:IsA("BasePart")) then
		anchor = chestNode:IsA("BasePart") and chestNode or nil
	end

	saveOriginCFrame = hrp.CFrame
	chestBusy = true
	moveActive = false
	teleporting = true
	currentChest = chestNode

	lastTeleportAt = os.clock()
	local basePos = anchor and anchor.Position or chestNode:GetPivot().Position
	local downOff = 6.6666
	if prompt then
		local md0 = prompt.MaxActivationDistance or 10
		if md0 + 2 < downOff then
			downOff = math.max(0.78, md0 - 0.78)
		end
	end

	pcall(function()
		hrp.CFrame = CFrame.new(basePos + Vector3.new(0, -downOff, 0))
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
	end)

	task.wait(CHEST_WAIT_AFTER_TELEPORT)
	local livePrompt = getChestPrompt(chestModelOf(chestNode))
	if livePrompt and not livePrompt.Enabled then
		skippedChests[chestNode] = true
		lastUsedChestId = chestNode
		teleporting = false
		currentChest = nil
		chestBusy = false
		if saveOriginCFrame then
			pcall(function()
				hrp.CFrame = saveOriginCFrame
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end)
		end
		return
	end
	if livePrompt then
		prompt = livePrompt
		local p2 = livePrompt.Parent
		if p2 and p2:IsA("BasePart") then
			basePos = p2.Position
		end
	end
	local t0 = os.clock()
	while os.clock() - t0 < CHEST_RESULT_MAX do
		if isChestOpened(chestNode) then break end
		if os.clock() < lobbyLockUntil then break end
		local rv = nil
		pcall(function()
			for _, o in ipairs(workspace:GetDescendants()) do
				if rv == nil and o.Name == "RelicVisual" then
					local okR, rp = pcall(function()
						return o:IsA("BasePart") and o.Position or o:GetPivot().Position
					end)
					if okR and rp and (rp - basePos).Magnitude < 278 then
						rv = o
					end
				end
			end
		end)
		if rv then
			frag.relic = frag.relic + 1
			if os.clock() >= lobbyLockUntil then
				statusText.Text = "检测到水晶，正在传送"
			end
			for kk = 1, 8 do
				local okR2, rp2 = pcall(function()
					return rv:IsA("BasePart") and rv.Position or rv:GetPivot().Position
				end)
				if okR2 and rp2 then
					pcall(function()
						hrp.CFrame = CFrame.new(Vector3.new(rp2.X + 0.78, rp2.Y + 1.78, rp2.Z))
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.AssemblyAngularVelocity = Vector3.zero
					end)
				end
				task.wait(0.078)
				if rv.Parent == nil then break end
			end
			pcall(function()
				hrp.CFrame = CFrame.new(basePos + Vector3.new(0, -downOff, 0))
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end)
		end
		local live = getChestPrompt(chestModelOf(chestNode))
		if not live or not live.Enabled then break end
		pcall(function()
			fireproximityprompt(live)
		end)
		if isChestOpened(chestNode) then break end
		task.wait(CHEST_RESULT_GAP)
	end

	local opened = isChestOpened(chestNode)
	if not opened then
		if os.clock() >= lobbyLockUntil then
			statusText.Text = "宝箱未完成互动，原地重试"
		end
		local tries = 0
		while not opened and tries < 78 do
			tries = tries + 1
			if os.clock() < lobbyLockUntil then break end
			local live = getChestPrompt(chestModelOf(chestNode))
			if not live then break end
			pcall(function()
				fireproximityprompt(live)
			end)
			task.wait(0.38)
			opened = isChestOpened(chestNode)
		end
	end
	if opened then
		lastUsedChestId = chestNode
		skippedChests[chestNode] = true
	else
		failCooldown[chestNode] = os.clock() + 7
	end

	if saveOriginCFrame then
		pcall(function()
			local sp = saveOriginCFrame.Position
			hrp.CFrame = CFrame.new(Vector3.new(sp.X, FIX_START_Y, sp.Z))
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end)
	end

	teleporting = false
	currentChest = nil
	chestBusy = false

	if opened then
		local nxt = findAnyChestGlobal()
		if nxt then
			task.spawn(function()
				teleportToChest(nxt)
			end)
		end
	end
end

local digSaved = {}

local function belongsToChest(p)
	local cur = p.Parent
	while cur and cur ~= workspace do
		if cur.Name == "CommonChest" or cur:FindFirstChild("CommonChest") then
			return true
		end
		cur = cur.Parent
	end
	return false
end

local function findDigPrompt(origin, dir)
	local best = nil
	local bestD = math.huge
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj:IsA("ProximityPrompt") and obj.Enabled and not digSaved[obj] then
			if obj.ObjectText == "Dig Spot" and obj.ActionText == "Dig" then
				local parent = obj.Parent
				local ok, pos = pcall(function()
					return parent:IsA("BasePart") and parent.Position or parent:GetPivot().Position
				end)
				if ok and pos then
					local rel = pos - origin
					local d = Vector3.new(rel.X, 0, rel.Z).Magnitude
					if d <= DIG_RANGE and rel:Dot(dir) > -1 and d < bestD then
						bestD = d
						best = obj
					end
				end
			end
		end
	end
	return best
end

local function teleportToDig(prompt)
	local char = LP.Character
	if not char then return end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	local anchor = prompt.Parent
	if not anchor then return end
	local okPos, basePos = pcall(function()
		return anchor:IsA("BasePart") and anchor.Position or anchor:GetPivot().Position
	end)
	if not okPos or not basePos then return end

	saveOriginCFrame = hrp.CFrame
	chestBusy = true
	moveActive = false
	teleporting = true
	statusText.Text = "已找到埋藏点并挖掘"

	local fixedPos = Vector3.new(basePos.X, FIX_START_Y, basePos.Z)
	pcall(function()
		hrp.CFrame = CFrame.new(fixedPos)
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
	end)

	if DIG_WAIT > 0 then
		task.wait(DIG_WAIT)
	end
	local t0 = os.clock()
	while os.clock() - t0 < DIG_STAY do
		if os.clock() < lobbyLockUntil then break end
		if not prompt.Parent or not prompt.Enabled then
			break
		end
		pcall(function()
			fireproximityprompt(prompt)
		end)
		task.wait(DIG_TRY_GAP)
	end

	digSaved[prompt] = true
	if saveOriginCFrame then
		pcall(function()
			local sp = saveOriginCFrame.Position
			hrp.CFrame = CFrame.new(Vector3.new(sp.X, FIX_START_Y, sp.Z))
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end)
	end
	teleporting = false
	chestBusy = false
	statusText.Text = "正在寻找地下城和宝箱"
end

local function new(cls, props)
	local o = Instance.new(cls)
	for k, v in next, props do o[k] = v end
	return o
end

local function round(o, r)
	local uc = Instance.new("UICorner")
	uc.CornerRadius = r and UDim.new(0, r) or UDim.new(1, 0)
	uc.Parent = o
	return o
end

local function stroke(o, thick, trans)
	local s = Instance.new("UIStroke")
	s.Thickness = thick
	s.Transparency = trans
	s.Color = Color3.new(1, 1, 1)
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = o
	return o
end

local endTextLock = false
local lastStatusText = ""

local toggleHandler = nil
local ui = (function()
local UI_URL = "https://raw.githubusercontent.com/jiuyijiuyijiuyi91/UIKu/refs/heads/main/ui.lua"
local BG_URL = "https://raw.githubusercontent.com/jiuyijiuyijiuyi91/XJW666/refs/heads/main/%E7%BE%A4%E5%8F%8B%E5%88%86%E4%BA%AB.png"
local WindUI = nil
pcall(function()
local s = nil
if type(readfile) == "function" then
local okCache, cached = pcall(readfile, "Aero_ui.lua")
if okCache and type(cached) == "string" and #cached > 1000 then
s = cached
end
end
if not s then
local okGet, remote = pcall(function()
return game:HttpGet(UI_URL)
end)
if okGet and type(remote) == "string" and #remote > 1000 then
s = remote
end
end
if not s then
return
end
local chunk = loadstring(s)
if not chunk then
return
end
local okRun, lib = pcall(chunk)
if okRun and type(lib) == "table" and type(lib.CreateWindow) == "function" then
WindUI = lib
end
end)
if type(WindUI) ~= "table" or type(WindUI.CreateWindow) ~= "function" then
return nil
end
local THEME_NAME = "Dark"
do
local theme = {
Name = "Aurora",
Accent = Color3.fromHex("#81A1C1"),
Background = Color3.fromHex("#1C222B"),
Dialog = Color3.fromHex("#2B303B"),
Outline = Color3.fromHex("#3E4755"),
Text = Color3.fromHex("#E0F7FA"),
Placeholder = Color3.fromHex("#7A8699"),
Button = Color3.fromHex("#2B303B"),
Icon = Color3.fromHex("#88C0D0"),
Toggle = Color3.fromHex("#81A1C1"),
ToggleBar = Color3.fromHex("#3E4755"),
Checkbox = Color3.fromHex("#81A1C1"),
CheckboxIcon = Color3.fromHex("#1C222B"),
Slider = Color3.fromHex("#81A1C1"),
SliderThumb = Color3.fromHex("#88C0D0"),
}
local okAdd = pcall(function()
WindUI:AddTheme(theme)
end)
if not okAdd then
pcall(function()
WindUI.AddTheme(theme)
end)
end
if type(WindUI.Themes) == "table" and WindUI.Themes["Aurora"] then
THEME_NAME = "Aurora"
end
end
local function resolveBackground()
local okAsset, asset = pcall(function()
local conv = getcustomasset or getsynasset
if type(conv) ~= "function" or type(writefile) ~= "function" then
return nil
end
local path = "DrillBg.png"
local need = true
if type(isfile) == "function" and type(readfile) == "function" then
local okIs, exists = pcall(isfile, path)
if okIs and exists then
local okSize, size = pcall(function()
return #readfile(path)
end)
if okSize and type(size) == "number" and size > 1000 then
need = false
end
end
end
if need then
local data = game:HttpGet(BG_URL)
if type(data) ~= "string" or #data < 1000 then
return nil
end
writefile(path, data)
end
return conv(path)
end)
if okAsset and type(asset) == "string" and asset ~= "" then
return asset
end
return nil
end
local BACKGROUND = resolveBackground()
local C = {
bg = Color3.fromRGB(24, 24, 29),
text = Color3.fromRGB(245, 247, 252),
sub = Color3.fromRGB(176, 184, 200),
good = Color3.fromRGB(52, 211, 153),
bad = Color3.fromRGB(240, 86, 92),
white = Color3.new(1, 1, 1),
}
local windowConfig = {
Title = "钻探刷核心",
Icon = "pickaxe",
IconThemed = true,
Author = "XJW",
Folder = "AeroDrill",
SideBarWidth = 180,
Size = UDim2.fromOffset(520, 380),
Transparent = true,
Theme = THEME_NAME,
Resizable = true,
BackgroundImageTransparency = 0.35,
OpenButton = {
Title = "钻探刷核心",
CornerRadius = UDim.new(1, 0),
StrokeThickness = 3,
Enabled = true,
Draggable = true,
OnlyMobile = false,
Scale = 0.9,
Color = ColorSequence.new({
ColorSequenceKeypoint.new(0, Color3.fromHex("5E81AC")),
ColorSequenceKeypoint.new(1, Color3.fromHex("88C0D0")),
}),
},
}
if BACKGROUND then
windowConfig.Background = BACKGROUND
end
local Window = WindUI:CreateWindow(windowConfig)
pcall(function()
local mainFrame = Window.UIElements and Window.UIElements.Main
if not mainFrame then
return
end
local oldStroke = mainFrame:FindFirstChild("RainbowStroke")
if oldStroke then
oldStroke:Destroy()
end
if not mainFrame:FindFirstChildOfClass("UICorner") then
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 16)
corner.Parent = mainFrame
end
local stroke = Instance.new("UIStroke")
stroke.Name = "RainbowStroke"
stroke.Thickness = 1.5
stroke.Transparency = 0.15
stroke.Color = Color3.new(1, 1, 1)
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.LineJoinMode = Enum.LineJoinMode.Round
stroke.Parent = mainFrame
local gradient = Instance.new("UIGradient")
gradient.Name = "GlowEffect"
gradient.Color = ColorSequence.new({
ColorSequenceKeypoint.new(0, Color3.fromHex("2E3440")),
ColorSequenceKeypoint.new(0.3, Color3.fromHex("434C5E")),
ColorSequenceKeypoint.new(0.6, Color3.fromHex("81A1C1")),
ColorSequenceKeypoint.new(1, Color3.fromHex("88C0D0")),
})
gradient.Rotation = 0
gradient.Parent = stroke
local outer = Instance.new("UIStroke")
outer.Name = "OuterGlow"
outer.Thickness = 8
outer.Transparency = 0.85
outer.Color = Color3.fromHex("88C0D0")
outer.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
outer.Parent = mainFrame
RunService.Heartbeat:Connect(function()
if stroke.Parent == nil then
return
end
gradient.Rotation = (tick() * 50) % 360
end)
end)
local Tab = Window:Tab({ Title = "主要", Icon = "house" })
local Sec = Tab:Section({ Title = "自动刷核心" })
local syncing = false
local toggle = Tab:Toggle({
Title = "自动刷核心",
Desc = "控制自动跑图与开箱",
Value = cfg.core and true or false,
Callback = function(v)
if syncing then
return
end
if toggleHandler then
toggleHandler(v == true)
end
end,
})
local function applyToggle(v)
if not toggle then
return
end
syncing = true
pcall(function()
toggle:SetValue(v)
end)
syncing = false
end
local statusPara = Tab:Paragraph({ Title = "运行状态", Desc = "已关闭" })

task.delay(0.6, function()
	pcall(function()
		Window:Close()
	end)
end)
local statusState = "已关闭"
statusText = setmetatable({}, {
__index = function(t, k)
if k == "Text" then
return statusState
end
end,
__newindex = function(t, k, v)
if k == "Text" then
statusState = v
pcall(function()
statusPara:SetDesc(tostring(v))
end)
end
end,
})
local progressState = "已前往0.0%路程"
progressText = setmetatable({}, {
__index = function(t, k)
if k == "Text" then
return progressState
end
if k == "Visible" then
return false
end
end,
__newindex = function(t, k, v)
if k == "Text" then
progressState = v
elseif k == "Visible" then
progressVisible = v == true
end
end,
})
local mainEvent = Instance.new("BindableEvent")
local mainState = {
Text = cfg.core and "刷核心:开" or "刷核心:关",
BackgroundColor3 = cfg.core and C.bad or C.good,
}
local mainBtn = setmetatable({ Activated = mainEvent.Event }, {
__index = mainState,
__newindex = function(t, k, v)
mainState[k] = v
if k == "Text" then
applyToggle(tostring(v):find("开") ~= nil)
end
end,
})
local closeEvent = Instance.new("BindableEvent")
local closeBtn = { Activated = closeEvent.Event }
local guiEvent = Instance.new("BindableEvent")
local gui = setmetatable({ Destroying = guiEvent.Event }, {
__index = {
Destroy = function(self)
pcall(function()
Window:Destroy()
end)
guiEvent:Fire()
end,
},
})
local function setStatus(t)
if endTextLock then
return
end
if os.clock() < lobbyLockUntil then
return
end
if statusState ~= t then
statusText.Text = t
end
lastStatusText = t
end
return {
gui = gui,
mainBtn = mainBtn,
closeBtn = closeBtn,
C = C,
setStatus = setStatus,
lockEnd = function()
endTextLock = true
end,
}
end)()
local gui = ui and ui.gui
local mainBtn = ui and ui.mainBtn
local closeBtn = ui and ui.closeBtn
local setStatus = ui and ui.setStatus
local lockEndText = ui and ui.lockEnd
local C = ui and ui.C
if not gui then
	return
end

local hrp = nil
local hum = nil

local function bindCharacter(char)
	hrp = nil
	hum = nil
	task.spawn(function()
		hrp = char:WaitForChild("HumanoidRootPart", 5)
		hum = char:WaitForChild("Humanoid")
		hum.Died:Connect(function()
			hrp = nil
			hum = nil
			currentPoint = nil
			lockedPos = nil
			moveActive = false
			lastUsedChestId = nil
			saveOriginCFrame = nil
		end)
	end)
end

LP.CharacterAdded:Connect(function(ch)
	if not teleporting then
		workspace.Gravity = defaultGravity
	end
	bindCharacter(ch)
end)
if LP.Character then bindCharacter(LP.Character) end

local function setNoclip(state)
	local char = LP.Character
	if not char then return end
	for _, v in ipairs(char:GetDescendants()) do
		if v:IsA("BasePart") then
			v.CanCollide = not state
		end
	end
end

local function killCharacter()
	moveActive = false
	chestBusy = false
	teleporting = true
	lastTeleportAt = os.clock()
	pcall(function()
		endTextLock = true
		statusText.Text = string.format("正在返回大厅，本次已收获%d个水晶", frag.relic)
	end)
	task.spawn(function()
		while not dead do
			moveActive = false
			teleporting = true
			lastTeleportAt = os.clock()
			pcall(function()
				statusText.Text = string.format("正在返回大厅，本次已收获%d个水晶", frag.relic)
			end)
			task.wait(0.1)
		end
	end)
	if scanConn then
		scanConn:Disconnect()
		scanConn = nil
	end
	if noclipConn then
		noclipConn:Disconnect()
		noclipConn = nil
		setNoclip(false)
	end
	workspace.Gravity = defaultGravity
	pcall(function()
		statusText.Text = "返回大厅"
	end)
	pcall(function()
		local args = {
			[1] = {}
		}
		game:GetService("ReplicatedStorage").Packages._Index["sleitnick_knit@1.4.6"].knit.Services.PlayerService.RF.SaveGear:InvokeServer(unpack(args))
	end)

end

local function isPlayerChunk(o)
	for _, plr in ipairs(Players:GetPlayers()) do
		local ch = plr.Character
		if ch then
			if o == ch then return true end
			if o:IsDescendantOf(ch) then return true end
		end
	end
	return false
end

local fixHeightLocked = false

local function findTrackPart()
	local best = nil
	for _, q in ipairs(workspace:GetDescendants()) do
		if q:IsA("BasePart") and q.Name:find("Track", 1, true) then
			local len = q.Size.X > q.Size.Z and q.Size.X or q.Size.Z
			if len >= 100 then
				if not best or len > (best.Size.X > best.Size.Z and best.Size.X or best.Size.Z) then
					best = q
				end
			end
		end
	end
	return best
end

local function startMoveTask()
	if not hrp or not hum then return end
	if not fixHeightLocked then
		local tr = findTrackPart()
		if tr then
			FIX_START_Y = tr.Position.Y - (tr.Size.Y * 0.5 + 3) * 1.78 + 1
			fixHeightLocked = true
		end
	end
	startPos = hrp.Position
	moveActive = true
	statusText.Text = "正在寻找地下城和宝箱"
	hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
	hrp.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	local originalGravity = defaultGravity
	workspace.Gravity = 0

	local lastNoclip = 0
	noclipConn = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - lastNoclip < 0.15 then return end
		lastNoclip = now
		setNoclip(true)
		if hrp and scriptRunning and not teleporting and not chestBusy and srvMode() == 2 then
			local p = hrp.Position
			if math.abs(p.Y - FIX_START_Y) > 0.1 then
				pcall(function()
					hrp.CFrame = CFrame.new(Vector3.new(p.X, FIX_START_Y, p.Z))
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end)
			end
		end
	end)

	local dir = Vector3.new(1, 0, 0)
	local base = Vector3.new(hrp.Position.X, FIX_START_Y, LOCK_Z)
	hrp.CFrame = CFrame.lookAt(base, base + dir)

	local stepFast = MOVE_CHUNK
	local bestCF = hrp.CFrame
	local lastX = hrp.Position.X
	local lastMove = os.clock()
	local nextAheadCheck = 0
	while moveActive and not chestBusy and hrp and scriptRunning do
		if teleporting then
			task.wait(0.05)
			continue
		end
		local rvPre = nil
		pcall(function()
			local refXZ = Vector3.new(hrp.Position.X, FIX_START_Y, LOCK_Z)
			for _, o in ipairs(workspace:GetDescendants()) do
				if rvPre == nil and o.Name == "RelicVisual" and not frag.relicSeen[o] then
					local okR, rp0 = pcall(function()
						return o:IsA("BasePart") and o.Position or o:GetPivot().Position
					end)
					if okR and rp0 and (rp0 - refXZ).Magnitude < 278 then
						rvPre = o
					end
				end
			end
		end)
		if rvPre then
			frag.relicSeen[rvPre] = true
			frag.relic = frag.relic + 1
			moveActive = false
			chestBusy = true
			teleporting = true
			statusText.Text = "检测到水晶，优先传送"
			for kk = 1, 8 do
				local okR2, rp2 = pcall(function()
					return rvPre:IsA("BasePart") and rvPre.Position or rvPre:GetPivot().Position
				end)
				if okR2 and rp2 then
					pcall(function()
						hrp.CFrame = CFrame.new(Vector3.new(rp2.X + 0.78, rp2.Y + 1.78, rp2.Z))
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.AssemblyAngularVelocity = Vector3.zero
					end)
				end
				task.wait(0.078)
				if rvPre.Parent == nil then break end
			end
			teleporting = false
			chestBusy = false
			moveActive = true
			pcall(function()
				hrp.CFrame = CFrame.new(Vector3.new(hrp.Position.X, FIX_START_Y, LOCK_Z))
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end)
			continue
		end

		local baseXZ = Vector3.new(hrp.Position.X, FIX_START_Y, LOCK_Z)

		setStatus("正在寻找地下城和宝箱")
		local okScan, room, tc, gc = pcall(scanChests)
		if not okScan then
			room, tc, gc = nil, nil, nil
		end
		if tc and room then
			moveActive = false
			pcall(function()
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end)
			treasureDone[room] = true
			treasureChestDone[tc] = true
			teleportToChest(tc)
			break
		elseif gc then
			moveActive = false
			pcall(function()
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end)
			teleportToChest(gc)
			break
		end

		local dig = findDigPrompt(baseXZ, dir)
		if dig then
			teleportToDig(dig)
			break
		end

		local stepLen = stepFast
		local flatNext = Vector3.new(baseXZ.X + stepLen, FIX_START_Y, LOCK_Z)
		hrp.CFrame = CFrame.lookAt(flatNext, flatNext + dir)

		if flatNext.X > lastX + 5 then
			lastX = flatNext.X
			lastMove = os.clock()
			bestCF = CFrame.lookAt(flatNext, flatNext + dir)
			farCF = bestCF
		end

		if hrp.Position.X >= TARGET_X then
			workspace.Gravity = 0
			moveActive = false
			pcall(function()
				hrp.CFrame = CFrame.new(Vector3.new(TARGET_X + 7.891, FIX_START_Y, LOCK_Z))
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end)
			local endCh = LP.Character
			local endRoot = endCh and endCh:FindFirstChild("HumanoidRootPart")
			if not endRoot then
				break
			end
			lockEndText()
			statusText.Text = "到达终点，正在自杀返回至大厅"
			killCharacter()
			break
		end

		local hit = nil
		local gatePos = nil
		local best = math.huge
		for _, obj in ipairs(workspace:GetDescendants()) do
			if not gateSaved[obj] and (obj:IsA("BasePart") or obj:IsA("Model")) then
				if isPathName(obj.Name) or (obj.Parent and isPathName(obj.Parent.Name)) then
					local okPos, pos = pcall(function()
						return obj:IsA("BasePart") and obj.Position or obj:GetPivot().Position
					end)
					if okPos and pos then
						local rel = pos - hrp.Position
						local d = rel.Magnitude
						d = rel.Magnitude
						if d < best then
							best = d
							hit = obj
							gatePos = pos
						end
					end
				end
			end
		end

		if hit and os.clock() >= gateCooldownUntil then
			local pct = 0
			if hrp then
				pct = hrp.Position.X / TARGET_X * 100
			end
			if pct < 8 then
				gateSaved[hit] = true
				statusText.Text = "小于8%路程地下城无未锁定宝箱，选择无视"
			else
				gateCooldownUntil = os.clock() + 1.5
				local rightDir = dir:Cross(Vector3.new(0, 1, 0))
				local side = (gatePos - hrp.Position):Dot(rightDir)
				local sideDir = side > 0 and rightDir or -rightDir
				chestBusy = true
				statusText.Text = "已找到地下城，正在寻找宝箱"
				local gotChest = nil
				local seq = {}
				for i, dist in ipairs(GATE_STEPS) do
					table.insert(seq, { dist, 0 })
					if i == 2 then
						table.insert(seq, { dist, 278 })
						table.insert(seq, { dist, -278 })
					end
				end
				for _, item in ipairs(seq) do
					local dist, ahead = item[1], item[2]
					local p = gatePos + sideDir * dist + dir * ahead
					local np = Vector3.new(p.X, FIX_START_Y, p.Z)
					pcall(function()
						hrp.CFrame = CFrame.lookAt(np, np + dir)
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.AssemblyAngularVelocity = Vector3.zero
					end)
					task.wait(GATE_STEP_GAP)
					local _, _, nearChest = scanChests()
					gotChest = nearChest
					if gotChest then
						if countChestsNear(gatePos, 900) >= 2 then
							break
						end
					elseif tierLoadedNear(np, hit) then
						break
					end
				end
				if gotChest then
					local keepMove = moveActive
					teleportToChest(gotChest)
					if keepMove and scriptRunning then
						moveActive = true
						chestBusy = false
						teleporting = false
						if hrp then
							pcall(function()
								local cp = hrp.Position
								hrp.CFrame = CFrame.new(Vector3.new(cp.X, FIX_START_Y, LOCK_Z))
								hrp.AssemblyLinearVelocity = Vector3.zero
								hrp.AssemblyAngularVelocity = Vector3.zero
							end)
						end
					end
				end
				gateSaved[hit] = true
				chestBusy = false
				setStatus("正在寻找地下城和宝箱")
				if not moveActive then
					break
				end
			end
		end

		task.wait(MOVE_CHUNK_WAIT)
	end

	workspace.Gravity = originalGravity
	if noclipConn then
		noclipConn:Disconnect()
		noclipConn = nil
		setNoclip(false)
	end
	moveActive = false
	chestBusy = false
	saveOriginCFrame = nil
	teleporting = false
end

local loopBeat = 0

local VIM = nil
pcall(function()
	VIM = game:GetService("VirtualInputManager")
end)

local uiClickAt = 0
local clickedUi = {}

local function uiReallyVisible(g)
	if g:IsA("GuiObject") then
		if not g.Visible then return false end
		if g.AbsoluteSize.X < 4 or g.AbsoluteSize.Y < 4 then return false end
		if g.AbsolutePosition.X < -40 or g.AbsolutePosition.Y < -40 then return false end
		if g.TextTransparency and g.TextTransparency >= 1 then return false end
	end
	local o = g.Parent
	while o and o ~= game do
		if o:IsA("GuiObject") then
			if not o.Visible then return false end
			if o.AbsoluteSize.X < 4 or o.AbsoluteSize.Y < 4 then return false end
		elseif o:IsA("ScreenGui") then
			if not o.Enabled then return false end
		end
		o = o.Parent
	end
	return true
end

local function uiHasText(g)
	return (g:IsA("TextLabel") or g:IsA("TextButton")) and g.Text ~= "" and uiReallyVisible(g)
end

local function uiClick(x, y)
	if not VIM then return false end
	local px = math.floor(x)
	local py = math.floor(y) + 46
	local ok = pcall(function()
		VIM:SendMouseButtonEvent(px, py, 0, true, game, 1)
	end)
	if not ok then return false end
	task.wait(0.04)
	pcall(function()
		VIM:SendMouseButtonEvent(px, py, 0, false, game, 1)
	end)
	return true
end

local FIX_W, FIX_H = 800, 360

local function tapFix(px, py)
	local vp = camera.ViewportSize
	return uiClick(px / FIX_W * vp.X, py / FIX_H * vp.Y)
end

local function tapRawAbs(px, py)
	if not VIM then return false end
	local x = math.floor(px)
	local y = math.floor(py)
	local ok = pcall(function()
		VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
	end)
	if not ok then return false end
	task.wait(0.04)
	pcall(function()
		VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
	end)
	return true
end

local function uiRoots()
	local roots = {}
	local pg = LP:FindFirstChild("PlayerGui")
	if pg then table.insert(roots, pg) end
	if hui then table.insert(roots, hui) end
	if CoreGui then table.insert(roots, CoreGui) end
	return roots
end

local uiIdxTime = 0
local uiIdxList = nil

local function uiIndex()
	if uiIdxList and os.clock() - uiIdxTime < 0.36 then
		return uiIdxList
	end
	uiIdxTime = os.clock()
	local list = {}
	for _, root in ipairs(uiRoots()) do
		pcall(function()
			for _, g in ipairs(root:GetDescendants()) do
				if g:IsA("TextLabel") or g:IsA("TextButton") then
					local t = g.Text
					if t and t ~= "" and uiReallyVisible(g) then
						list[#list + 1] = { obj = g, text = t }
					end
				end
			end
		end)
	end
	uiIdxList = list
	return list
end

local function findUiByText(keys)
	for _, e in ipairs(uiIndex()) do
		for _, k in ipairs(keys) do
			if string.find(e.text, k, 1, true) then
				return e.obj
			end
		end
	end
	return nil
end

local function findUiByTextEq(keys)
	for _, e in ipairs(uiIndex()) do
		local t = string.match(e.text, "^%s*(.-)%s*$") or e.text
		for _, k in ipairs(keys) do
			if t == k then
				return e.obj
			end
		end
	end
	return nil
end

local function clickLobbyRed()
	local btn = findUiByText({ "失去装备", "Lose Gear" })
	if btn then
		local p = btn.AbsolutePosition + btn.AbsoluteSize * 0.5
		return uiClick(p.X, p.Y)
	end
	local lobby = findUiByTextEq({ "返回大厅", "Return to Lobby" })
	if lobby then
		local p = lobby.AbsolutePosition + lobby.AbsoluteSize * 0.5
		return uiClick(p.X, p.Y)
	end
	return tapFix(509, 164)
end

local function guardLobbyUi()
	if os.clock() < lobbyLockUntil then return end
	if os.clock() - uiClickAt < 0.6 then return end
	local dlg = findUiByText({ "返回大厅？", "Return to Lobby?", "是否返回大厅", "失去装备", "Lose Gear" })
	if not dlg then
		dlg = findUiByTextEq({ "返回大厅", "Return to Lobby" })
	end
	if dlg and not (clickedUi[dlg] and os.clock() < clickedUi[dlg]) then
		lobbyLockUntil = os.clock() + 1.78
		statusText.Text = "正在返回大厅"
		clickedUi[dlg] = os.clock() + 2
		uiClickAt = os.clock()
		tapRawAbs(603, 72)
		clickLobbyRed()
		return true
	end
	return false
end

lobbyGuardRef = guardLobbyUi

task.spawn(function()
	while not dead do
		task.wait(0.1)
		if scriptRunning then
			pcall(function()
				guardLobbyUi()
			end)
		end
	end
end)

local function findUiByTextAll(keys)
	for _, e in ipairs(uiIndex()) do
		for _, k in ipairs(keys) do
			if string.find(e.text, k, 1, true) then
				return e.obj
			end
		end
	end
	return nil
end

local function clickEndSession()
	local btn = findUiByTextAll({ "结束会话", "End Session" })
	if btn then
		local p = btn.AbsolutePosition + btn.AbsoluteSize * 0.5
		return uiClick(p.X, p.Y)
	end
	return tapFix(282, 220)
end

local function guardDisconnectUi()
	if os.clock() - uiClickAt < 0.6 then return false end
	local dlg = findUiByTextAll({ "你断开连接了", "You Disconnected", "等等！你确定吗", "Wait! Are you sure", "传送到上一局游戏", "teleport to your last game" })
	if dlg and not (clickedUi[dlg] and os.clock() < clickedUi[dlg]) then
		clickedUi[dlg] = os.clock() + 2
		uiClickAt = os.clock()
		clickEndSession()
		statusText.Text = "正在取消重新连接"
		return true
	end
	return false
end

local function hasDisconnectedText()
	for _, root in ipairs(uiRoots()) do
		local ok, found = pcall(function()
			for _, g in ipairs(root:GetDescendants()) do
				if g:IsA("TextLabel") or g:IsA("TextButton") then
					local t = g.Text
					if t and t ~= "" then
						if string.find(t, "你断开连接了", 1, true) or string.find(t, "You Disconnected", 1, true) then
							return true
						end
					end
				end
			end
			return false
		end)
		if ok and found then
			return true
		end
	end
	return false
end

local disconnectRecheckStarted = false

local function startDisconnectRecheck()
	if disconnectRecheckStarted then return end
	disconnectRecheckStarted = true
	task.spawn(function()
		while not dead do
			task.wait(0.3)
			if srvMode() ~= 1 then
				continue
			end
			if not hasDisconnectedText() then
				continue
			end
			local t0 = os.clock()
			while os.clock() - t0 < 8 do
				task.wait(0.1)
				if not hasDisconnectedText() then break end
			end
			if hasDisconnectedText() then continue end
			if scriptRunning and not dead then
				statusText.Text = "方案一：断线文本已消失，重新调用远程"
				runRemoteOnce()
			end
		end
	end)
end

local skipClickAt = 0

local function clickSkipCutscene()
	local btn = findUiByText({ "Skip Cutscene", "跳过过场动画", "跳过动画", "跳过过场", "跳过剧情" })
	if btn then
		local p = btn.AbsolutePosition + btn.AbsoluteSize * 0.5
		return uiClick(p.X, p.Y)
	end
	return tapFix(669, 332)
end

local function guardSkipCutscene()
	if os.clock() - skipClickAt < 0.6 then return false end
	local btn = findUiByText({ "Skip Cutscene", "跳过过场动画", "跳过动画", "跳过过场", "跳过剧情" })
	if btn and not (clickedUi[btn] and os.clock() < clickedUi[btn]) then
		clickedUi[btn] = os.clock() + 2
		skipClickAt = os.clock()
		clickSkipCutscene()
		return true
	end
	return false
end

local teleportFailAt = 0
local rejoinGuardStarted = false

local function hasTeleportFailText()
	return findUiByTextAll({ "Teleport failed", "You stayed in this server" }) ~= nil
end

local function teleportOnce(targetId, label)
	local ts = game:GetService("TeleportService")
	local ok, err = pcall(function()
		ts:Teleport(targetId, LP)
	end)
	if ok then
		statusText.Text = label
		return true
	end
	local e = tostring(err)
	if string.find(e, "restricted place", 1, true) or string.find(e, "Verify Teleport", 1, true) then
		statusText.Text = "被Roblox拦截：请关闭Verify Teleports"
		return false
	end
	statusText.Text = "切换失败：" .. e
	return false
end

local function switchServerNow()
	if os.clock() - teleportFailAt < 1.5 then return end
	teleportFailAt = os.clock()
	task.spawn(function()
		local job0 = game.JobId
		local place0 = game.PlaceId
		local ts = game:GetService("TeleportService")
		statusText.Text = "正在重连当前服务器"
		task.spawn(function()
			while not dead do
				if game.JobId ~= job0 or game.PlaceId ~= place0 then break end
				pcall(function()
					ts:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP)
				end)
				task.wait(0)
			end
		end)
		task.wait(0.178)
		if dead or game.JobId ~= job0 or game.PlaceId ~= place0 then return end
		teleportOnce(TARGET_PLACE_ID, "正在尝试切换至钻探至地球")
		task.wait(3.8)
		if dead or game.JobId ~= job0 or game.PlaceId ~= place0 then return end
		while not dead do
			statusText.Text = "正在重连当前服务器"
			pcall(function()
				ts:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP)
			end)
			task.wait(2)
			if game.JobId ~= job0 or game.PlaceId ~= place0 then return end
		end
	end)
end

local function startRejoinGuard()
	if rejoinGuardStarted then return end
	rejoinGuardStarted = true
	task.spawn(function()
		local hadRoot = false
		local rootLostAt = 0
		while not dead do
			task.wait(0.38)
			local ch = LP.Character
			local root = ch and ch:FindFirstChild("HumanoidRootPart")
			if root then
				hadRoot = true
				rootLostAt = 0
			elseif hadRoot then
				if rootLostAt == 0 then
					rootLostAt = os.clock()
				end
				if os.clock() - rootLostAt >= 6 then
					rootLostAt = os.clock()
					statusText.Text = "角色丢失，先切指定服"
					switchServerNow()
				end
			end
			if hasTeleportFailText() then
				statusText.Text = "检测到传送失败文本，先切指定服"
				switchServerNow()
			end
		end
	end)
	task.spawn(function()
		local cgS = nil
		pcall(function()
			cgS = game:GetService("CoreGui")
		end)
		repeat task.wait() until cgS and cgS:FindFirstChild("RobloxPromptGui")
		local overlay = nil
		pcall(function()
			overlay = cgS.RobloxPromptGui:FindFirstChild("promptOverlay")
		end)
		if not overlay then return end
		local vimR = game:GetService("VirtualInputManager")
		overlay.ChildAdded:Connect(function(child)
			if child.Name == "ErrorPrompt" then
				while not dead do
					pcall(function()
						vimR:SendMouseButtonEvent(478, 250, 0, true, game, 1)
						vimR:SendMouseButtonEvent(478, 250, 0, false, game, 1)
					end)
					task.wait(0)
				end
			end
		end)
	end)
end

local purchaseClickAt = 0

local function guardPurchasePrompt()
	if os.clock() - purchaseClickAt < 2 then return false end
	local hit = findUiByTextAll({ "Would you like to buy", "你想购买", "购买此", "Purchase", "Buy it now", "立即购买" })
	if hit then
		purchaseClickAt = os.clock()
		return true
	end
	return false
end

local function startPurchaseGuard()
	task.spawn(function()
		while not dead do
			task.wait(0.4)
			guardPurchasePrompt()
		end
	end)
end

local function mainLoop()
	runLoop = task.spawn(function()
		while not dead do
			loopBeat = os.clock()
			if not scriptRunning then
				task.wait(0.1)
				continue
			end
			if teleporting then
				task.wait(0.05)
				continue
			end
			if srvMode() == 1 then
				guardDisconnectUi()
				if hrp then
					if hrp.Position.Z >= Z_LIMIT then
						if os.clock() >= nextTouchSearch then
							nextTouchSearch = os.clock() + 1
							local hasLeave = findUiByText({ "离开队伍", "Leave Party", "Leave Team", "Leave Squad" })
							if hasLeave then
								setStatus("正在开始游戏")
							end
							local curModel = currentTouchModel()
							local model, cachedTouch = nil, nil
							if curModel and not hasLeave then
								model, cachedTouch = findTouchModelExcept(hrp.Position, curModel)
							elseif not curModel then
								model, cachedTouch = findTouchModel(hrp.Position, hasLeave and 1 or 2)
							end
							if model then
								local base = (cachedTouch and cachedTouch.Position) or model:GetPivot().Position
								local p = base - Vector3.new(0, 3, 0)
								pcall(function()
									hrp.CFrame = CFrame.new(p)
									hrp.AssemblyLinearVelocity = Vector3.zero
									hrp.AssemblyAngularVelocity = Vector3.zero
								end)
								lockedPos = p
								startZoneCallLoop()
							end
						end
					end
				end
				task.wait(0.078)
			elseif srvMode() == 2 then
				guardSkipCutscene()
				guardLobbyUi()
				if teleporting and os.clock() - lastTeleportAt > 8 then
					teleporting = false
					chestBusy = false
				end
				if not moveActive and not chestBusy and not teleporting then
					startMoveTask()
				end
				task.wait(0.1)
			else
				task.wait(0.2)
			end
		end
	end)
end

local function startChestScan()
	scanConn = RunService.Heartbeat:Connect(function()
		if dead or not scriptRunning or teleporting or chestBusy then return end
		if srvMode() ~= 2 then return end
		local now = os.clock()
		if now - lastCheck < CHECK_INTERVAL then return end
		lastCheck = now
		local okScan, room, tc, gc = pcall(scanChests)
		if not okScan then return end
		if tc then
			moveActive = false
			pcall(function()
				if hrp then
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end
			end)
			treasureDone[room] = true
			treasureChestDone[tc] = true
			teleportToChest(tc)
		elseif gc then
			moveActive = false
			pcall(function()
				if hrp then
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end
			end)
			teleportToChest(gc)
		end
	end)
end

local function rollbackToArchive()
	local target = farCF or archiveCF
	if not target then return end
	local char = LP.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	pcall(function()
		root.CFrame = target
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end)
end

local watchConn = nil

local function startWatchdog()
	if watchConn then
		watchConn:Disconnect()
		watchConn = nil
	end
	watchConn = RunService.Heartbeat:Connect(function()
		if not scriptRunning or dead then return end
		pcall(function()
			local chS = LP.Character
			local humS = chS and chS:FindFirstChildOfClass("Humanoid")
			if humS and humS.Sit then
				humS.Sit = false
				humS.Jump = true
			end
		end)
		pcall(function()
			local chP = LP.Character
			local rp = chP and chP:FindFirstChild("HumanoidRootPart")
			if rp and not teleporting then
				local cx = rp.Position.X
				local base = farCF or archiveCF
				if not base or cx > base.Position.X + 0.1 then
					farCF = rp.CFrame
				end
			end
		end)
		if loopBeat > 0 and os.clock() - loopBeat > 3 then
			loopBeat = os.clock()
			mainLoop()
			startChestScan()
		end
	end)
end

local function enableMain()
	scriptRunning = true
	currentPoint = nil
	lockedPos = nil
	moveActive = false
	lastUsedChestId = nil
	saveOriginCFrame = nil
	local char0 = LP.Character
	local root0 = char0 and char0:FindFirstChild("HumanoidRootPart")
	if not archiveCF and root0 then
		archiveCF = root0.CFrame
	end
	if srvMode() ~= 1 then
		rollbackToArchive()
	end
	mainBtn.Text = "刷核心:开"
	mainBtn.BackgroundColor3 = C.bad
	cfg.core = true
	cfgSave()
	statusText.Text = "已开启"
	mainLoop()
	startChestScan()
	startWatchdog()
	startRejoinGuard()
	startDisconnectRecheck()
	startPurchaseGuard()
end

local function disableMain()
	scriptRunning = false
	currentPoint = nil
	lockedPos = nil
	moveActive = false
	teleporting = false
	lastUsedChestId = nil
	saveOriginCFrame = nil
	runLoop = nil
	if scanConn then
		scanConn:Disconnect()
		scanConn = nil
	end
	if noclipConn then
		noclipConn:Disconnect()
		noclipConn = nil
		setNoclip(false)
	end
	loopBeat = 0
	if watchConn then
		watchConn:Disconnect()
		watchConn = nil
	end
	workspace.Gravity = defaultGravity > 1 and defaultGravity or 196.2
	if hrp then
		pcall(function()
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end)
		local char = LP.Character
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = char and { char } or {}
		local rayUp = workspace:Raycast(hrp.Position + Vector3.new(0, 0, 0), Vector3.new(0, 600, 0), params)
		local rayDown = nil
		if not rayUp then
			rayDown = workspace:Raycast(hrp.Position, Vector3.new(0, -600, 0), params)
		end
		if rayUp then
			pcall(function()
				hrp.CFrame = CFrame.new(rayUp.Position + Vector3.new(0, 3, 0))
			end)
		elseif rayDown then
			pcall(function()
				hrp.CFrame = CFrame.new(rayDown.Position + Vector3.new(0, 3, 0))
			end)
		end
		if hum then
			pcall(function()
				hum:ChangeState(Enum.HumanoidStateType.GettingUp)
			end)
		end
	end
	if srvMode() ~= 1 then
		rollbackToArchive()
	end
	mainBtn.Text = "刷核心:关"
	mainBtn.BackgroundColor3 = C.good
	cfg.core = false
	cfgSave()
	statusText.Text = "已关闭"
end

toggleHandler = function(v)
	if v then
		if not scriptRunning then
			enableMain()
		end
	elseif scriptRunning then
		disableMain()
	end
end

mainBtn.Activated:Connect(function()
	if scriptRunning then
		disableMain()
	else
		enableMain()
	end
end)


closeBtn.Activated:Connect(function()
	dead = true
	disableMain()
	pcall(function() gui:Destroy() end)
end)

gui.Destroying:Connect(function()
	dead = true
	disableMain()
end)

task.spawn(function()
	local lastPctText = ""
	while not dead do
		task.wait(0.1)
		if progressText then
			if srvMode() == 2 then
				if not progressText.Visible then
					progressText.Visible = true
				end
				local x = 0
				if hrp then
					x = hrp.Position.X
				end
				local pct = x / TARGET_X * 100
				if pct < 0 then pct = 0 end
				if pct > 100 then pct = 100 end
				local s = string.format("已前往%.1f%%路程", pct)
				if s ~= lastPctText then
					lastPctText = s
					progressText.Text = s
				end
			elseif progressText.Visible then
				progressText.Visible = false
			end
		end
	end
end)

task.spawn(function()
	local waitStart = os.clock()
	while not dead do
		task.wait(0.5)
		local ch = LP.Character
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		local humanoid = ch and ch:FindFirstChildOfClass("Humanoid")
		if root and humanoid then
			break
		end
		if os.clock() - waitStart >= 20 then
			statusText.Text = "角色模型未加载，切到同游戏服务器"
			switchServerNow()
			task.wait(6)
			waitStart = os.clock()
		end
	end
end)

task.spawn(function()
	if cfg.core then
		if not scriptRunning then
			enableMain()
		end
	else
		statusText.Text = "已关闭"
	end
end)
