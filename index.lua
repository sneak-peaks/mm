local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then return end

if type(_G.__RAULS_1STABLE_CLEANUP) == "function" then
	pcall(_G.__RAULS_1STABLE_CLEANUP)
end
if type(_G.__MM2_XMAS_CLEANUP) == "function" then
	pcall(_G.__MM2_XMAS_CLEANUP)
end

local _version = "1.6.66"
local okUI, WindUI = pcall(function()
	local src = game:HttpGet("https://github.com/Footagesus/WindUI/releases/download/" .. _version .. "/main.lua")
	if type(src) ~= "string" or #src == 0 then
		error("WindUI: resposta vazia")
	end
	local fn = loadstring(src)
	if type(fn) ~= "function" then
		error("WindUI: loadstring falhou")
	end
	local ui = fn()
	if not ui then
		error("WindUI: retorno nulo")
	end
	return ui
end)
if not okUI or not WindUI then
	warn("[RAUⱢS] Falha ao carregar WindUI: " .. tostring(WindUI))
	return
end

local SCRIPT_NAME = "RAUⱢS"
local SCRIPT_VERSION = "1stable"
local EXP_RAW_URL = "https://raw.githubusercontent.com/sneak-peaks/mm/refs/heads/main/experimental.lua"

local VERSION_HISTORY = {
	{ ver = "1stable", tag = "LinearVelocity + AlignPosition 25 st/s", notes = "Loader endurecido, cleanup de CharConns/ContainerConns, restauração completa de Lighting, poda de MapMemory e telemetria de erro/alvo." },
	{ ver = "0.4experimental", tag = "Constraints Base", notes = "Ramo paralelo de referência (AlignPosition/MaxVelocity no experimental.lua; cleanup _G.__MM2_XMAS_CLEANUP)." },
	{ ver = "0.3stable", tag = "Legado CFrame", notes = "Versão anterior com avanço direto por CFrame." },
}

local State = {
	Running = false,
	Profile = "Agressivo",
	Speed = 25.0,
	TPRadius = 12.0,
	MaxTPChain = 6,
	ClusterRadius = 12.0,
	InterceptEnabled = true,
	Subterranean = false,
	SubDepth = 3.8,
	FloorDeltaY = 12.0,
	FPSFloor = 24,
	FPSCurrent = 60,
	FrameBudgetSec = 0.003,
	StreakFail = 0,
	RollbackUntil = 0,
	Phase = "Abertura",
	Bottleneck = "OK",
	MapSignature = "NONE",
	LastTargetId = nil,
	PingPongCount = 0,
	ExpectedPos = nil,
	ExpectedCoin = nil,
	ExpectedAt = 0,
	ReachedExpected = false,
	TexturesCleared = false,
	OrigLighting = nil,
	OrigParts = {},
	OrigHipHeight = nil,
	CoinContainer = nil,
	ContainerConns = {},
	CharConns = {},
	CoinSet = {},
	PendingEvents = {},
	Cooldowns = {},
	SpatialQuarantine = {},
	HeatMap = {},
	MapMemory = {},
	RivalTracker = {},
	Connections = {},
	Alive = true,
	NoclipApplied = false,
	LastCleanup = 0,
	LastScan = 0,
	LastTelemetry = 0,
	Status = "Parado",
	TargetText = "Nenhum",
	PlanText = "Fila: 0",
	RivalCount = 0,
	LastError = "Nenhum",
	LastSafePos = nil,
	Rig = { anchorPart = nil, att0 = nil, att1 = nil, align = nil, linVel = nil },
}

local function addConn(c)
	if c then table.insert(State.Connections, c) end
	return c
end

local function disconnectList(list)
	if type(list) ~= "table" then return end
	for i = #list, 1, -1 do
		local c = list[i]
		list[i] = nil
		if c then
			pcall(function() c:Disconnect() end)
		end
	end
end

local function clearContainerConns()
	disconnectList(State.ContainerConns)
end

local function clearCharConns()
	disconnectList(State.CharConns)
end

local function safeCall(tag, fn, ...)
	local ok, res = pcall(fn, ...)
	if not ok then
		State.Bottleneck = "ERR:" .. tag
		State.LastError = tostring(tag) .. ": " .. tostring(res)
		return nil
	end
	return res
end

local function getChar() return LocalPlayer.Character end
local function getHRP(c) c = c or getChar(); return c and c:FindFirstChild("HumanoidRootPart") end
local function getHum(c) c = c or getChar(); return c and c:FindFirstChildOfClass("Humanoid") end
local function horizDist(a, b) local dx, dz = a.X - b.X, a.Z - b.Z; return math.sqrt(dx * dx + dz * dz) end

local function cellKey(pos, size)
	local s = size or 16
	return string.format("%d:%d:%d", math.floor(pos.X / s), math.floor(pos.Y / 8), math.floor(pos.Z / s))
end

local function effectiveSpeedCap()
	local base = math.clamp(State.Speed, 15, 25.0)
	if os.clock() < State.RollbackUntil then base = math.min(base, 22.5) end
	if State.StreakFail >= 4 then base = math.min(base, 23.5) end
	return base
end

local function destroyRig()
	local r = State.Rig
	if r.linVel then pcall(function() r.linVel:Destroy() end); r.linVel = nil end
	if r.align then pcall(function() r.align:Destroy() end); r.align = nil end
	if r.att0 then pcall(function() r.att0:Destroy() end); r.att0 = nil end
	if r.att1 then pcall(function() r.att1:Destroy() end); r.att1 = nil end
	if r.anchorPart then pcall(function() r.anchorPart:Destroy() end); r.anchorPart = nil end
