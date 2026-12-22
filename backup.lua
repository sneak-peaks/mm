local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then return end

if type(_G.__MM2_XMAS_CLEANUP) == "function" then
	pcall(_G.__MM2_XMAS_CLEANUP)
end

local _version = "1.6.66"
local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/download/" .. _version .. "/main.lua"))()

local SCRIPT_VERSION = "0.2"
local VERSION_HISTORY = {
	{
		ver = "0.2",
		tag = "Intercept TP Rival",
		notes = "Detecta rival em velocidade parecida, mesma direção e aproximando da moeda para disparar TP direto de interceptação.",
	},
	{
		ver = "0.1",
		tag = "TP Real + 25 st/s",
		notes = "Cap de velocidade em 25 st/s, TP direto real nas moedas da fila sem re-voar, touch imediato e confirmação mais curta.",
	},
	{
		ver = "0",
		tag = "Base Natal",
		notes = "Planejamento de rota em voo + TP em cadeia, aba Version e stealth refinado.",
	},
}

local State = {
	Running = false,
	Speed = 25.0,
	TPRadius = 12.0,
	MaxTPChain = 4,
	ClusterRadius = 11.0,
	InterceptTP = true,
	InterceptSpeedTol = 4.5,
	InterceptRange = 45.0,
	Subterranean = false,
	SubDepth = 3.8,
	RiseOffset = 0.2,
	SizeX = 8,
	SizeY = 8,
	SizeZ = 8,
	UseHRP = false,
	UseExtra = false,
	UseBody = false,
	ShowBox = false,
	OffsetY = 0,
	AutoY = false,
	LockY = false,
	LockedY = nil,
	TexturesCleared = false,
	Status = "Parado",
	TargetText = "Nenhum",
	PlanText = "Fila: 0",
	RivalCount = 0,
	Cooldowns = {},
	RivalTracker = {},
	OrigParts = {},
	OrigSizes = {},
	OrigHipHeight = nil,
	OrigLighting = nil,
	ExtraPart = nil,
	ExtraWeld = nil,
	GroundPart = nil,
	GroundWeld = nil,
	Connections = {},
	Alive = true,
	CacheTime = 0,
	CachedCoins = {},
}

local function addConn(conn)
	if conn then table.insert(State.Connections, conn) end
	return conn
end

local function getChar() return LocalPlayer.Character end
local function getHRP(c) c = c or getChar(); return c and c:FindFirstChild("HumanoidRootPart") end
local function getHum(c) c = c or getChar(); return c and c:FindFirstChildOfClass("Humanoid") end

local function isNoclipActive()
	return State.Running or State.UseHRP or State.Subterranean
end

local function noclipReason()
	local t = {}
	if State.Running then table.insert(t, "Farm") end
	if State.UseHRP then table.insert(t, "HRP") end
	if State.Subterranean then table.insert(t, "Subsolo") end
	return #t > 0 and table.concat(t, "+") or "OFF"
end

local function captureOriginals(char)
	if not char then return end
	local hum = getHum(char)
	if hum and State.OrigHipHeight == nil then State.OrigHipHeight = hum.HipHeight end
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then
			if State.OrigParts[d] == nil then State.OrigParts[d] = d.CanCollide end
			if State.OrigSizes[d] == nil then State.OrigSizes[d] = d.Size end
		end
	end
end

local function destroyHelpers()
	for _, inst in ipairs({ State.ExtraWeld, State.ExtraPart, State.GroundWeld, State.GroundPart }) do
		if inst then pcall(function() inst:Destroy() end) end
	end
	State.ExtraWeld, State.ExtraPart, State.GroundWeld, State.GroundPart = nil, nil, nil, nil
end

