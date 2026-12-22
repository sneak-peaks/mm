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
local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/download/" .. _version .. "/main.lua"))()

local SCRIPT_NAME = "RAUⱢS"
local SCRIPT_VERSION = "1stable"
local EXP_RAW_URL = "" -- Cole aqui o raw da 0.4experimental

local VERSION_HISTORY = {
	{ ver = "1stable", tag = "Cérebro Local + Orçamento X/Z", notes = "Sem aba de hitbox, cache por evento, mapa de calor, quarentena espacial, rollback guard e fases." },
	{ ver = "0.4experimental", tag = "Constraints (Sem CFrame)", notes = "Ramo paralelo experimental via raw." },
	{ ver = "0.3stable", tag = "Matemática Pura + Snipe", notes = "Base anterior de orçamento e snipe." },
}

local State = {
	Running = false,
	Profile = "Balanceado",
	Speed = 24.0,
	TPRadius = 8.0,
	OpportunityRadius = 5.5,
	MaxTPChain = 4,
	ClusterRadius = 11.0,
	InterceptEnabled = true,
	InterceptSpeedTol = 4.5,
	InterceptRange = 45.0,
	Subterranean = false,
	SubDepth = 3.8,
	FloorDeltaY = 7.5,
	FPSFloor = 32,
	FPSCurrent = 60,
	FrameBudgetSec = 0.0025,
	BucketMax = 14.0,
	BucketCredit = 6.0,
	StreakFail = 0,
	RollbackUntil = 0,
	Phase = "Abertura",
	Bottleneck = "OK",
	MapSignature = "NONE",
	LastMapReset = 0,
	LastTargetId = nil,
	PingPongCount = 0,
	LastMovePos = nil,
	LastMoveTime = os.clock(),
	LastAnchorPos = nil,
	LastAnchorTime = os.clock(),
	TexturesCleared = false,
	OrigLighting = nil,
	OrigParts = {},
	OrigHipHeight = nil,
	CoinContainer = nil,
	CoinSet = {},
	PendingEvents = {},
	Cooldowns = {},
	SpatialQuarantine = {},
	HeatMap = {},
	MapMemory = {},
	RivalTracker = {},
	SpeedHistory = {},
	Connections = {},
	Alive = true,
	CacheDirty = true,
	LastCleanup = 0,
	LastScan = 0,
	LastStatsPrint = 0,
	Status = "Parado",
	TargetText = "Nenhum",
	PlanText = "Fila: 0",
	RivalCount = 0,
}

local function addConn(c)
	if c then table.insert(State.Connections, c) end
	return c
end

local function safeCall(tag, fn, ...)
	local ok, res = pcall(fn, ...)
	if not ok then
		State.Bottleneck = "ERR:" .. tag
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

local function captureChar(char)
	if not char then return end
	local hum = getHum(char)
	if hum and not State.OrigHipHeight then State.OrigHipHeight = hum.HipHeight end
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") and State.OrigParts[d] == nil then
			State.OrigParts[d] = d.CanCollide
		end
	end
end

local function applyNoclip(active)
	local char = getChar()
	if not char then return end
	captureChar(char)
	for part, orig in pairs(State.OrigParts) do
		if part and part.Parent and part:IsA("BasePart") then
			part.CanCollide = active and false or orig
			part.CanTouch = true
		end
	end
	local hum = getHum(char)
	if hum and not active and State.OrigHipHeight then
		hum.HipHeight = State.OrigHipHeight
	end
end

local function resetRoundMemory(sig)
	State.MapSignature = sig
	State.LastMapReset = os.clock()
	table.clear(State.HeatMap)
	table.clear(State.SpatialQuarantine)
	table.clear(State.Cooldowns)
	table.clear(State.RivalTracker)
	State.StreakFail = 0
	State.RollbackUntil = 0
	State.LastTargetId = nil
	State.PingPongCount = 0
end

local function recordMapMemory(sig, pos)
	if not sig or sig == "NONE" then return end
	local bucket = State.MapMemory[sig]
	if not bucket then
		bucket = {}
		State.MapMemory[sig] = bucket
	end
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
	State.CoinContainer = container
	table.clear(State.CoinSet)
	if not container then return end

	local mapName = (container.Parent and container.Parent.Name) or "MAP"
	local sig = mapName .. ":" .. container:GetFullName()
	if sig ~= State.MapSignature then
		resetRoundMemory(sig)
	end

	for _, child in ipairs(container:GetChildren()) do
		if child.Name == "Coin_Server" then
			State.CoinSet[child] = true
		end
	end

	addConn(container.ChildAdded:Connect(function(child)
		if child.Name == "Coin_Server" then enqueueCoinEvent("add", child) end
	end))
	addConn(container.ChildRemoved:Connect(function(child)
		if child.Name == "Coin_Server" then enqueueCoinEvent("rem", child) end
	end))