end

local function setRigEnabled(enabled)
	local r = State.Rig
	if r.align then pcall(function() r.align.Enabled = enabled end) end
	if r.linVel then pcall(function() r.linVel.Enabled = enabled end) end
end

local function ensureRig(hrp)
	if not hrp or not hrp.Parent then return nil end
	local r = State.Rig
	if r.align and r.align.Parent and r.linVel and r.linVel.Parent and r.att0 and r.att0.Parent == hrp and r.anchorPart and r.anchorPart.Parent then
		return r
	end
	destroyRig()

	local anchorPart = Instance.new("Part")
	anchorPart.Name = "__RAULS_ANCHOR"
	anchorPart.Anchored = true
	anchorPart.CanCollide = false
	anchorPart.CanTouch = false
	anchorPart.CanQuery = false
	anchorPart.Transparency = 1
	anchorPart.Size = Vector3.new(1, 1, 1)
	anchorPart.CFrame = hrp.CFrame
	anchorPart.Parent = workspace

	local att0 = Instance.new("Attachment")
	att0.Name = "__RAULS_ATT0"
	att0.Parent = hrp

	local att1 = Instance.new("Attachment")
	att1.Name = "__RAULS_ATT1"
	att1.Parent = anchorPart

	local align = Instance.new("AlignPosition")
	align.Name = "__RAULS_ALIGN"
	align.Mode = Enum.PositionAlignmentMode.TwoAttachment
	align.Attachment0 = att0
	align.Attachment1 = att1
	align.RigidityEnabled = false
	align.Responsiveness = 70
	align.MaxForce = 1e6
	align.Enabled = false
	align.Parent = hrp

	local linVel = Instance.new("LinearVelocity")
	linVel.Name = "__RAULS_LINVEL"
	linVel.Attachment0 = att0
	linVel.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	linVel.VectorVelocity = Vector3.zero
	linVel.MaxForce = 1e6
	linVel.Enabled = false
	linVel.Parent = hrp

	r.anchorPart, r.att0, r.att1, r.align, r.linVel = anchorPart, att0, att1, align, linVel
	return r
end

local function captureChar(char)
	if not char then return end
	clearCharConns()
	table.clear(State.OrigParts)
	local hum = getHum(char)
	if hum and not State.OrigHipHeight then State.OrigHipHeight = hum.HipHeight end
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then
			State.OrigParts[d] = d.CanCollide
			local conn = d.Destroying:Connect(function()
				State.OrigParts[d] = nil
			end)
			table.insert(State.CharConns, conn)
		end
	end
end

local function setCharacterNoclip(active)
	local char = getChar()
	if not char then return end
	if next(State.OrigParts) == nil then captureChar(char) end

	for part, orig in pairs(State.OrigParts) do
		if part and part.Parent and part:IsA("BasePart") then
			part.CanCollide = active and false or orig
			part.CanTouch = true
		else
			State.OrigParts[part] = nil
		end
	end

	local hum = getHum(char)
	if hum then
		if active then
			-- Noclip suave: manter estado físico controlado sem jogar o boneco em Physics (que pode derrubar).
			-- O movimento é comandado pelo rig (AlignPosition/LinearVelocity) no HRP.
			local st = hum:GetState()
			if st ~= Enum.HumanoidStateType.Running and st ~= Enum.HumanoidStateType.RunningNoPhysics and st ~= Enum.HumanoidStateType.Swimming then
				pcall(function() hum:ChangeState(Enum.HumanoidStateType.RunningNoPhysics) end)
			end
		elseif State.NoclipApplied then
			if State.OrigHipHeight then hum.HipHeight = State.OrigHipHeight end
			pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
		end
	end
	State.NoclipApplied = active
end

local function resetRoundMemory(sig)
	State.MapSignature = sig
	table.clear(State.HeatMap)
	table.clear(State.SpatialQuarantine)
	table.clear(State.Cooldowns)
	table.clear(State.RivalTracker)
	State.StreakFail = 0
	State.RollbackUntil = 0
	State.LastTargetId = nil
	State.PingPongCount = 0
	State.ExpectedPos = nil
	State.ExpectedCoin = nil
	State.ReachedExpected = false
	State.LastSafePos = nil
end

local function recordMapMemory(sig, pos)
	if not sig or sig == "NONE" then return end
	local bucket = State.MapMemory[sig]
	if not bucket then bucket = {}; State.MapMemory[sig] = bucket end
	local k = cellKey(pos, 14)
	local entry = bucket[k] or { pos = pos, weight = 0, last = 0 }
	entry.pos = pos
	entry.weight = math.min(entry.weight + 1, 12)
	entry.last = os.clock()
	bucket[k] = entry
end

local function enqueueCoinEvent(kind, coin)
	if #State.PendingEvents > 512 then table.remove(State.PendingEvents, 1) end
	table.insert(State.PendingEvents, { kind = kind, coin = coin, t = os.clock() })
end

local function bindCoinContainer(container)
	if State.CoinContainer == container then return end
	clearContainerConns()
	State.CoinContainer = container
	table.clear(State.CoinSet)
	if not container then return end

	local mapName = (container.Parent and container.Parent.Name) or "MAP"
	local sig = mapName .. ":" .. container:GetFullName()
	if sig ~= State.MapSignature then resetRoundMemory(sig) end

	for _, child in ipairs(container:GetChildren()) do
		if child.Name == "Coin_Server" then State.CoinSet[child] = true end
	end

	table.insert(State.ContainerConns, container.ChildAdded:Connect(function(child)
		if child.Name == "Coin_Server" then enqueueCoinEvent("add", child) end
	end))
	table.insert(State.ContainerConns, container.ChildRemoved:Connect(function(child)
		if child.Name == "Coin_Server" then enqueueCoinEvent("rem", child) end
	end))