local function ensureExtra(char, hrp)
	if not char or not hrp then return end
	if not State.ExtraPart or not State.ExtraPart.Parent then
		local p = Instance.new("Part")
		p.Name = "CustomHitbox"
		p.CanCollide, p.CanTouch, p.CanQuery, p.Massless, p.Anchored = false, true, false, true, false
		p.Material = Enum.Material.ForceField
		p.Color = Color3.fromRGB(239, 68, 68)
		p.Size = Vector3.new(State.SizeX, State.SizeY, State.SizeZ)
		p.Transparency = State.ShowBox and 0.65 or 1
		p.CFrame = hrp.CFrame
		p.Parent = char

		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1, w.Parent = hrp, p, p
		State.ExtraPart, State.ExtraWeld = p, w
	else
		State.ExtraPart.Size = Vector3.new(State.SizeX, State.SizeY, State.SizeZ)
		State.ExtraPart.Transparency = State.ShowBox and 0.65 or 1
		State.ExtraPart.CanCollide, State.ExtraPart.CanTouch = false, true
	end
end

local function ensureGround(char, hrp)
	if not char or not hrp then return end
	local noclip = isNoclipActive()
	if not State.GroundPart or not State.GroundPart.Parent then
		local g = Instance.new("Part")
		g.Name = "GroundCollider"
		g.Size = Vector3.new(4, 0.5, 4)
		g.Transparency, g.CanQuery, g.CanTouch, g.Massless, g.Anchored = 1, false, false, true, false
		g.CanCollide = (not noclip) and State.AutoY
		g.CFrame = hrp.CFrame * CFrame.new(0, -3.2, 0)
		g.Parent = char

		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1, w.Parent = hrp, g, g
		State.GroundPart, State.GroundWeld = g, w
	else
		State.GroundPart.CanCollide = (not noclip) and State.AutoY
	end
end

local function applyHitboxAndNoclip()
	local char = getChar()
	if not char then return end
	local hrp, hum = getHRP(char), getHum(char)
	if not hrp or not hum then return end

	captureOriginals(char)
	local noclip = isNoclipActive()

	if State.UseHRP then
		hrp.Size = Vector3.new(State.SizeX, State.SizeY, State.SizeZ)
		hrp.Transparency = State.ShowBox and 0.72 or 1
	elseif State.OrigSizes[hrp] then
		hrp.Size = State.OrigSizes[hrp]
		hrp.Transparency = 1
	end
	hrp.CanTouch = true

	if State.UseExtra then
		ensureExtra(char, hrp)
	elseif State.ExtraPart then
		pcall(function() State.ExtraPart:Destroy() end)
		State.ExtraPart, State.ExtraWeld = nil, nil
	end

	for part, origSize in pairs(State.OrigSizes) do
		if part and part.Parent and part ~= hrp and part:IsA("BasePart") then
			if State.UseBody then
				local scale = math.clamp(math.max(State.SizeX, State.SizeZ) / 8, 1, 3.5)
				part.Size = origSize * scale
			else
				part.Size = origSize
			end
		end
	end

	if State.AutoY or State.LockY then
		ensureGround(char, hrp)
	elseif State.GroundPart then
		pcall(function() State.GroundPart:Destroy() end)
		State.GroundPart, State.GroundWeld = nil, nil
	end

	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then
			if d == State.ExtraPart then
				d.CanCollide, d.CanTouch = false, true
			elseif d == State.GroundPart then
				d.CanCollide = (not noclip) and State.AutoY
			else
				d.CanCollide = (not noclip) and (State.OrigParts[d] == true)
				d.CanTouch = true
			end
		end
	end

	if not noclip and State.OrigHipHeight then
		hum.HipHeight = State.OrigHipHeight
	end
end

local function restoreHitbox()
	State.UseHRP, State.UseExtra, State.UseBody, State.ShowBox = false, false, false, false
	destroyHelpers()
	local char = getChar()
	if not char then return end
	local hum = getHum(char)
	if hum and State.OrigHipHeight then hum.HipHeight = State.OrigHipHeight end
	for part, sz in pairs(State.OrigSizes) do
		if part and part.Parent and part:IsA("BasePart") then
			part.Size = sz
			if part.Name == "HumanoidRootPart" then part.Transparency = 1 end
		end
	end
	for part, col in pairs(State.OrigParts) do
		if part and part.Parent and part:IsA("BasePart") then
			part.CanCollide, part.CanTouch = col, true
		end
	end
