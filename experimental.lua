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

local SCRIPT_VERSION = "0.3Experimental-Hybrid.2"
local STABLE_RAW_URL = "https://raw.githubusercontent.com/sneak-peaks/mm/refs/heads/main/index.lua"

local VERSION_HISTORY = {
	{
		ver = "0.3Experimental-Hybrid.2",
		tag = "TP Curto Real + Re-alvo",
		notes = "Corrige TP de cadeia travado por dt, troca de alvo ao detectar moeda mais perto e reforça toque na coleta.",
	},
	{
		ver = "0.3Experimental-Hybrid",
		tag = "Align + TP Orçamento",
		notes = "Versão anterior com filtro de janela excessivo.",
	},
}

local State = {
	Running = false,
	Speed = 24.5,
	TPRadius = 11.0,
	OpportunityRadius = 9.0,
	MaxTPChain = 5,
	ClusterRadius = 12.0,
	TPCooldown = 0.14,
	LastTPTime = 0,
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
	OrigParts = {},
	OrigSizes = {},
	OrigHipHeight = nil,
	OrigLighting = nil,
	ExtraPart = nil,
	ExtraWeld = nil,
	GroundPart = nil,
	GroundWeld = nil,
	RootAttachment = nil,
	AlignPos = nil,
	AlignAnchor = nil,
	Connections = {},
	Alive = true,
	CacheTime = 0,
	CachedCoins = {},
	LastCleanup = 0,
}

local function addConn(conn) if conn then table.insert(State.Connections, conn) end; return conn end
local function getChar() return LocalPlayer.Character end
local function getHRP(c) c = c or getChar(); return c and c:FindFirstChild("HumanoidRootPart") end
local function getHum(c) c = c or getChar(); return c and c:FindFirstChildOfClass("Humanoid") end
local function isNoclipActive() return State.Running or State.UseHRP or State.Subterranean end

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

local function destroyAlign()
	if State.AlignPos then pcall(function() State.AlignPos:Destroy() end); State.AlignPos = nil end
	if State.RootAttachment then pcall(function() State.RootAttachment:Destroy() end); State.RootAttachment = nil end
	if State.AlignAnchor then pcall(function() State.AlignAnchor:Destroy() end); State.AlignAnchor = nil end
end

local function destroyHelpers()
	for _, inst in ipairs({ State.ExtraWeld, State.ExtraPart, State.GroundWeld, State.GroundPart }) do
		if inst then pcall(function() inst:Destroy() end) end
	end
	State.ExtraWeld, State.ExtraPart, State.GroundWeld, State.GroundPart = nil, nil, nil, nil
	destroyAlign()
end

local function ensureAlign(hrp, pos)
	if not hrp then return end
	if not State.AlignAnchor or not State.AlignAnchor.Parent then
		local anchor = Instance.new("Part")
		anchor.Name = "ExpAlignTarget"
		anchor.Anchored, anchor.CanCollide, anchor.CanTouch, anchor.CanQuery = true, false, false, false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.CFrame = CFrame.new(pos)
		anchor.Parent = workspace

		local attTarget = Instance.new("Attachment")
		attTarget.Parent = anchor

		local attRoot = Instance.new("Attachment")
		attRoot.Parent = hrp

		local align = Instance.new("AlignPosition")
		align.Mode = Enum.PositionAlignmentMode.TwoAttachment
		align.Attachment0, align.Attachment1 = attRoot, attTarget
		align.RigidityEnabled = false
		align.MaxForce = 95000
		align.Responsiveness = 75
		align.MaxVelocity = math.clamp(State.Speed, 15, 24.5)
		align.Parent = hrp

		State.AlignAnchor, State.RootAttachment, State.AlignPos = anchor, attRoot, align
	else
		State.AlignAnchor.CFrame = CFrame.new(pos)
		if State.AlignPos then
			State.AlignPos.MaxVelocity = math.clamp(State.Speed, 15, 24.5)
			State.AlignPos.Enabled = true
		end
	end