end

local function locateCoinContainer(force)
	if not force and State.CoinContainer and State.CoinContainer.Parent then return State.CoinContainer end
	local now = os.clock()
	if now - State.LastScan < 0.35 and not force then return State.CoinContainer end
	State.LastScan = now

	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj.Name == "CoinContainer" then
			bindCoinContainer(obj)
			return obj
		end
	end
	bindCoinContainer(nil)
	return nil
end

local function getCoinPart(coin)
	if not coin or not coin.Parent or coin.Name ~= "Coin_Server" then return nil end
	local visual = coin:FindFirstChild("CoinVisual")
	local part = visual and (visual:IsA("BasePart") and visual or visual:FindFirstChildWhichIsA("BasePart", true))
		or (coin:IsA("BasePart") and coin or coin:FindFirstChildWhichIsA("BasePart", true))
	if not part then return nil end
	local tr = (visual and visual:IsA("BasePart") and visual.Transparency) or part.Transparency
	if tr >= 0.95 or part.Size.Magnitude <= 0 then return nil end
	return part
end

local function flushPendingEvents()
	local n = #State.PendingEvents
	if n == 0 then return end
	local now = os.clock()
	local limit = math.min(n, 96)
	for i = 1, limit do
		local ev = State.PendingEvents[i]
		local coin = ev.coin
		if ev.kind == "add" and coin and coin.Parent then
			State.CoinSet[coin] = true
			local part = getCoinPart(coin)
			if part then
				local k = cellKey(part.Position, 12)
				local h = State.HeatMap[k] or { pos = part.Position, weight = 0, t = now }
				h.pos = part.Position
				h.weight = math.min(h.weight + 1.5, 20)
				h.t = now
				State.HeatMap[k] = h
				recordMapMemory(State.MapSignature, part.Position)
			end
		elseif ev.kind == "rem" then
			State.CoinSet[coin] = nil
		end
	end
	if limit == n then
		table.clear(State.PendingEvents)
	else
		local rest = table.create(n - limit)
		for i = limit + 1, n do rest[i - limit] = State.PendingEvents[i] end
		State.PendingEvents = rest
	end
end

local function getQuarantinePenalty(pos)
	local now = os.clock()
	local penalty = 0
	local hardBlocked = false
	for k, q in pairs(State.SpatialQuarantine) do
		if now >= q.untilTime then
			State.SpatialQuarantine[k] = nil
		else
			local d = (q.pos - pos).Magnitude
			if d <= 2.5 and q.strikes >= 4 then
				hardBlocked = true
			elseif d <= 5.0 then
				penalty += (q.strikes * 14)
			end
		end
	end
	return penalty, hardBlocked
end

local function quarantineZone(pos, reason)
	local k = cellKey(pos, 4)
	local prev = State.SpatialQuarantine[k]
	local strikes = (prev and prev.strikes or 0) + 1
	local dur = math.min(0.8 * (1.6 ^ math.min(strikes - 1, 4)), 8.0)
	State.SpatialQuarantine[k] = { pos = pos, strikes = strikes, untilTime = os.clock() + dur, reason = reason }
end

local function isCoinValid(coin)
	if not coin or not coin.Parent or coin.Name ~= "Coin_Server" then
		State.CoinSet[coin] = nil
		return nil
	end
	local cd = State.Cooldowns[coin]
	if cd and os.clock() < cd then return nil end
	local part = getCoinPart(coin)
	if not part then return nil end
	local _, hardBlocked = getQuarantinePenalty(part.Position)
	if hardBlocked then return nil end
	return part
end

local function pruneTables()
	local now = os.clock()
	if now - State.LastCleanup < 3.5 then return end
	State.LastCleanup = now
	for coin, exp in pairs(State.Cooldowns) do
		if not coin.Parent or now >= exp then State.Cooldowns[coin] = nil end
	end
	for coin in pairs(State.CoinSet) do
		if not coin or not coin.Parent then State.CoinSet[coin] = nil end
	end
	for k, h in pairs(State.HeatMap) do
		local age = now - h.t
		h.weight = h.weight * math.exp(-age * 0.04)
		if h.weight < 0.25 or age > 90 then State.HeatMap[k] = nil end
	end
	for k, q in pairs(State.SpatialQuarantine) do
		if now >= q.untilTime then State.SpatialQuarantine[k] = nil end
	end
	-- Poda de memória de mapa por idade para evitar crescimento ilimitado entre rounds.
	for sig, bucket in pairs(State.MapMemory) do
		if type(bucket) ~= "table" then
			State.MapMemory[sig] = nil
		else
			local hasAny = false
			for k, entry in pairs(bucket) do
				local last = entry and entry.last or 0
				local age = now - last
				local weight = entry and entry.weight or 0
				if age > 600 or weight <= 0 then
					bucket[k] = nil
				else
					hasAny = true
				end
			end
			if not hasAny then
				State.MapMemory[sig] = nil
			end
		end
	end
end