end

local function getCoinPart(coin)
	if not coin or not coin.Parent then return nil end
	local visual = coin:FindFirstChild("CoinVisual")
	local part = visual and (visual:IsA("BasePart") and visual or visual:FindFirstChildWhichIsA("BasePart", true))
		or (coin:IsA("BasePart") and coin or coin:FindFirstChildWhichIsA("BasePart", true))
	if not part then return nil end
	local vis = visual or part
	local tr = vis:IsA("BasePart") and vis.Transparency or part.Transparency
	if tr >= 0.95 or part.Size.Magnitude <= 0 then return nil end
	return part
end

local function isCoinValid(coin)
	if not coin or not coin.Parent or coin.Name ~= "Coin_Server" then return nil end
	local cd = State.Cooldowns[coin]
	if cd and os.clock() < cd then return nil end
	return getCoinPart(coin)
end

local function refreshCoinsCache(force)
	local now = os.clock()
	if not force and (now - State.CacheTime < 0.12) and #State.CachedCoins > 0 then
		return State.CachedCoins
	end
	local out = {}
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj.Name == "CoinContainer" then
			for _, coin in ipairs(obj:GetChildren()) do
				if coin.Name == "Coin_Server" then
					table.insert(out, coin)
				end
			end
		end
	end
	State.CachedCoins = out
	State.CacheTime = now
	return out
end

local function getRivals()
	local rivals = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and plr.Character then
			local rhrp = plr.Character:FindFirstChild("HumanoidRootPart")
			if rhrp and rhrp:IsA("BasePart") then table.insert(rivals, rhrp) end
		end
	end
	State.RivalCount = #rivals
	return rivals
end

local function hasNearbyRival(pos, radius)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and plr.Character then
			local rhrp = plr.Character:FindFirstChild("HumanoidRootPart")
			if rhrp and (rhrp.Position - pos).Magnitude <= radius then
				return true
			end
		end
	end
	return false
end

-- Detecta se algum rival tem velocidade parecida, aponta pra moeda e esta se aproximando
local function shouldInterceptTP(myHRP, coinPos)
	if not State.InterceptTP or not myHRP then return false end
	local now = os.clock()
	local mySpeed = math.clamp(State.Speed, 15, 25)

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and plr.Character then
			local rhrp = plr.Character:FindFirstChild("HumanoidRootPart")
			if rhrp and rhrp:IsA("BasePart") then
				local rPos = rhrp.Position
				local curDist = (coinPos - rPos).Magnitude
				local rec = State.RivalTracker[plr]

				if rec then
					local dt = math.max(now - rec.t, 0.02)
					local velVec = (rPos - rec.pos) / dt
					local speed = velVec.Magnitude
					local toCoin = coinPos - rPos
					local dir = toCoin.Magnitude > 0.01 and toCoin.Unit or Vector3.zero
					local dot = speed > 1 and velVec.Unit:Dot(dir) or -1
					local approaching = curDist < (rec.dist - 0.35)
					local sameSpeed = math.abs(speed - mySpeed) <= State.InterceptSpeedTol

					if curDist <= State.InterceptRange and sameSpeed and dot >= 0.65 and approaching then
						State.RivalTracker[plr] = { pos = rPos, dist = curDist, t = now }
						return true
					end
				end

				State.RivalTracker[plr] = { pos = rPos, dist = curDist, t = now }
			end
		end
	end

	return false
end