end

local function locateCoinContainer(force)
	if not force and State.CoinContainer and State.CoinContainer.Parent then
		return State.CoinContainer
	end
	if os.clock() - State.LastScan < 0.35 and not force then
		return State.CoinContainer
	end
	State.LastScan = os.clock()
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj.Name == "CoinContainer" then
			bindCoinContainer(obj)
			return obj
		end
	end
	return nil
end

local function flushPendingEvents()
	local n = #State.PendingEvents
	if n == 0 then return end
	local limit = math.min(n, 64)
	for i = 1, limit do
		local ev = State.PendingEvents[i]
		local coin = ev.coin
		if ev.kind == "add" and coin and coin.Parent then
			State.CoinSet[coin] = true
			local part = coin:FindFirstChild("CoinVisual") or coin:FindFirstChildWhichIsA("BasePart", true)
			if part and part:IsA("BasePart") then
				local k = cellKey(part.Position, 12)
				local h = State.HeatMap[k] or { pos = part.Position, weight = 0, t = os.clock() }
				h.pos = part.Position
				h.weight = math.min(h.weight + 1.5, 20)
				h.t = os.clock()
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
		local rest = {}
		for i = limit + 1, n do table.insert(rest, State.PendingEvents[i]) end
		State.PendingEvents = rest
	end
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

local function isQuarantined(pos)
	local now = os.clock()
	for k, q in pairs(State.SpatialQuarantine) do
		if now >= q.untilTime then
			State.SpatialQuarantine[k] = nil
		elseif (q.pos - pos).Magnitude <= 4.2 then
			return true
		end
	end
	return false
end

local function quarantineZone(pos, reason)
	local k = cellKey(pos, 4)
	local prev = State.SpatialQuarantine[k]
	local strikes = (prev and prev.strikes or 0) + 1
	local dur = math.min(1.2 * (1.8 ^ math.min(strikes - 1, 4)), 14.0)
	State.SpatialQuarantine[k] = { pos = pos, strikes = strikes, untilTime = os.clock() + dur, reason = reason }
end

local function isCoinValid(coin)
	if not coin or not coin.Parent or coin.Name ~= "Coin_Server" then return nil end
	local cd = State.Cooldowns[coin]
	if cd and os.clock() < cd then return nil end
	local part = getCoinPart(coin)
	if not part then return nil end
	if isQuarantined(part.Position) then return nil end
	return part
end

local function pruneTables()
	local now = os.clock()
	if now - State.LastCleanup < 3.5 then return end
	State.LastCleanup = now

	for coin, exp in pairs(State.Cooldowns) do
		if not coin.Parent or now >= exp then State.Cooldowns[coin] = nil end
	end
	for k, h in pairs(State.HeatMap) do
		local age = now - h.t
		h.weight = h.weight * math.exp(-age * 0.04)
		if h.weight < 0.25 or age > 90 then State.HeatMap[k] = nil end
	end
	for k, q in pairs(State.SpatialQuarantine) do
		if now >= q.untilTime then State.SpatialQuarantine[k] = nil end
	end
	while #State.SpeedHistory > 24 do table.remove(State.SpeedHistory, 1) end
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
					if delta.Magnitude < 65 then
						vel = Vector3.new(delta.X / dt, 0, delta.Z / dt)
					end
				end
				State.RivalTracker[plr] = { pos = pos, vel = vel, t = now }
				table.insert(list, { plr = plr, hrp = rhrp, pos = pos, vel = vel })
			end
		end
	end
	State.RivalCount = #list
	return list
end

local function updatePhase(activeCount)
	if activeCount >= 22 then
		State.Phase = "Abertura"
	elseif activeCount >= 8 then
		State.Phase = "Meio"
	else
		State.Phase = "Fechamento"
	end
end

local function effectiveSpeedCap()
	local base = math.clamp(State.Speed, 15, 24.5)
	if os.clock() < State.RollbackUntil then base = math.min(base, 19.5) end
	if State.StreakFail >= 3 then base = math.min(base, 21.0) end
	if State.FPSCurrent < State.FPSFloor then base = math.min(base, 22.0) end
	return base
end

local function refillBucket(dt)
	local cap = effectiveSpeedCap()
	local gain = cap * math.clamp(dt, 0, 0.2) * (State.StreakFail >= 2 and 0.78 or 0.96)
	State.BucketCredit = math.min(State.BucketMax, State.BucketCredit + gain)