local function updateRivals()
	local now = os.clock()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and plr.Character then
			local rhrp = plr.Character:FindFirstChild("HumanoidRootPart")
			if rhrp and rhrp:IsA("BasePart") then
				local pos = rhrp.Position
				local prev = State.RivalTracker[plr]
				local vel = Vector3.zero
				if prev then
					local dt = math.max(now - prev.t, 0.02)
					local delta = pos - prev.pos
					if delta.Magnitude < 65 then vel = Vector3.new(delta.X / dt, 0, delta.Z / dt) end
				end
				State.RivalTracker[plr] = { pos = pos, vel = vel, t = now }
				table.insert(list, { plr = plr, hrp = rhrp, pos = pos, vel = vel })
			end
		end
	end
	State.RivalCount = #list
	return list
end

local function getRivalPressure(pos, myETA, rivals)
	if not State.InterceptEnabled then return 0, false end
	local penalty, corridorSteal = 0, false
	for _, r in ipairs(rivals) do
		if math.abs(r.pos.Y - pos.Y) <= State.FloorDeltaY then
			local dist = horizDist(r.pos, pos)
			local speed = r.vel.Magnitude
			local rETA = dist / math.max(speed, 16)
			local toCoin = pos - r.pos
			local dir = toCoin.Magnitude > 0.1 and Vector3.new(toCoin.X, 0, toCoin.Z).Unit or Vector3.zero
			local dot = speed > 2 and r.vel.Unit:Dot(dir) or -1
			if rETA < myETA + 0.15 and dot > 0.55 then
				penalty += (myETA - rETA + 0.2) * 14
				if speed > 22 and dot > 0.8 then corridorSteal = true end
			end
		end
	end
	return penalty, corridorSteal
end