local function planRouteFrom(originPos, forceRefresh)
	local candidates = {}
	local rivals = getRivals()
	local speed = math.clamp(State.Speed, 15, 25)

	for _, coin in ipairs(refreshCoinsCache(forceRefresh)) do
		local part = isCoinValid(coin)
		if part then
			table.insert(candidates, { coin = coin, part = part, pos = part.Position })
		end
	end

	local bestItem, bestScore = nil, math.huge
	for i, item in ipairs(candidates) do
		local dist = (item.pos - originPos).Magnitude
		local myETA = dist / speed

		local neighbors = 0
		for j, other in ipairs(candidates) do
			if i ~= j and (other.pos - item.pos).Magnitude <= State.ClusterRadius then
				neighbors += 1
			end
		end

		local penalty = 0
		for _, rhrp in ipairs(rivals) do
			local rETA = (item.pos - rhrp.Position).Magnitude / 20
			if rETA < myETA + 0.25 then
				penalty += (myETA - rETA + 0.4) * 18
			end
		end

		local score = dist + penalty - math.min(neighbors, 6) * 7.5
		if score < bestScore then
			bestScore, bestItem = score, item
		end
	end

	if not bestItem then return {} end

	local plan = { bestItem }
	local used = { [bestItem.coin] = true }
	local anchorPos = bestItem.pos

	while #plan < State.MaxTPChain do
		local nextBest, nextDist = nil, State.TPRadius
		for _, item in ipairs(candidates) do
			if not used[item.coin] then
				local d = (item.pos - anchorPos).Magnitude
				if d <= nextDist then
					nextDist, nextBest = d, item
				end
			end
		end
		if not nextBest then break end
		used[nextBest.coin] = true
		anchorPos = nextBest.pos
		table.insert(plan, nextBest)
	end

	return plan
end

local function fireTouch(a, b)
	if not a or not b then return end
	pcall(function() a.CanTouch = true; b.CanTouch = true end)
	if typeof(firetouchinterest) == "function" then
		pcall(firetouchinterest, a, b, 0)
		pcall(firetouchinterest, b, a, 0)
		pcall(firetouchinterest, a, b, 1)
		pcall(firetouchinterest, b, a, 1)
	end
end

local function setHRPPos(hrp, pos)
	hrp.Anchored = false
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hrp.CFrame = CFrame.new(pos) * hrp.CFrame.Rotation
end

local function applyTexturesOff()
	if not State.OrigLighting then
		State.OrigLighting = {
			Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
			Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, GlobalShadows = Lighting.GlobalShadows,
		}
	end
	Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = 2, 14, 100000
	Lighting.Ambient = Color3.fromRGB(150, 150, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 150)
	Lighting.GlobalShadows = false

	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("Decal") or d:IsA("Texture") or d:IsA("SurfaceAppearance") or d:IsA("Highlight") then
			pcall(function() d:Destroy() end)
		elseif d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("Smoke") or d:IsA("Fire") or d:IsA("Sparkles") or d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
			pcall(function() d.Enabled = false end)
		elseif d:IsA("BasePart") then
			pcall(function()
				d.CastShadow, d.Reflectance = false, 0
				if d:IsA("MeshPart") then d.TextureID = "" end
			end)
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

local Window = WindUI:CreateWindow({
	Title = "MM2 Natal 2026 • v" .. SCRIPT_VERSION,
	Icon = "snowflake",
	Author = "Delta Mobile",
	Folder = "MM2_Xmas_2026",
	Size = UDim2.fromOffset(530, 405),
	Theme = "Dark",
	Acrylic = false,
	SideBarWidth = 160,
	OpenButton = {
		Title = "Natal v" .. SCRIPT_VERSION,
		Icon = "snowflake",
		CornerRadius = UDim.new(0, 10),
		StrokeThickness = 1.5,
		Color = ColorSequence.new(Color3.fromRGB(220, 38, 38), Color3.fromRGB(22, 163, 74)),
	},
})

Window:Tag({ Title = "NATAL 2026", Color = Color3.fromRGB(220, 38, 38) })
Window:Tag({ Title = "v" .. SCRIPT_VERSION, Color = Color3.fromRGB(22, 163, 74) })