end

local function getRivalPressure(pos, myETA, rivals)
	local penalty = 0
	local corridorSteal = false
	for _, r in ipairs(rivals) do
		local dy = math.abs(r.pos.Y - pos.Y)
		if dy <= State.FloorDeltaY then
			local dist = horizDist(r.pos, pos)
			local speed = r.vel.Magnitude
			local rETA = dist / math.max(speed, 14)
			local toCoin = pos - r.pos
			local dir = toCoin.Magnitude > 0.1 and Vector3.new(toCoin.X, 0, toCoin.Z).Unit or Vector3.zero
			local dot = speed > 2 and r.vel.Unit:Dot(dir) or -1
			if rETA < myETA + 0.25 and dot > 0.45 then
				penalty += (myETA - rETA + 0.35) * 20
				if speed > 20 and dot > 0.75 then corridorSteal = true end
			end
		end
	end
	return penalty, corridorSteal
end

local function planRoute(originPos, rivals)
	local tStart = os.clock()
	local speed = effectiveSpeedCap()
	local candidates = {}
	local grid = {}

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

	updatePhase(#candidates)
	if #candidates == 0 then return {} end

	local bestItem, bestScore = nil, math.huge
	local clusterWeight = (State.Phase == "Fechamento") and 3.5 or 7.5
	local chainLimit = (State.FPSCurrent < State.FPSFloor) and math.min(State.MaxTPChain, 2) or State.MaxTPChain

	for _, item in ipairs(candidates) do
		if os.clock() - tStart > State.FrameBudgetSec * 1.4 then break end
		local dist = (item.pos - originPos).Magnitude
		local eta = dist / speed
		local neighbors = #(grid[cellKey(item.pos, State.ClusterRadius)] or {}) - 1
		local penalty, corridorSteal = getRivalPressure(item.pos, eta, rivals)
		local score = dist + penalty - math.min(neighbors, 6) * clusterWeight + (corridorSteal and 18 or 0)

		if State.LastTargetId == item.coin and State.PingPongCount >= 2 then
			score += 24
		end
		if score < bestScore then
			bestScore, bestItem = score, item
		end
	end

	if not bestItem then return {} end

	local plan = { bestItem }
	local used = { [bestItem.coin] = true }
	local anchor = bestItem.pos
	while #plan < chainLimit do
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

local function detectRollback(hrp, expectedPos)
	local actual = hrp.Position
	local back = (expectedPos - actual).Magnitude
	if back > 11.5 and State.LastMoveTime and (os.clock() - State.LastMoveTime) < 0.35 then
		State.RollbackUntil = os.clock() + 2.2
		State.StreakFail = math.min(State.StreakFail + 1, 6)
		State.BucketCredit = math.max(0, State.BucketCredit - 5.0)
		State.Bottleneck = "ROLLBACK"
		return true
	end
	return false
end

local function stepMove(hrp, destPos, allowBudgetTP)
	local now = os.clock()
	local dt = math.max(now - State.LastMoveTime, 0.016)
	local speed = effectiveSpeedCap()
	local dd = horizDist(hrp.Position, destPos)
	local dy = math.abs(destPos.Y - hrp.Position.Y)

	refillBucket(dt)

	if allowBudgetTP and dd <= State.TPRadius and dy <= State.FloorDeltaY and State.BucketCredit >= dd and now >= State.RollbackUntil then
		State.BucketCredit -= dd
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(destPos) * hrp.CFrame.Rotation
		State.LastMovePos = destPos
		State.LastMoveTime = now
		table.insert(State.SpeedHistory, dd / dt)
		return true
	end

	local stepDist = math.min(dd, speed * math.min(dt, 0.08))
	local dir = (destPos - hrp.Position)
	local nextPos = dir.Magnitude > 0.05 and (hrp.Position + dir.Unit * stepDist) or destPos
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.CFrame = CFrame.new(nextPos) * hrp.CFrame.Rotation
	detectRollback(hrp, nextPos)
	State.LastMovePos = nextPos
	State.LastMoveTime = now
	table.insert(State.SpeedHistory, horizDist(hrp.Position, nextPos) / dt)
	return false
end

local function collectCoin(coin, part, mapName, label, allowTP)
	local hrp = getHRP()
	if not hrp or not coin or not part then return false end

	if State.LastTargetId == coin then
		State.PingPongCount += 1
	else
		State.LastTargetId = coin
		State.PingPongCount = 0
	end

	local rivals = updateRivals()
	local nearRival = false
	for _, r in ipairs(rivals) do
		if horizDist(r.pos, part.Position) <= 18 and math.abs(r.pos.Y - part.Position.Y) <= State.FloorDeltaY then
			nearRival = true
			break
		end
	end

	local y = part.Position.Y + (State.Subterranean and nearRival and -State.SubDepth or 0.2)
	local dest = Vector3.new(part.Position.X, y, part.Position.Z)

	local deadline = os.clock() + 2.8
	local collected = false
	while State.Running and coin.Parent and os.clock() < deadline do
		hrp = getHRP()
		if not hrp then break end
		local pNow = isCoinValid(coin)
		if not pNow then collected = true; break end
		part = pNow
		dest = Vector3.new(part.Position.X, part.Position.Y + (State.Subterranean and nearRival and -State.SubDepth or 0.2), part.Position.Z)

		State.Status = label
		State.TargetText = string.format("%s (%.1f)", mapName, (dest - hrp.Position).Magnitude)

		stepMove(hrp, dest, allowTP)
		fireTouch(part, hrp)
		if (dest - hrp.Position).Magnitude <= 3.5 then
			task.wait(0.03)
			if not isCoinValid(coin) then collected = true; break end
		end
		task.wait(0.025)
	end

	if collected then
		State.StreakFail = math.max(State.StreakFail - 1, 0)
		State.Bottleneck = "OK"
		return true
	end

	if coin.Parent and getCoinPart(coin) then
		State.Cooldowns[coin] = os.clock() + 0.55
		State.StreakFail = math.min(State.StreakFail + 1, 6)
		State.Bottleneck = "FALHA_TOQUE"
		if State.StreakFail >= 4 then quarantineZone(part.Position, "falha_repetida") end
	end
	return false
end

local function applySelectiveTextures()
	if not State.OrigLighting then
		State.OrigLighting = {
			Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
			Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, GlobalShadows = Lighting.GlobalShadows,
		}
	end
	Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = 2, 14, 100000
	Lighting.GlobalShadows = false
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("Fire") or d:IsA("Smoke") then
			pcall(function() d.Enabled = false end)
		elseif d:IsA("BasePart") then
			pcall(function() d.CastShadow = false; d.Reflectance = 0 end)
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
		State.Speed, State.TPRadius, State.MaxTPChain, State.BucketMax = 20.5, 6.0, 2, 10.0
	elseif name == "Agressivo" then
		State.Speed, State.TPRadius, State.MaxTPChain, State.BucketMax = 24.5, 10.5, 6, 18.0
	else
		State.Speed, State.TPRadius, State.MaxTPChain, State.BucketMax = 24.0, 8.0, 4, 14.0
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
local telePara = MainTab:Paragraph({ Title = "Telemetria", Desc = "Fila: 0 | Bucket: 6.0 | FPS: 60 | Rivals: 0" })

MainTab:Toggle({
	Title = "Iniciar Farm (CFrame + Orçamento X/Z)",
	Value = false,
	Callback = function(v)
		State.Running = v
		State.Status = v and "Ativo" or "Parado"
		applyNoclip(v or State.Subterranean)
	end,
})

MainTab:Dropdown({
	Title = "Perfil de Operação",
	Values = { "Seguro", "Balanceado", "Agressivo" },
	Value = "Balanceado",
	Callback = function(v) applyProfile(v) end,
})

MainTab:Slider({ Title = "Velocidade Teto (st/s)", Step = 0.5, Value = { Min = 15, Max = 24.5, Default = State.Speed }, Callback = function(v) State.Speed = math.clamp(tonumber(v) or 24, 15, 24.5) end })
MainTab:Slider({ Title = "Raio TP Orçamento (studs)", Step = 0.5, Value = { Min = 4, Max = 12, Default = State.TPRadius }, Callback = function(v) State.TPRadius = tonumber(v) or 8 end })
MainTab:Slider({ Title = "Cadeia Máxima (TP)", Step = 1, Value = { Min = 1, Max = 8, Default = State.MaxTPChain }, Callback = function(v) State.MaxTPChain = tonumber(v) or 4 end })
MainTab:Toggle({ Title = "Subsolo Condicional", Value = false, Callback = function(v) State.Subterranean = v; applyNoclip(State.Running or v) end })

IntelTab:Toggle({ Title = "Leitura de Disputa / Corredor", Value = true, Callback = function(v) State.InterceptEnabled = v end })
IntelTab:Slider({ Title = "Filtro de Andar ΔY", Step = 0.5, Value = { Min = 3, Max = 18, Default = State.FloorDeltaY }, Callback = function(v) State.FloorDeltaY = tonumber(v) or 7.5 end })
IntelTab:Slider({ Title = "Piso de FPS (Degradação)", Step = 2, Value = { Min = 20, Max = 60, Default = State.FPSFloor }, Callback = function(v) State.FPSFloor = tonumber(v) or 32 end })
IntelTab:Button({ Title = "Limpar Calor & Quarentena", Callback = function() resetRoundMemory(State.MapSignature) end })

PerfTab:Button({ Title = "Otimizar Texturas (Seletivo)", Callback = function() safeCall("tex", applySelectiveTextures) end })
PerfTab:Button({ Title = "Resetar Iluminação", Callback = function() safeCall("light", resetLighting) end })

for _, item in ipairs(VERSION_HISTORY) do
	VerTab:Paragraph({ Title = item.ver .. " • " .. item.tag, Desc = item.notes })
end

ExpTab:Paragraph({ Title = "0.4experimental", Desc = "Ramo paralelo sem CFrame de trajeto. Mantido fora da 1stable." })
ExpTab:Button({
	Title = "Carregar 0.4experimental (Raw)",
	Callback = function()
		if EXP_RAW_URL == "" then
			WindUI:Notify({ Title = "Raw não configurada", Content = "Defina EXP_RAW_URL no topo.", Duration = 3 })
			return
		end
		pcall(function() loadstring(game:HttpGet(EXP_RAW_URL .. "?t=" .. tostring(os.time())))() end)
	end,
})

addConn(LocalPlayer.CharacterAdded:Connect(function(char)
	table.clear(State.OrigParts)
	State.OrigHipHeight = nil
	State.LastMovePos = nil
	task.wait(0.3)
	captureChar(char)
	applyNoclip(State.Running or State.Subterranean)
end))

addConn(RunService.Heartbeat:Connect(function(dt)
	if not State.Alive then return end
	State.FPSCurrent = dt > 0 and math.clamp(1 / dt, 1, 240) or 60
	if State.Running or State.Subterranean then applyNoclip(true) end
	statusPara:SetDesc(string.format("%s | Fase: %s | Gargalo: %s", State.Status, State.Phase, State.Bottleneck))
	telePara:SetDesc(string.format("%s | Bucket: %.1f | FPS: %d | Rivals: %d", State.PlanText, State.BucketCredit, math.floor(State.FPSCurrent + 0.5), State.RivalCount))
end))

local farmThread = task.spawn(function()
	while State.Alive do
		safeCall("events", flushPendingEvents)
		safeCall("prune", pruneTables)
		if not State.Running then
			task.wait(0.12)
			continue
		end

		local hrp = getHRP()
		if not hrp then
			task.wait(0.15)
			continue
		end

		locateCoinContainer(false)
		local rivals = safeCall("rivals", updateRivals) or {}
		local plan = safeCall("plan", planRoute, hrp.Position, rivals) or {}

		if #plan == 0 then
			local hotPos = nil
			local bestW = 0
			for _, h in pairs(State.HeatMap) do
				if h.weight > bestW and not isQuarantined(h.pos) then
					bestW, hotPos = h.weight, h.pos
				end
			end
			if not hotPos and State.MapMemory[State.MapSignature] then
				for _, m in pairs(State.MapMemory[State.MapSignature]) do
					if m.weight > bestW and not isQuarantined(m.pos) then
						bestW, hotPos = m.weight, m.pos
					end
				end
			end
			if hotPos then
				State.Status = "Calor"
				State.TargetText = "Zona quente"
				stepMove(hrp, hotPos, false)
			else
				State.Status = "Buscando"
				State.TargetText = "Nenhum"
			end
			State.PlanText = "Fila: 0"
			task.wait(0.08)
			continue
		end

		State.PlanText = "Fila: " .. #plan
		for idx, item in ipairs(plan) do
			if not State.Running then break end
			local pNow = isCoinValid(item.coin)
			if not pNow then continue end
			local mapName = (item.coin.Parent and item.coin.Parent.Parent and item.coin.Parent.Parent.Name) or "Mapa"
			collectCoin(item.coin, pNow, mapName, idx .. "/" .. #plan, idx > 1)
			State.PlanText = "Fila: " .. math.max(#plan - idx, 0)
		end
	end
end)

_G.__RAULS_1STABLE_CLEANUP = function()
	State.Alive = false
	State.Running = false
	pcall(function() task.cancel(farmThread) end)
	for _, c in ipairs(State.Connections) do pcall(function() c:Disconnect() end) end
	table.clear(State.Connections)
	applyNoclip(false)
	pcall(function() Window:Destroy() end)
end