local function planRoute(originPos, rivals)
	local tStart = os.clock()
	local speed = effectiveSpeedCap()
	local candidates, grid = {}, {}

	for coin in pairs(State.CoinSet) do
		if os.clock() - tStart > State.FrameBudgetSec then break end
		local part = isCoinValid(coin)
		if part then
			local item = { coin = coin, part = part, pos = part.Position }
			table.insert(candidates, item)
			local k = cellKey(part.Position, State.ClusterRadius)
			grid[k] = grid[k] or {}
			table.insert(grid[k], item)
		end
	end

	State.Phase = (#candidates >= 22 and "Abertura") or (#candidates >= 8 and "Meio") or "Fechamento"
	if #candidates == 0 then return {} end

	local bestItem, bestScore = nil, math.huge
	local clusterWeight = (State.Phase == "Fechamento") and 4.0 or 8.0

	for _, item in ipairs(candidates) do
		if os.clock() - tStart > State.FrameBudgetSec * 1.5 then break end
		local dist = (item.pos - originPos).Magnitude
		local eta = dist / speed
		local neighbors = #(grid[cellKey(item.pos, State.ClusterRadius)] or {}) - 1
		local penalty, corridorSteal = getRivalPressure(item.pos, eta, rivals)
		local qPen = getQuarantinePenalty(item.pos)
		local score = dist + penalty + qPen - math.min(neighbors, 6) * clusterWeight + (corridorSteal and 12 or 0)
		if State.LastTargetId == item.coin and State.PingPongCount >= 2 then score += 20 end
		if score < bestScore then bestScore, bestItem = score, item end
	end

	if not bestItem then return {} end

	local plan = { bestItem }
	local used = { [bestItem.coin] = true }
	local anchor = bestItem.pos
	while #plan < State.MaxTPChain do
		local nextBest, bestD = nil, State.TPRadius
		for _, item in ipairs(candidates) do
			if not used[item.coin] then
				local d = horizDist(item.pos, anchor)
				if d <= bestD and math.abs(item.pos.Y - anchor.Y) <= State.FloorDeltaY then
					bestD, nextBest = d, item
				end
			end
		end
		if not nextBest then break end
		used[nextBest.coin] = true
		anchor = nextBest.pos
		table.insert(plan, nextBest)
	end
	return plan
end

local function fireTouch(a, b)
	if not a or not b then return end
	pcall(function() a.CanTouch = true; b.CanTouch = true end)
	if typeof(firetouchinterest) == "function" then
		pcall(firetouchinterest, a, b, 0); pcall(firetouchinterest, b, a, 0)
		pcall(firetouchinterest, a, b, 1); pcall(firetouchinterest, b, a, 1)
	end
end

local function isSafeAnchorPart(part)
	if not part or not part.Parent or not part:IsA("BasePart") then return false end
	if not part.CanCollide then return false end
	if part.Transparency >= 0.95 then return false end
	local n = string.lower(part.Name or "")
	if n:find("coin", 1, true) then return false end
	return true
end

local function findSafeGroundY(x, z, refY)
	-- Raycast para baixo a partir de cima da referência para achar chão real.
	local ok, y, inst = pcall(function()
		local origin = Vector3.new(x, (refY or 0) + 60, z)
		local dir = Vector3.new(0, -220, 0)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local char = getChar()
		local exclude = {}
		local anchor = State.Rig and State.Rig.anchorPart
		if anchor then table.insert(exclude, anchor) end
		if char then table.insert(exclude, char) end
		params.FilterDescendantsInstances = exclude
		params.IgnoreWater = true
		local res = workspace:Raycast(origin, dir, params)
		if res and res.Position and isSafeAnchorPart(res.Instance) then
			return res.Position.Y, res.Instance
		end
		return nil, nil
	end)
	if ok then
		return y, inst
	end
	return nil, nil
end

local function getSafeDestination(targetPos, nearRival)
	local hrp = getHRP()
	local refY = (hrp and hrp.Position.Y) or targetPos.Y
	local groundY = findSafeGroundY(targetPos.X, targetPos.Z, math.max(refY, targetPos.Y))
	-- Sem chão detectado: não mergulhar no void; segue na altura atual (ou última segura).
	if not groundY then
		local safeY = refY
		if State.LastSafePos then safeY = State.LastSafePos.Y end
		if hrp then safeY = math.max(safeY, hrp.Position.Y) end
		return Vector3.new(targetPos.X, safeY, targetPos.Z), false
	end

	local minY = groundY + 3.2
	local y
	if State.Subterranean and nearRival then
		-- Subsolo condicional: apenas pequeno offset, NUNCA abaixo do chão detectado.
		y = math.max(minY, targetPos.Y - math.min(State.SubDepth, 2.0))
	else
		y = math.max(minY, targetPos.Y + 0.2)
	end
	-- Limita desvio vertical absurdo em relação à referência (evita teleporte para fora do mapa).
	local maxStep = 45
	if y > refY + maxStep then y = refY + maxStep end
	if y < refY - maxStep then y = refY - maxStep end
	-- Garantia final: nunca abaixo do chão.
	y = math.max(y, minY)
	return Vector3.new(targetPos.X, y, targetPos.Z), true
end

local function recordSafePos(hrp)
	if not hrp or not hrp.Parent then return end
	-- Só registra posição como segura quando há chão sob o HRP (evita salvar posição no void).
	local groundY = findSafeGroundY(hrp.Position.X, hrp.Position.Z, hrp.Position.Y)
	if groundY and (hrp.Position.Y - groundY) >= -2 and (hrp.Position.Y - groundY) <= 80 then
		-- Guarda levemente acima do chão detectado para recuperação estável.
		State.LastSafePos = Vector3.new(hrp.Position.X, math.max(hrp.Position.Y, groundY + 3), hrp.Position.Z)
	end
end

local function recoverFromVoid(hrp)
	if not hrp or not hrp.Parent then return false end
	local groundY = select(1, findSafeGroundY(hrp.Position.X, hrp.Position.Z, hrp.Position.Y))
	local fellBelowGround = groundY and (hrp.Position.Y < groundY - 6)
	local fellToVoid = hrp.Position.Y < -200
	-- Sem chão detectado (void/atravessou mapa): recupera por queda relativa ou limiar seguro.
	local fellNoGround = (not groundY) and (
		(State.LastSafePos and hrp.Position.Y < (State.LastSafePos.Y - 35))
		or ((not State.LastSafePos) and hrp.Position.Y < -50)
		or (hrp.Position.Y < -80)
	)
	if not (fellBelowGround or fellToVoid or fellNoGround) then return false end

	local safe = State.LastSafePos
	if safe then
		local safeGround = select(1, findSafeGroundY(safe.X, safe.Z, safe.Y))
		local y = ((safeGround or safe.Y) + 5)
		hrp.CFrame = CFrame.new(safe.X, y, safe.Z)
	else
		-- Sem posição segura conhecida: tenta chão no XZ atual; senão sobe alto para reaparecer sobre o mapa.
		local baseY = groundY and (groundY + 8) or 120
		hrp.CFrame = CFrame.new(hrp.Position.X, baseY, hrp.Position.Z)
	end
	pcall(function()
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
	end)
	setRigEnabled(false)
	State.Bottleneck = "RECUPERACAO_VOID"
	State.LastError = "Queda/void detectado: reposicionado para posição segura"
	return true
end

local function stepConstraintMove(hrp, destPos, coin)
	local r = ensureRig(hrp)
	if not r or not r.anchorPart or not r.linVel then return end

	-- Não aplicar movimento enquanto caindo sem controle; recuperação cuida disso.
	if recoverFromVoid(hrp) then return end

	local cap = effectiveSpeedCap()
	local safeDest = destPos
	-- Clamp defensivo final: nunca posicionar anchor abaixo do chão conhecido.
	local groundY = findSafeGroundY(destPos.X, destPos.Z, math.max(hrp.Position.Y, destPos.Y))
	if groundY then
		local minY = groundY + 3.0
		if safeDest.Y < minY then
			safeDest = Vector3.new(safeDest.X, minY, safeDest.Z)
		end
	end
	r.anchorPart.CFrame = CFrame.new(safeDest)
	r.align.Enabled = true

	local delta = safeDest - hrp.Position
	local dist = delta.Magnitude
	if dist > 0.15 then
		local speed = math.min(dist * 6.5, cap)
		r.linVel.VectorVelocity = delta.Unit * speed
		r.linVel.Enabled = true
	else
		r.linVel.VectorVelocity = Vector3.zero
		r.linVel.Enabled = false
	end

	if State.ExpectedCoin ~= coin then
		State.ExpectedCoin = coin
		State.ReachedExpected = false
	end
	State.ExpectedPos = safeDest
	State.ExpectedAt = os.clock()
	if horizDist(hrp.Position, safeDest) <= 5.5 then
		State.ReachedExpected = true
	end
end

local function collectCoin(coin, part, mapName, label)
	local hrp = getHRP()
	if not hrp or not coin or not part then return false end

	if State.LastTargetId == coin then State.PingPongCount += 1 else State.LastTargetId = coin; State.PingPongCount = 0 end

	local rivals = updateRivals()
	local nearRival = false
	for _, r in ipairs(rivals) do
		if horizDist(r.pos, part.Position) <= 18 and math.abs(r.pos.Y - part.Position.Y) <= State.FloorDeltaY then
			nearRival = true
			break
		end
	end

	local deadline = os.clock() + 2.2
	local collected = false
	local blockedByCooldownOrQ = false

	while State.Running and State.Alive and coin.Parent and os.clock() < deadline do
		hrp = getHRP()
		if not hrp then break end

		local rawPart = getCoinPart(coin)
		if not rawPart then
			collected = true
			break
		end

		local pNow = isCoinValid(coin)
		if not pNow then
			blockedByCooldownOrQ = true
			break
		end
		part = pNow

		local rawDest = Vector3.new(part.Position.X, part.Position.Y, part.Position.Z)
		local dest = getSafeDestination(rawDest, nearRival)

		State.Status = label
		State.TargetText = string.format("%s (%.1f)", mapName, (dest - hrp.Position).Magnitude)

		stepConstraintMove(hrp, dest, coin)
		fireTouch(part, hrp)
		if (dest - hrp.Position).Magnitude <= 4.5 then
			task.wait(0.015)
			if not getCoinPart(coin) then collected = true; break end
		end
		task.wait(0.015)
	end

	if collected then
		State.StreakFail = math.max(State.StreakFail - 1, 0)
		State.Bottleneck = "OK"
		return true
	end

	if not blockedByCooldownOrQ and coin.Parent and getCoinPart(coin) then
		State.Cooldowns[coin] = os.clock() + 0.35
		State.StreakFail = math.min(State.StreakFail + 1, 6)
		State.Bottleneck = "FALHA_TOQUE"
		if State.StreakFail >= 5 then quarantineZone(part.Position, "falha_repetida") end
	end
	return false
end

local function applySelectiveTextures()
	if State.TexturesCleared then return end
	if not State.OrigLighting then
		State.OrigLighting = {
			Brightness = Lighting.Brightness,
			ClockTime = Lighting.ClockTime,
			FogEnd = Lighting.FogEnd,
			Ambient = Lighting.Ambient,
			OutdoorAmbient = Lighting.OutdoorAmbient,
			GlobalShadows = Lighting.GlobalShadows,
		}
	end
	Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = 2, 14, 100000
	Lighting.GlobalShadows = false
	local desc = workspace:GetDescendants()
	for i = 1, #desc do
		if not State.Alive then return end
		local d = desc[i]
		if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("Fire") or d:IsA("Smoke") then
			pcall(function() d.Enabled = false end)
		elseif d:IsA("BasePart") then
			pcall(function() d.CastShadow = false; d.Reflectance = 0 end)
		end
		if i % 600 == 0 then
			task.wait()
			if not State.Alive then return end
		end
	end
	State.TexturesCleared = true
end

local function resetLighting()
	local o = State.OrigLighting
	if not o then return end
	Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = o.Brightness, o.ClockTime, o.FogEnd
	Lighting.Ambient, Lighting.OutdoorAmbient, Lighting.GlobalShadows = o.Ambient, o.OutdoorAmbient, o.GlobalShadows
	State.TexturesCleared = false
end

local function applyProfile(name)
	State.Profile = name
	if name == "Seguro" then
		State.Speed, State.TPRadius, State.MaxTPChain = 22.0, 7.0, 3
	elseif name == "Balanceado" then
		State.Speed, State.TPRadius, State.MaxTPChain = 24.5, 9.5, 4
	else
		State.Speed, State.TPRadius, State.MaxTPChain = 25.0, 12.0, 6
	end
end

local Window = WindUI:CreateWindow({
	Title = SCRIPT_NAME .. " • Natal " .. SCRIPT_VERSION,
	Icon = "snowflake",
	Author = "Delta Mobile",
	Folder = "RAULS_Xmas_1stable",
	Size = UDim2.fromOffset(535, 410),
	Theme = "Dark",
	Acrylic = false,
	SideBarWidth = 165,
	OpenButton = {
		Title = SCRIPT_NAME .. " " .. SCRIPT_VERSION,
		Icon = "snowflake",
		CornerRadius = UDim.new(0, 10),
		StrokeThickness = 1.5,
		Color = ColorSequence.new(Color3.fromRGB(255, 208, 0), Color3.fromRGB(185, 28, 28)),
	},
})

Window:Tag({ Title = "RAUⱢS", Color = Color3.fromRGB(255, 208, 0) })
Window:Tag({ Title = SCRIPT_VERSION, Color = Color3.fromRGB(22, 163, 74) })

local MainTab = Window:Tab({ Title = "RAUⱢS Natal", Icon = "sparkles" })
local IntelTab = Window:Tab({ Title = "Inteligência", Icon = "cpu" })
local PerfTab = Window:Tab({ Title = "Texturas & FPS", Icon = "sun" })
local VerTab = Window:Tab({ Title = "Version", Icon = "git-branch" })
local ExpTab = Window:Tab({ Title = "Version Experimental", Icon = "flask-conical" })

local statusPara = MainTab:Paragraph({ Title = "Status", Desc = "Parado | Fase: Abertura | Gargalo: OK" })
local telePara = MainTab:Paragraph({ Title = "Telemetria", Desc = "Fila: 0 | Alvo: Nenhum | Cap: 25.0 | FPS: 60 | Rivals: 0 | Erro: Nenhum" })

MainTab:Toggle({
	Title = "Iniciar Farm (Constraints 25 st/s)",
	Value = false,
	Callback = function(v)
		State.Running = v
		State.Status = v and "Ativo" or "Parado"
		local hrp0 = getHRP()
		if hrp0 then recordSafePos(hrp0) end
		-- Noclip só durante farm ativo (evita cair pelo mapa ao alternar subsolo parado).
		setCharacterNoclip(v)
		local hrp = getHRP()
		if hrp then
			recordSafePos(hrp)
			if v then
				-- Segura imediatamente para não cair no primeiro frame com noclip ativo.
				local hold = getSafeDestination(hrp.Position, false)
				stepConstraintMove(hrp, hold, nil)
			else
				pcall(function()
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.AssemblyAngularVelocity = Vector3.zero
				end)
			end
		end
		if not v then
			setRigEnabled(false)
		end
	end,
})

MainTab:Dropdown({
	Title = "Perfil de Operação",
	Values = { "Seguro", "Balanceado", "Agressivo" },
	Value = "Agressivo",
	Callback = function(v) applyProfile(v) end,
})

MainTab:Slider({
	Title = "Velocidade Teto (st/s)",
	Step = 0.5,
	Value = { Min = 15, Max = 25.0, Default = State.Speed },
	Callback = function(v)
		State.Speed = math.clamp(tonumber(v) or 25.0, 15, 25.0)
	end,
})
MainTab:Slider({ Title = "Raio de Cadeia (studs)", Step = 0.5, Value = { Min = 4, Max = 16, Default = State.TPRadius }, Callback = function(v) State.TPRadius = tonumber(v) or 12.0 end })
MainTab:Slider({ Title = "Cadeia Máxima", Step = 1, Value = { Min = 1, Max = 8, Default = State.MaxTPChain }, Callback = function(v) State.MaxTPChain = tonumber(v) or 6 end })
MainTab:Toggle({ Title = "Subsolo Condicional (apenas no farm, anti-void)", Value = false, Callback = function(v) State.Subterranean = v; setCharacterNoclip(State.Running) end })

IntelTab:Toggle({ Title = "Leitura de Disputa / Corredor", Value = true, Callback = function(v) State.InterceptEnabled = v end })
IntelTab:Slider({ Title = "Filtro de Andar ΔY", Step = 0.5, Value = { Min = 3, Max = 24, Default = State.FloorDeltaY }, Callback = function(v) State.FloorDeltaY = tonumber(v) or 12.0 end })
IntelTab:Slider({ Title = "Piso de FPS (Degradação)", Step = 2, Value = { Min = 20, Max = 60, Default = State.FPSFloor }, Callback = function(v) State.FPSFloor = tonumber(v) or 24 end })
IntelTab:Button({ Title = "Limpar Calor & Quarentena", Callback = function() resetRoundMemory(State.MapSignature) end })

PerfTab:Button({ Title = "Otimizar Texturas (Seletivo)", Callback = function() task.spawn(safeCall, "tex", applySelectiveTextures) end })
PerfTab:Button({ Title = "Resetar Iluminação", Callback = function() safeCall("light", resetLighting) end })

for _, item in ipairs(VERSION_HISTORY) do
	VerTab:Paragraph({ Title = item.ver .. " • " .. item.tag, Desc = item.notes })
end

ExpTab:Paragraph({ Title = "0.4experimental (referência remota)", Desc = "Ramo paralelo não lido/garantido localmente além do raw; usa AlignPosition com MaxVelocity e cleanup _G.__MM2_XMAS_CLEANUP. Carregue apenas se quiser testar (pode conflitar com este motor)." })
ExpTab:Button({
	Title = "Carregar 0.4experimental (Raw)",
	Callback = function()
		if type(game.HttpGet) ~= "function" then
			WindUI:Notify({ Title = "Sem HttpGet", Content = "O executor não expõe game:HttpGet().", Duration = 4 })
			return
		end
		if EXP_RAW_URL == "" then
			WindUI:Notify({ Title = "Raw não configurada", Content = "Defina EXP_RAW_URL no topo.", Duration = 3 })
			return
		end
		task.spawn(function()
			local okGet, src = pcall(function()
				return game:HttpGet(EXP_RAW_URL .. "?t=" .. tostring(os.time()))
			end)
			if not okGet or type(src) ~= "string" or #src == 0 then
				warn("[RAUⱢS] Falha ao baixar experimental.lua: " .. tostring(src))
				WindUI:Notify({ Title = "Falha no download", Content = "Não foi possível baixar o experimental.lua.", Duration = 4 })
				return
			end
			local fn, loadErr = loadstring(src)
			if type(fn) ~= "function" then
				warn("[RAUⱢS] loadstring falhou no experimental.lua: " .. tostring(loadErr))
				WindUI:Notify({ Title = "Falha no loadstring", Content = tostring(loadErr), Duration = 4 })
				return
			end
			if not State.Alive then
				warn("[RAUⱢS] Abortado: estado não vivo antes de executar experimental.lua.")
				return
			end
			-- Para evitar conflito de escrita simultânea no HRP, pare e faça cleanup local antes.
			State.Running = false
			setRigEnabled(false)
			local okRun, runErr = pcall(fn)
			if not okRun then
				warn("[RAUⱢS] Erro ao executar experimental.lua: " .. tostring(runErr))
				WindUI:Notify({ Title = "Erro na execução", Content = tostring(runErr), Duration = 5 })
			end
		end)
	end,
})

addConn(Players.PlayerRemoving:Connect(function(plr)
	State.RivalTracker[plr] = nil
end))

addConn(LocalPlayer.CharacterRemoving:Connect(function()
	clearCharConns()
	destroyRig()
	table.clear(State.OrigParts)
	State.NoclipApplied = false
end))

addConn(LocalPlayer.CharacterAdded:Connect(function(char)
	clearCharConns()
	destroyRig()
	table.clear(State.OrigParts)
	State.OrigHipHeight = nil
	State.NoclipApplied = false
	State.RollbackUntil = 0
	State.ExpectedPos = nil
	State.ExpectedCoin = nil
	State.ReachedExpected = false
	State.LastSafePos = nil
	task.wait(0.25)
	if not State.Alive then return end
	captureChar(char)
	-- Noclip só quando farm ativo (subsolo sozinho não deve causar queda pelo mapa).
	setCharacterNoclip(State.Running)
end))

addConn(RunService.Stepped:Connect(function()
	if not State.Alive then return end
	-- Noclip SOMENTE com farm ativo. Subsolo sozinho não desativa colisão (evita cair pelo mapa).
	if State.Running then
		for part in pairs(State.OrigParts) do
			if part and part.Parent and part:IsA("BasePart") then
				part.CanCollide = false
			else
				State.OrigParts[part] = nil
			end
		end
	elseif State.NoclipApplied then
		setCharacterNoclip(false)
	end
end))

addConn(RunService.Heartbeat:Connect(function(dt)
	if not State.Alive then return end
	State.FPSCurrent = dt > 0 and math.clamp(1 / dt, 1, 240) or 60
	local now = os.clock()

	local hrp = getHRP()
	if hrp then
		-- Guarda posição segura periodicamente e recupera de void/queda sob o mapa.
		recordSafePos(hrp)
		if recoverFromVoid(hrp) then
			State.ExpectedPos = nil
			State.ExpectedCoin = nil
			State.ReachedExpected = false
		end
	end

	if State.Running and State.ExpectedPos and State.ReachedExpected and (now - State.ExpectedAt) <= 0.35 then
		if hrp and State.ExpectedCoin and State.ExpectedCoin.Parent and horizDist(hrp.Position, State.ExpectedPos) > 16.0 then
			State.RollbackUntil = now + 1.2
			State.StreakFail = math.min(State.StreakFail + 1, 6)
			State.Bottleneck = "ROLLBACK"
			State.ReachedExpected = false
		end
	end

	if now - State.LastTelemetry >= 0.12 then
		State.LastTelemetry = now
		pcall(function()
			statusPara:SetDesc(string.format("%s | Fase: %s | Gargalo: %s", State.Status, State.Phase, State.Bottleneck))
			telePara:SetDesc(string.format("%s | Alvo: %s | Cap: %.1f | FPS: %d | Rivals: %d | Erro: %s", State.PlanText, State.TargetText or "Nenhum", effectiveSpeedCap(), math.floor(State.FPSCurrent + 0.5), State.RivalCount, State.LastError or "Nenhum"))
		end)
	end
end))

local farmThread = task.spawn(function()
	while State.Alive do
		safeCall("events", flushPendingEvents)
		safeCall("prune", pruneTables)
		if not State.Running then
			setRigEnabled(false)
			task.wait(0.1)
			continue
		end

		local hrp = getHRP()
		if not hrp then task.wait(0.12); continue end

		locateCoinContainer(false)
		local rivals = safeCall("rivals", updateRivals) or {}
		local plan = safeCall("plan", planRoute, hrp.Position, rivals) or {}

		if #plan == 0 then
			local hotPos, bestW = nil, 0
			for _, h in pairs(State.HeatMap) do
				if h.weight > bestW and not select(2, getQuarantinePenalty(h.pos)) then bestW, hotPos = h.weight, h.pos end
			end
			if not hotPos and State.MapMemory[State.MapSignature] then
				for _, m in pairs(State.MapMemory[State.MapSignature]) do
					if m.weight > bestW and not select(2, getQuarantinePenalty(m.pos)) then bestW, hotPos = m.weight, m.pos end
				end
			end
			if hotPos then
				local safeHot = getSafeDestination(hotPos, false)
				State.Status = "Calor"
				State.TargetText = "Zona quente"
				stepConstraintMove(hrp, safeHot, nil)
			else
				-- Sem alvo: segura posição segura (não desabilitar rig com noclip ativo, senão cai pelo mapa).
				local holdPos = getSafeDestination(hrp.Position, false)
				State.Status = "Buscando"
				State.TargetText = "Nenhum"
				stepConstraintMove(hrp, holdPos, nil)
			end
			State.PlanText = "Fila: 0"
			task.wait(0.05)
			continue
		end

		State.PlanText = "Fila: " .. #plan
		for idx, item in ipairs(plan) do
			if not State.Running or not State.Alive then break end
			local pNow = isCoinValid(item.coin)
			if not pNow then continue end
			local mapName = (item.coin.Parent and item.coin.Parent.Parent and item.coin.Parent.Parent.Name) or "Mapa"
			collectCoin(item.coin, pNow, mapName, idx .. "/" .. #plan)
			State.PlanText = "Fila: " .. math.max(#plan - idx, 0)
		end
	end
end)

_G.__RAULS_1STABLE_CLEANUP = function()
	if not State.Alive then return end
	State.Alive = false
	State.Running = false
	pcall(function() task.cancel(farmThread) end)
	clearContainerConns()
	clearCharConns()
	disconnectList(State.Connections)
	destroyRig()
	setCharacterNoclip(false)
	safeCall("light", resetLighting)
	table.clear(State.OrigParts)
	table.clear(State.CoinSet)
	table.clear(State.PendingEvents)
	State.LastSafePos = nil
	pcall(function() Window:Destroy() end)
end