local FarmTab = Window:Tab({ Title = "Farm & TP", Icon = "sparkles" })
local HitboxTab = Window:Tab({ Title = "Hitbox & Y", Icon = "box" })
local VisualTab = Window:Tab({ Title = "Texturas", Icon = "sun" })
local VersionTab = Window:Tab({ Title = "Version", Icon = "git-branch" })

local statusPara = FarmTab:Paragraph({ Title = "Status", Desc = "Parado | Destino: Nenhum" })
local infoPara = FarmTab:Paragraph({ Title = "Telemetria", Desc = "Fila: 0 | Noclip: OFF | Rivals: 0" })

FarmTab:Toggle({
	Title = "Iniciar Farm (Voo + TP Real)",
	Desc = "Planeja em voo, intercepta rivais e teleporta direto nas moedas encadeadas",
	Value = false,
	Callback = function(v)
		State.Running = v
		State.Status = v and "Farm ativo" or "Parado"
		if not v then
			State.TargetText = "Nenhum"
			State.PlanText = "Fila: 0"
		end
		applyHitboxAndNoclip()
	end,
})

FarmTab:Toggle({
	Title = "TP Direto em Interceptação",
	Desc = "Se rival tiver velocidade parecida e aproximar da moeda, dá TP direto",
	Value = State.InterceptTP,
	Callback = function(v) State.InterceptTP = v end,
})

FarmTab:Slider({
	Title = "Velocidade Máxima (st/s)",
	Step = 0.5,
	Value = { Min = 15, Max = 25, Default = State.Speed },
	Callback = function(v) State.Speed = math.clamp(tonumber(v) or 25, 15, 25) end,
})

FarmTab:Slider({
	Title = "Raio de TP em Cadeia (studs)",
	Step = 0.5,
	Value = { Min = 5, Max = 22, Default = State.TPRadius },
	Callback = function(v) State.TPRadius = tonumber(v) or 12 end,
})

FarmTab:Slider({
	Title = "Moedas na Fila (TP)",
	Step = 1,
	Value = { Min = 2, Max = 8, Default = State.MaxTPChain },
	Callback = function(v) State.MaxTPChain = tonumber(v) or 4 end,
})

FarmTab:Slider({
	Title = "Raio de Cluster (studs)",
	Step = 0.5,
	Value = { Min = 5, Max = 18, Default = State.ClusterRadius },
	Callback = function(v) State.ClusterRadius = tonumber(v) or 11 end,
})

FarmTab:Toggle({
	Title = "Subsolo Inteligente (Só com Rival Perto)",
	Desc = "Evita afundar fora do mapa em escadas/andares",
	Value = State.Subterranean,
	Callback = function(v) State.Subterranean = v; applyHitboxAndNoclip() end,
})

FarmTab:Slider({
	Title = "Profundidade Subsolo (studs)",
	Step = 0.5,
	Value = { Min = 2.5, Max = 7.5, Default = State.SubDepth },
	Callback = function(v) State.SubDepth = tonumber(v) or 3.8 end,
})

HitboxTab:Slider({ Title = "Hitbox X", Step = 1, Value = { Min = 1, Max = 60, Default = State.SizeX }, Callback = function(v) State.SizeX = v; applyHitboxAndNoclip() end })
HitboxTab:Slider({ Title = "Hitbox Y", Step = 1, Value = { Min = 1, Max = 60, Default = State.SizeY }, Callback = function(v) State.SizeY = v; applyHitboxAndNoclip() end })
HitboxTab:Slider({ Title = "Hitbox Z", Step = 1, Value = { Min = 1, Max = 60, Default = State.SizeZ }, Callback = function(v) State.SizeZ = v; applyHitboxAndNoclip() end })