end

local function setAlignEnabled(enabled)
	if State.AlignPos then State.AlignPos.Enabled = enabled end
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

	if State.UseExtra then ensureExtra(char, hrp)
	elseif State.ExtraPart then pcall(function() State.ExtraPart:Destroy() end); State.ExtraPart, State.ExtraWeld = nil, nil end

	for part, origSize in pairs(State.OrigSizes) do
		if part and part.Parent and part ~= hrp and part:IsA("BasePart") then
			part.Size = State.UseBody and (origSize * math.clamp(math.max(State.SizeX, State.SizeZ) / 8, 1, 3.5)) or origSize
		end
	end

	if State.AutoY or State.LockY then ensureGround(char, hrp)
	elseif State.GroundPart then pcall(function() State.GroundPart:Destroy() end); State.GroundPart, State.GroundWeld = nil, nil end

	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then
			if d == State.ExtraPart then d.CanCollide, d.CanTouch = false, true
			elseif d == State.GroundPart then d.CanCollide = (not noclip) and State.AutoY
			else d.CanCollide = (not noclip) and (State.OrigParts[d] == true); d.CanTouch = true end
		end
	end
	if not noclip and State.OrigHipHeight then hum.HipHeight = State.OrigHipHeight end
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
		if part and part.Parent and part:IsA("BasePart") then part.CanCollide, part.CanTouch = col, true end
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

local function pruneCooldowns()
	local now = os.clock()
	if now - State.LastCleanup < 4.0 then return end
	State.LastCleanup = now
	for coin, exp in pairs(State.Cooldowns) do
		if not coin.Parent or now >= exp then State.Cooldowns[coin] = nil end
	end
end

local function refreshCoinsCache(force)
	local now = os.clock()
	if not force and (now - State.CacheTime < 0.06) and #State.CachedCoins > 0 then return State.CachedCoins end
	local out = {}
	for _, obj in ipairs(workspace:GetDescendants()) do
		if obj.Name == "CoinContainer" then
			for _, coin in ipairs(obj:GetChildren()) do
				if coin.Name == "Coin_Server" then table.insert(out, coin) end
			end
		end
	end
	State.CachedCoins, State.CacheTime = out, now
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
			if rhrp and (rhrp.Position - pos).Magnitude <= radius then return true end
		end
	end
	return false
end

local function findCloserCoin(myPos, currentCoin, maxDist)
	local bestCoin, bestPart, bestD = nil, nil, maxDist
	for _, coin in ipairs(refreshCoinsCache(false)) do
		if coin ~= currentCoin then
			local part = isCoinValid(coin)
			if part then
				local d = (part.Position - myPos).Magnitude
				if d < bestD then bestD, bestCoin, bestPart = d, coin, part end
			end
		end
	end
	return bestCoin, bestPart, bestD
end

local function planRouteFrom(originPos, forceRefresh)
	local candidates, rivals = {}, getRivals()
	local speed = math.clamp(State.Speed, 15, 24.5)
	for _, coin in ipairs(refreshCoinsCache(forceRefresh)) do
		local part = isCoinValid(coin)
		if part then table.insert(candidates, { coin = coin, part = part, pos = part.Position }) end
	end
	local bestItem, bestScore = nil, math.huge
	for i, item in ipairs(candidates) do
		local dist = (item.pos - originPos).Magnitude
		local myETA = dist / speed
		local neighbors = 0
		for j, other in ipairs(candidates) do
			if i ~= j and (other.pos - item.pos).Magnitude <= State.ClusterRadius then neighbors += 1 end
		end
		local penalty = 0
		for _, rhrp in ipairs(rivals) do
			local rETA = (item.pos - rhrp.Position).Magnitude / 20
			if rETA < myETA + 0.2 then penalty += (myETA - rETA + 0.35) * 16 end
		end
		local score = dist + penalty - math.min(neighbors, 6) * 7.5
		if score < bestScore then bestScore, bestItem = score, item end
	end
	if not bestItem then return {} end

	local plan, used, anchorPos = { bestItem }, { [bestItem.coin] = true }, bestItem.pos
	while #plan < State.MaxTPChain do
		local nextBest, nextDist = nil, State.TPRadius
		for _, item in ipairs(candidates) do
			if not used[item.coin] then
				local d = (item.pos - anchorPos).Magnitude
				if d <= nextDist then nextDist, nextBest = d, item end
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
		pcall(firetouchinterest, a, b, 0); pcall(firetouchinterest, b, a, 0)
		pcall(firetouchinterest, a, b, 1); pcall(firetouchinterest, b, a, 1)
	end
end

local function canShortTP(hrp, destPos)
	local now = os.clock()
	if (now - State.LastTPTime) < State.TPCooldown then return false end
	local dx = destPos.X - hrp.Position.X
	local dz = destPos.Z - hrp.Position.Z
	return math.sqrt(dx * dx + dz * dz) <= State.TPRadius
end

local function doShortTP(hrp, destPos)
	setAlignEnabled(false)
	hrp.Anchored = false
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hrp.CFrame = CFrame.new(destPos) * hrp.CFrame.Rotation
	State.LastTPTime = os.clock()
end

local function applyTexturesOff()
	if not State.OrigLighting then
		State.OrigLighting = {
			Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
			Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient, GlobalShadows = Lighting.GlobalShadows,
		}
	end
	Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd = 2, 14, 100000
	Lighting.Ambient, Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 150), Color3.fromRGB(150, 150, 150)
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
	Title = "MM2 Natal 2026 • " .. SCRIPT_VERSION,
	Icon = "flask-conical",
	Author = "Delta Mobile",
	Folder = "MM2_Xmas_2026",
	Size = UDim2.fromOffset(535, 410),
	Theme = "Dark",
	Acrylic = false,
	SideBarWidth = 165,
})

local FarmTab = Window:Tab({ Title = "Farm & Hybrid", Icon = "sparkles" })
local HitboxTab = Window:Tab({ Title = "Hitbox & Y", Icon = "box" })
local VisualTab = Window:Tab({ Title = "Texturas", Icon = "sun" })
local VersionTab = Window:Tab({ Title = "Version Experimental", Icon = "flask-conical" })

local statusPara = FarmTab:Paragraph({ Title = "Status", Desc = "Parado | Destino: Nenhum" })
local infoPara = FarmTab:Paragraph({ Title = "Telemetria", Desc = "Fila: 0 | Noclip: OFF | Rivals: 0" })

FarmTab:Toggle({
	Title = "Iniciar Farm (Align + TP Curto)",
	Value = false,
	Callback = function(v)
		State.Running = v
		State.Status = v and "Farm ativo" or "Parado"
		if not v then setAlignEnabled(false); State.TargetText = "Nenhum"; State.PlanText = "Fila: 0" end
		applyHitboxAndNoclip()
	end,
})

FarmTab:Slider({ Title = "Velocidade Align (st/s)", Step = 0.5, Value = { Min = 15, Max = 24.5, Default = State.Speed }, Callback = function(v) State.Speed = math.clamp(tonumber(v) or 24.5, 15, 24.5) end })
FarmTab:Slider({ Title = "Raio TP Curto (studs)", Step = 0.5, Value = { Min = 5, Max = 16, Default = State.TPRadius }, Callback = function(v) State.TPRadius = tonumber(v) or 11.0 end })
FarmTab:Slider({ Title = "Raio Re-alvo (studs)", Step = 0.5, Value = { Min = 4, Max = 14, Default = State.OpportunityRadius }, Callback = function(v) State.OpportunityRadius = tonumber(v) or 9.0 end })
FarmTab:Slider({ Title = "Cooldown TP (s)", Step = 0.02, Value = { Min = 0.06, Max = 0.4, Default = State.TPCooldown }, Callback = function(v) State.TPCooldown = tonumber(v) or 0.14 end })
FarmTab:Toggle({ Title = "Subsolo Inteligente", Value = State.Subterranean, Callback = function(v) State.Subterranean = v; applyHitboxAndNoclip() end })