HitboxTab:Toggle({ Title = "HRP (Ativa Noclip)", Value = false, Callback = function(v) State.UseHRP = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Extra (WeldConstraint)", Value = false, Callback = function(v) State.UseExtra = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Corpo Proporcional", Value = false, Callback = function(v) State.UseBody = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Mostrar Caixa", Value = false, Callback = function(v) State.ShowBox = v; applyHitboxAndNoclip() end })

HitboxTab:Slider({ Title = "Offset Y", Step = 0.5, Value = { Min = -20, Max = 20, Default = State.OffsetY }, Callback = function(v) State.OffsetY = v end })
HitboxTab:Toggle({ Title = "Auto Y", Value = false, Callback = function(v) State.AutoY = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Travar Y", Value = false, Callback = function(v)
	State.LockY = v
	if v then
		local hrp = getHRP()
		State.LockedY = hrp and hrp.Position.Y or 0
	end
	applyHitboxAndNoclip()
end })

HitboxTab:Button({ Title = "Pegar Y Atual / Aplicar", Callback = function()
	local hrp = getHRP()
	if hrp then
		State.LockedY = hrp.Position.Y
		State.LockY = true
		applyHitboxAndNoclip()
	end
end })

HitboxTab:Button({ Title = "Restaurar Hitbox", Callback = function() restoreHitbox() end })

VisualTab:Button({ Title = "Sem Texturas (Claro)", Callback = function() applyTexturesOff() end })
VisualTab:Button({ Title = "Resetar Iluminação", Callback = function() resetLighting() end })

VersionTab:Paragraph({
	Title = "Versão Atual: v" .. SCRIPT_VERSION,
	Desc = "Incremento automático a cada alteração: 0 -> 0.1 -> 0.2...",
})

for _, item in ipairs(VERSION_HISTORY) do
	VersionTab:Paragraph({
		Title = "v" .. item.ver .. " • " .. item.tag,
		Desc = item.notes,
	})
end

addConn(LocalPlayer.CharacterAdded:Connect(function(char)
	State.OrigParts, State.OrigSizes, State.OrigHipHeight = {}, {}, nil
	State.RivalTracker = {}
	destroyHelpers()
	task.wait(0.35)
	captureOriginals(char)
	applyHitboxAndNoclip()
end))

if LocalPlayer.Character then captureOriginals(LocalPlayer.Character) end

addConn(RunService.Heartbeat:Connect(function(dt)
	if not State.Alive then return end
	local char, hrp, hum = getChar(), getHRP(), getHum()
	if not char or not hrp or not hum then return end

	if isNoclipActive() then
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") and d ~= State.GroundPart then d.CanCollide = false end
		end
	end

	if State.LockY and not State.Running then
		local targetY = (State.LockedY or hrp.Position.Y) + State.OffsetY
		local move = hum.MoveDirection
		local stepDt = math.min(dt, 0.05)
		local nextPos = hrp.Position + Vector3.new(move.X * State.Speed * stepDt, 0, move.Z * State.Speed * stepDt)
		setHRPPos(hrp, Vector3.new(nextPos.X, targetY, nextPos.Z))
	end

	statusPara:SetDesc(string.format("%s | Destino: %s", State.Status, State.TargetText))
	infoPara:SetDesc(string.format("%s | Noclip: %s (%s) | Rivals: %d", State.PlanText, isNoclipActive() and "ON" or "OFF", noclipReason(), State.RivalCount))
end))

local function collectCoinAt(coin, part, mapName, modeLabel, directTP)
	if not coin or not part then return false end
	local hrp, char = getHRP(), getChar()
	if not hrp or not char then return false end

	local useSub = State.Subterranean and hasNearbyRival(part.Position, 20)
	local baseY = (State.LockY and State.LockedY) or part.Position.Y
	local targetY = baseY + State.OffsetY
	local destPos = Vector3.new(part.Position.X, useSub and (targetY - State.SubDepth) or targetY, part.Position.Z)

	if directTP then
		State.Status = modeLabel
		State.TargetText = string.format("%s.%s (TP)", mapName, coin.Name)
		setHRPPos(hrp, Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + State.RiseOffset, part.Position.Z))
	else
		local speed = math.clamp(State.Speed, 15, 25)
		local dist = (destPos - hrp.Position).Magnitude
		State.Status = modeLabel
		State.TargetText = string.format("%s.%s (%.1f)", mapName, coin.Name, dist)

		local deadline = os.clock() + math.clamp(dist / speed + 1.5, 0.5, 6.0)
		while State.Running and coin.Parent and os.clock() < deadline do
			hrp = getHRP()
			if not hrp then break end
			local pNow = isCoinValid(coin)
			if not pNow then break end
			part = pNow

			if shouldInterceptTP(hrp, part.Position) then
				State.Status = "Intercept TP"
				State.TargetText = string.format("%s.%s (TP)", mapName, coin.Name)
				setHRPPos(hrp, Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + State.RiseOffset, part.Position.Z))
				break
			end

			useSub = State.Subterranean and hasNearbyRival(part.Position, 20)
			baseY = (State.LockY and State.LockedY) or part.Position.Y
			targetY = baseY + State.OffsetY
			destPos = Vector3.new(part.Position.X, useSub and (targetY - State.SubDepth) or targetY, part.Position.Z)

			local delta = destPos - hrp.Position
			local d = delta.Magnitude
			State.TargetText = string.format("%s.%s (%.1f)", mapName, coin.Name, d)

			local step = speed * 0.03
			if d <= math.max(step, 3.0) then
				setHRPPos(hrp, Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + State.RiseOffset, part.Position.Z))
				break
			end
			setHRPPos(hrp, hrp.Position + delta.Unit * step)
			task.wait(0.03)
		end
	end

	if not State.Running or not coin.Parent then return false end

	State.Status = "Coletando"
	local deadline = os.clock() + 0.24
	local collected = false

	while State.Running and coin.Parent and os.clock() < deadline do
		char, hrp = getChar(), getHRP()
		if not char or not hrp then break end
		local pNow = isCoinValid(coin)
		if not pNow then
			collected = true
			break
		end
		part = pNow

		setHRPPos(hrp, Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + State.RiseOffset, part.Position.Z))
		fireTouch(part, hrp)
		if State.ExtraPart then fireTouch(part, State.ExtraPart) end
		if State.UseBody then
			for _, child in ipairs(char:GetChildren()) do
				if child:IsA("BasePart") then fireTouch(part, child) end
			end
		end
		task.wait(0.035)
	end

	if coin.Parent and not collected and isCoinValid(coin) then
		State.Cooldowns[coin] = os.clock() + 0.4
	end
	return collected
end

local farmThread = task.spawn(function()
	while State.Alive do
		if not State.Running then
			task.wait(0.1)
			continue
		end
		local hrp = getHRP()
		if not hrp then
			task.wait(0.15)
			continue
		end

		local plan = planRouteFrom(hrp.Position, false)
		if #plan == 0 then
			plan = planRouteFrom(hrp.Position, true)
		end

		if #plan == 0 then
			State.Status = "Buscando moedas"
			State.TargetText = "Nenhum"
			State.PlanText = "Fila: 0"
			task.wait(0.1)
			continue
		end

		State.PlanText = string.format("Fila: %d", #plan)

		for idx, item in ipairs(plan) do
			if not State.Running then break end
			local pNow = isCoinValid(item.coin)
			if not pNow then continue end

			local mapName = (item.coin.Parent and item.coin.Parent.Parent and item.coin.Parent.Parent.Name) or "Mapa"
			local isDirectTP = idx > 1
			local modeLabel = isDirectTP and ("TP " .. idx .. "/" .. #plan) or "Voando"

			collectCoinAt(item.coin, pNow, mapName, modeLabel, isDirectTP)
			State.PlanText = string.format("Fila: %d", math.max(#plan - idx, 0))
		end
	end
end)

_G.__MM2_XMAS_CLEANUP = function()
	State.Alive = false
	State.Running = false
	pcall(function() task.cancel(farmThread) end)
	for _, c in ipairs(State.Connections) do pcall(function() c:Disconnect() end) end
	table.clear(State.Connections)
	restoreHitbox()
	pcall(function() Window:Destroy() end)
end