HitboxTab:Slider({ Title = "Hitbox X", Step = 1, Value = { Min = 1, Max = 60, Default = State.SizeX }, Callback = function(v) State.SizeX = v; applyHitboxAndNoclip() end })
HitboxTab:Slider({ Title = "Hitbox Y", Step = 1, Value = { Min = 1, Max = 60, Default = State.SizeY }, Callback = function(v) State.SizeY = v; applyHitboxAndNoclip() end })
HitboxTab:Slider({ Title = "Hitbox Z", Step = 1, Value = { Min = 1, Max = 60, Default = State.SizeZ }, Callback = function(v) State.SizeZ = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "HRP (Ativa Noclip)", Value = false, Callback = function(v) State.UseHRP = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Extra (WeldConstraint)", Value = false, Callback = function(v) State.UseExtra = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Corpo Proporcional", Value = false, Callback = function(v) State.UseBody = v; applyHitboxAndNoclip() end })
HitboxTab:Toggle({ Title = "Mostrar Caixa", Value = false, Callback = function(v) State.ShowBox = v; applyHitboxAndNoclip() end })
HitboxTab:Button({ Title = "Restaurar Hitbox", Callback = function() restoreHitbox() end })

VisualTab:Button({ Title = "Sem Texturas (Claro)", Callback = function() applyTexturesOff() end })
VisualTab:Button({ Title = "Resetar Iluminação", Callback = function() resetLighting() end })

VersionTab:Paragraph({ Title = "Ramo Experimental: " .. SCRIPT_VERSION, Desc = "AlignPosition no trajeto + TP curto real em cadeia." })
for _, item in ipairs(VERSION_HISTORY) do
	VersionTab:Paragraph({ Title = item.ver .. " • " .. item.tag, Desc = item.notes })
end
VersionTab:Button({
	Title = "Voltar para 0.3stable (Raw)",
	Callback = function()
		if STABLE_RAW_URL == "" then return end
		pcall(function() loadstring(game:HttpGet(STABLE_RAW_URL .. "?t=" .. tostring(os.time())))() end)
	end,
})

addConn(LocalPlayer.CharacterAdded:Connect(function(char)
	State.OrigParts, State.OrigSizes, State.OrigHipHeight = {}, {}, nil
	destroyHelpers()
	task.wait(0.35)
	captureOriginals(char)
	applyHitboxAndNoclip()
end))

if LocalPlayer.Character then captureOriginals(LocalPlayer.Character) end

addConn(RunService.Heartbeat:Connect(function()
	if not State.Alive then return end
	local char, hrp = getChar(), getHRP()
	if not char or not hrp then return end
	if isNoclipActive() then
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") and d ~= State.GroundPart then d.CanCollide = false end
		end
	end
	statusPara:SetDesc(string.format("%s | Destino: %s", State.Status, State.TargetText))
	infoPara:SetDesc(string.format("%s | Noclip: %s (%s) | Rivals: %d", State.PlanText, isNoclipActive() and "ON" or "OFF", noclipReason(), State.RivalCount))
end))

local function touchCoinBrief(coin, part)
	local char, hrp = getChar(), getHRP()
	if not char or not hrp or not coin or not part then return false end
	local deadline = os.clock() + 0.22
	local collected = false
	while State.Running and coin.Parent and os.clock() < deadline do
		char, hrp = getChar(), getHRP()
		if not char or not hrp then break end
		local pNow = isCoinValid(coin)
		if not pNow then collected = true; break end
		part = pNow
		local goal = Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + State.RiseOffset, part.Position.Z)
		ensureAlign(hrp, goal)
		fireTouch(part, hrp)
		if State.ExtraPart then fireTouch(part, State.ExtraPart) end
		if State.UseBody then
			for _, child in ipairs(char:GetChildren()) do
				if child:IsA("BasePart") then fireTouch(part, child) end
			end
		end
		task.wait(0.03)
	end
	if coin.Parent and not collected and isCoinValid(coin) then State.Cooldowns[coin] = os.clock() + 0.35 end
	return collected
end

local function collectCoinHybrid(coin, part, mapName, modeLabel, allowTP)
	if not coin or not part then return false end
	local hrp = getHRP()
	if not hrp then return false end

	local speed = math.clamp(State.Speed, 15, 24.5)
	local useSub = State.Subterranean and hasNearbyRival(part.Position, 20)
	local collectPos = Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + State.RiseOffset, part.Position.Z)
	local destPos = Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + (useSub and -State.SubDepth or State.RiseOffset), part.Position.Z)

	if allowTP and canShortTP(hrp, collectPos) then
		State.Status = "TP " .. modeLabel
		State.TargetText = string.format("%s.%s (TP)", mapName, coin.Name)
		doShortTP(hrp, collectPos)
	else
		ensureAlign(hrp, destPos)
		local dist = (destPos - hrp.Position).Magnitude
		local deadline = os.clock() + math.clamp(dist / speed + 1.5, 0.4, 6.0)
		while State.Running and coin.Parent and os.clock() < deadline do
			hrp = getHRP()
			if not hrp then break end
			local pNow = isCoinValid(coin)
			if not pNow then break end
			part = pNow

			local curDist = (part.Position - hrp.Position).Magnitude
			local closerCoin, closerPart, closerDist = findCloserCoin(hrp.Position, coin, math.min(curDist * 0.75, State.OpportunityRadius))
			if closerCoin and closerPart and closerDist < curDist - 1.5 then
				coin, part = closerCoin, closerPart
				State.Status = "Re-alvo"
			end

			useSub = State.Subterranean and hasNearbyRival(part.Position, 20)
			destPos = Vector3.new(part.Position.X, part.Position.Y + State.OffsetY + (useSub and -State.SubDepth or State.RiseOffset), part.Position.Z)
			ensureAlign(hrp, destPos)

			local d = (destPos - hrp.Position).Magnitude
			State.Status = modeLabel
			State.TargetText = string.format("%s.%s (%.1f)", mapName, coin.Name, d)
			if d <= 3.6 then break end
			task.wait(0.025)
		end
	end

	if not State.Running or not coin.Parent then return false end
	State.Status = "Coletando"
	return touchCoinBrief(coin, part)
end

local farmThread = task.spawn(function()
	while State.Alive do
		pruneCooldowns()
		if not State.Running then setAlignEnabled(false); task.wait(0.12); continue end
		local hrp = getHRP()
		if not hrp then task.wait(0.15); continue end

		local plan = planRouteFrom(hrp.Position, false)
		if #plan == 0 then plan = planRouteFrom(hrp.Position, true) end
		if #plan == 0 then State.Status = "Buscando moedas"; State.TargetText = "Nenhum"; State.PlanText = "Fila: 0"; task.wait(0.12); continue end

		State.PlanText = "Fila: " .. #plan
		for idx, item in ipairs(plan) do
			if not State.Running then break end
			local pNow = isCoinValid(item.coin)
			if not pNow then continue end
			local mapName = (item.coin.Parent and item.coin.Parent.Parent and item.coin.Parent.Parent.Name) or "Mapa"
			collectCoinHybrid(item.coin, pNow, mapName, idx .. "/" .. #plan, idx > 1)
			State.PlanText = "Fila: " .. math.max(#plan - idx, 0)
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
