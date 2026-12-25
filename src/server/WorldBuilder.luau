--!strict

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)

local WorldBuilder = {}

export type CheckpointInfo = {
	stage: number,
	part: BasePart,
	spawnCFrame: CFrame,
}

export type WorldHandle = {
	rootFolder: Folder,
	lobbySpawnCFrame: CFrame,
	checkpoints: { [number]: CheckpointInfo },
	finishPortalPart: BasePart,
	celebrateFinish: () -> (),
	stopAnimations: () -> (),
}

type MovingEntry = {
	part: BasePart,
	basePos: Vector3,
	offset: Vector3,
	speed: number,
	phase: number,
	isPlatform: boolean,
	lastPos: Vector3,
}

type Cursor = {
	frontZ: number,
	topY: number,
	x: number,
}

local PLATFORM_THICKNESS = 2

local function makePart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame?,
	Position: Vector3?,
	Color: Color3,
	Material: Enum.Material?,
	Transparency: number?,
	CanCollide: boolean?,
	CanTouch: boolean?,
	CanQuery: boolean?,
	CastShadow: boolean?,
	Parent: Instance,
}): Part
	local part = Instance.new("Part")
	part.Name = props.Name
	part.Anchored = true
	part.Size = props.Size
	if props.CFrame then
		part.CFrame = props.CFrame
	elseif props.Position then
		part.Position = props.Position
	end
	part.Color = props.Color
	part.Material = props.Material or Enum.Material.SmoothPlastic
	part.Transparency = props.Transparency or 0
	part.CanCollide = if props.CanCollide ~= nil then props.CanCollide else true
	part.CanTouch = if props.CanTouch ~= nil then props.CanTouch else true
	part.CanQuery = if props.CanQuery ~= nil then props.CanQuery else true
	part.CastShadow = if props.CastShadow ~= nil then props.CastShadow else false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = props.Parent
	return part
end

local function setupLighting(): ()
	Lighting.ClockTime = 0
	Lighting.Brightness = 1.65
	Lighting.Ambient = Color3.fromRGB(40, 50, 82)
	Lighting.OutdoorAmbient = Color3.fromRGB(52, 66, 108)
	Lighting.EnvironmentDiffuseScale = 0.65
	Lighting.EnvironmentSpecularScale = 0.85
	Lighting.FogStart = 240
	Lighting.FogEnd = 980
	Lighting.FogColor = Color3.fromRGB(8, 12, 26)
	Lighting.GlobalShadows = true

	-- Remove existing procedural post effects on rebuild
	for _, child in Lighting:GetChildren() do
		if child:GetAttribute("ShiftRunManaged") == true then
			child:Destroy()
		end
	end

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Name = "ShiftRunAtmosphere"
	atmosphere.Density = 0.22
	atmosphere.Offset = 0.28
	atmosphere.Color = Color3.fromRGB(16, 28, 58)
	atmosphere.Decay = Color3.fromRGB(36, 14, 54)
	atmosphere.Glare = 0.14
	atmosphere.Haze = 1.1
	atmosphere:SetAttribute("ShiftRunManaged", true)
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "ShiftRunBloom"
	bloom.Intensity = 0.42
	bloom.Size = 18
	bloom.Threshold = 1.15
	bloom:SetAttribute("ShiftRunManaged", true)
	bloom.Parent = Lighting

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "ShiftRunColorCorrection"
	cc.Brightness = 0.04
	cc.Contrast = 0.12
	cc.Saturation = 0.14
	cc.TintColor = Color3.fromRGB(238, 244, 255)
	cc:SetAttribute("ShiftRunManaged", true)
	cc.Parent = Lighting
end

local function addSurfaceSign(
	parent: BasePart,
	face: Enum.NormalId,
	text: string,
	subText: string?,
	accentColor: Color3
): ()
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 36
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Parent = parent

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(10, 14, 26)
	bg.BackgroundTransparency = 0.15
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.Text = text
	label.TextColor3 = accentColor
	label.TextScaled = true
	if subText and subText ~= "" then
		label.Size = UDim2.new(0.92, 0, 0.56, 0)
		label.Position = UDim2.new(0.04, 0, 0.08, 0)

		local sub = Instance.new("TextLabel")
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.GothamBold
		sub.Text = subText
		sub.TextColor3 = Constants.Colors.TextPrimary
		sub.TextScaled = true
		sub.Size = UDim2.new(0.88, 0, 0.28, 0)
		sub.Position = UDim2.new(0.06, 0, 0.64, 0)
		sub.Parent = bg
	else
		label.Size = UDim2.new(0.92, 0, 0.72, 0)
		label.Position = UDim2.new(0.04, 0, 0.14, 0)
	end
	label.Parent = bg
end

local function createPlatform(
	name: string,
	centerTopPos: Vector3,
	size: Vector3,
	kind: "neutral" | "cyan" | "magenta",
	parent: Instance
): Part
	local partCenter = Vector3.new(centerTopPos.X, centerTopPos.Y - size.Y * 0.5, centerTopPos.Z)

	if kind == "neutral" then
		local deck = makePart({
			Name = name,
			Size = size,
			Position = partCenter,
			Color = Constants.Colors.NeutralDeck,
			Material = Enum.Material.SmoothPlastic,
			Parent = parent,
		})

		-- Sleek glowing side edge trims for readability in dark skybox
		local trimColor = Constants.Colors.NeutralTrim
		for _, side in { -1, 1 } do
			makePart({
				Name = name .. "_EdgeTrim",
				Size = Vector3.new(0.28, 0.22, size.Z),
				Position = Vector3.new(
					partCenter.X + side * (size.X * 0.5 - 0.14),
					centerTopPos.Y + 0.02,
					partCenter.Z
				),
				Color = trimColor,
				Material = Enum.Material.Neon,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				Parent = deck,
			})
		end

		return deck
	end

	local isCyan = (kind == "cyan")
	local color = if isCyan then Constants.Colors.Cyan else Constants.Colors.Magenta
	local tag = if isCyan then Constants.Tags.PHASE_CYAN else Constants.Tags.PHASE_MAGENTA

	local platform = makePart({
		Name = name,
		Size = size,
		Position = partCenter,
		Color = color,
		Material = Enum.Material.Glass,
		Transparency = Constants.PlatformVisuals.SOLID_TRANSPARENCY,
		Parent = parent,
	})

	local outline = Instance.new("SelectionBox")
	outline.Name = "PhaseOutline"
	outline.Adornee = platform
	outline.Color3 = color
	outline.LineThickness = Constants.PlatformVisuals.OUTLINE_SOLID_THICKNESS
	outline.Transparency = Constants.PlatformVisuals.OUTLINE_SOLID_TRANSPARENCY
	outline.SurfaceColor3 = color
	outline.SurfaceTransparency = Constants.PlatformVisuals.OUTLINE_SOLID_SURFACE
	outline.Parent = platform

	CollectionService:AddTag(platform, tag)
	return platform
end

local function advanceZ(cursor: Cursor, gap: number, deltaY: number, width: number, depth: number, xOverride: number?): (Vector3, Cursor)
	local targetX = if xOverride ~= nil then xOverride else cursor.x
	local topY = cursor.topY + deltaY
	local centerZ = cursor.frontZ - gap - depth * 0.5
	local newCursor: Cursor = {
		frontZ = centerZ - depth * 0.5,
		topY = topY,
		x = targetX,
	}
	return Vector3.new(targetX, topY, centerZ), newCursor
end

local function createShard(shardCounter: { value: number }, pos: Vector3, isBonus: boolean, parent: Instance): Part
	shardCounter.value += 1
	local shardId = string.format("shard_%03d", shardCounter.value)
	local color = if isBonus then Constants.Colors.BonusShard else Constants.Colors.Shard
	local size = if isBonus then Vector3.new(2.0, 2.0, 2.0) else Vector3.new(1.55, 1.55, 1.55)

	local shard = makePart({
		Name = shardId,
		Size = size,
		CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(45), math.rad(45), 0),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanTouch = true,
		CanQuery = false,
		Parent = parent,
	})

	shard:SetAttribute("ShardId", shardId)
	shard:SetAttribute("Value", if isBonus then Constants.BONUS_SHARD_VALUE else Constants.SHARD_VALUE)
	shard:SetAttribute("IsBonus", isBonus)
	shard:SetAttribute("BaseY", pos.Y)

	local light = Instance.new("PointLight")
	light.Color = color
	light.Brightness = if isBonus then 2.4 else 1.7
	light.Range = if isBonus then 12 else 9
	light.Parent = shard

	CollectionService:AddTag(shard, Constants.Tags.SHARD)
	return shard
end

local function createJumpPad(name: string, centerTopPos: Vector3, width: number, depth: number, parent: Instance): Part
	local base = makePart({
		Name = name,
		Size = Vector3.new(width, 0.9, depth),
		Position = Vector3.new(centerTopPos.X, centerTopPos.Y + 0.45, centerTopPos.Z),
		Color = Constants.Colors.JumpPad,
		Material = Enum.Material.Neon,
		CanCollide = true,
		CanTouch = true,
		Parent = parent,
	})
	base:SetAttribute("Power", Constants.JUMP_PAD_POWER)

	local frame = Instance.new("SelectionBox")
	frame.Adornee = base
	frame.Color3 = Color3.fromRGB(220, 255, 175)
	frame.LineThickness = 0.06
	frame.Transparency = 0.1
	frame.Parent = base

	local light = Instance.new("PointLight")
	light.Color = Constants.Colors.JumpPad
	light.Brightness = 2.0
	light.Range = 14
	light.Parent = base

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(Constants.Colors.JumpPad, Color3.fromRGB(255, 255, 255))
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.45, 0.85)
	emitter.Speed = NumberRange.new(8, 16)
	emitter.Rate = 18
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.SpreadAngle = Vector2.new(8, 8)
	emitter.Parent = base

	CollectionService:AddTag(base, Constants.Tags.JUMP_PAD)
	return base
end

local function createHazardBar(
	movingList: { MovingEntry },
	name: string,
	basePos: Vector3,
	size: Vector3,
	offset: Vector3,
	speed: number,
	phase: number,
	parent: Instance
): Part
	local bar = makePart({
		Name = name,
		Size = size,
		Position = basePos,
		Color = Constants.Colors.Hazard,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanTouch = true,
		CanQuery = false,
		Parent = parent,
	})

	local outline = Instance.new("SelectionBox")
	outline.Adornee = bar
	outline.Color3 = Constants.Colors.HazardCore
	outline.LineThickness = 0.04
	outline.Transparency = 0.15
	outline.Parent = bar

	local light = Instance.new("PointLight")
	light.Color = Constants.Colors.Hazard
	light.Brightness = 1.6
	light.Range = 11
	light.Parent = bar

	CollectionService:AddTag(bar, Constants.Tags.HAZARD)

	table.insert(movingList, {
		part = bar,
		basePos = basePos,
		offset = offset,
		speed = speed,
		phase = phase,
		isPlatform = false,
		lastPos = basePos,
	})

	return bar
end

local function createPhaseGate(centerTopPos: Vector3, spanWidth: number, height: number, kind: "cyan" | "magenta", parent: Instance): ()
	local color = if kind == "cyan" then Constants.Colors.Cyan else Constants.Colors.Magenta
	local half = spanWidth * 0.5
	for _, side in { -1, 1 } do
		makePart({
			Name = "PhaseGatePillar",
			Size = Vector3.new(0.65, height, 0.65),
			Position = Vector3.new(centerTopPos.X + side * half, centerTopPos.Y + height * 0.5, centerTopPos.Z),
			Color = color,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Parent = parent,
		})
	end
	makePart({
		Name = "PhaseGateTop",
		Size = Vector3.new(spanWidth + 0.65, 0.65, 0.65),
		Position = Vector3.new(centerTopPos.X, centerTopPos.Y + height, centerTopPos.Z),
		Color = color,
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		Parent = parent,
	})
end

local function createCheckpoint(
	checkpoints: { [number]: CheckpointInfo },
	stageNum: number,
	subtitle: string,
	centerTopPos: Vector3,
	parent: Instance
): Cursor
	local padW = 16
	local padD = 14
	local pad = createPlatform(string.format("Checkpoint_%02d", stageNum), centerTopPos, Vector3.new(padW, PLATFORM_THICKNESS, padD), "neutral", parent)
	pad:SetAttribute("Stage", stageNum)

	-- Subtle indicator trim strip along the top pad perimeter
	local indicator = makePart({
		Name = "CheckpointIndicator",
		Size = Vector3.new(padW - 1.2, 0.16, padD - 1.2),
		Position = Vector3.new(centerTopPos.X, centerTopPos.Y + 0.04, centerTopPos.Z),
		Color = Constants.Colors.CheckpointIdle,
		Material = Enum.Material.Neon,
		Transparency = 0.55,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		Parent = pad,
	})
	indicator:SetAttribute("IsCheckpointGlow", true)

	-- Archway gantry
	local archHeight = 11.5
	local halfW = padW * 0.5 - 0.8
	local accent = if stageNum % 2 == 1 then Constants.Colors.Cyan else Constants.Colors.Magenta

	for _, side in { -1, 1 } do
		makePart({
			Name = string.format("CP%02d_Pillar", stageNum),
			Size = Vector3.new(1.2, archHeight, 1.4),
			Position = Vector3.new(centerTopPos.X + side * halfW, centerTopPos.Y + archHeight * 0.5, centerTopPos.Z),
			Color = Constants.Colors.NeutralPillar,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = true,
			Parent = parent,
		})
		makePart({
			Name = string.format("CP%02d_Strip", stageNum),
			Size = Vector3.new(0.28, archHeight - 0.8, 0.3),
			Position = Vector3.new(
				centerTopPos.X + side * (halfW - 0.62),
				centerTopPos.Y + archHeight * 0.5,
				centerTopPos.Z
			),
			Color = accent,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Parent = parent,
		})
	end

	local crossbar = makePart({
		Name = string.format("CP%02d_Sign", stageNum),
		Size = Vector3.new(padW, 3.0, 1.3),
		Position = Vector3.new(centerTopPos.X, centerTopPos.Y + archHeight + 1.1, centerTopPos.Z),
		Color = Constants.Colors.NeutralPillar,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
		CanQuery = false,
		Parent = parent,
	})

	local title = string.format("STAGE %02d", stageNum)
	addSurfaceSign(crossbar, Enum.NormalId.Back, title, subtitle, accent)
	addSurfaceSign(crossbar, Enum.NormalId.Front, title, subtitle, accent)

	local light = Instance.new("PointLight")
	light.Color = accent
	light.Brightness = 1.6
	light.Range = 22
	light.Parent = crossbar

	local spawnCFrame = CFrame.lookAt(
		Vector3.new(centerTopPos.X, centerTopPos.Y + 4.5, centerTopPos.Z),
		Vector3.new(centerTopPos.X, centerTopPos.Y + 4.5, centerTopPos.Z - 20)
	)
	pad:SetAttribute("SpawnCFrame", spawnCFrame)

	CollectionService:AddTag(pad, Constants.Tags.CHECKPOINT)
	checkpoints[stageNum] = {
		stage = stageNum,
		part = pad,
		spawnCFrame = spawnCFrame,
	}

	return {
		frontZ = centerTopPos.Z - padD * 0.5,
		topY = centerTopPos.Y,
		x = centerTopPos.X,
	}
end

local function buildSkylineBackdrop(parent: Instance): ()
	local backdrop = Instance.new("Folder")
	backdrop.Name = "CyberSkyline"
	backdrop.Parent = parent

	-- Distant energy void floor plane far below kill-height for sci-fi depth
	local floor = makePart({
		Name = "HorizonAbyss",
		Size = Vector3.new(1400, 1, 2200),
		Position = Vector3.new(0, -88, -560),
		Color = Color3.fromRGB(6, 10, 22),
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
		CanTouch = false,
		CanQuery = false,
		Parent = backdrop,
	})
	floor.Transparency = 0.08

	-- Subtle neon grid guide lines along Z far below course
	for i = -5, 5 do
		makePart({
			Name = "GridLineZ",
			Size = Vector3.new(0.9, 0.2, 1800),
			Position = Vector3.new(i * 65, -87.3, -520),
			Color = if i % 2 == 0 then Constants.Colors.CyanDeep else Constants.Colors.MagentaDeep,
			Material = Enum.Material.Neon,
			Transparency = 0.55,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Parent = backdrop,
		})
	end

	-- Distant glowing towers flanking the course on left & right
	local rng = Random.new(2026)
	for i = 0, 24 do
		local z = 40 - i * 48
		for _, side in { -1, 1 } do
			local distX = side * rng:NextNumber(85, 190)
			local w = rng:NextNumber(18, 42)
			local d = rng:NextNumber(18, 40)
			local h = rng:NextNumber(90, 240)
			local baseY = -88
			local towerColor = Color3.fromRGB(11, 15, 28)
			local accent = if (i + (if side > 0 then 1 else 0)) % 2 == 0
				then Constants.Colors.Cyan
				else Constants.Colors.Magenta

			makePart({
				Name = "SkyTower",
				Size = Vector3.new(w, h, d),
				Position = Vector3.new(distX, baseY + h * 0.5, z),
				Color = towerColor,
				Material = Enum.Material.SmoothPlastic,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				Parent = backdrop,
			})

			-- Vertical neon edge strip facing the obby
			makePart({
				Name = "SkyTowerStrip",
				Size = Vector3.new(0.9, h * 0.85, 0.9),
				Position = Vector3.new(distX - side * (w * 0.5 + 0.2), baseY + h * 0.5, z),
				Color = accent,
				Material = Enum.Material.Neon,
				Transparency = 0.3,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				Parent = backdrop,
			})

			-- Top beacon cap
			makePart({
				Name = "SkyTowerCap",
				Size = Vector3.new(w + 1, 1.4, d + 1),
				Position = Vector3.new(distX, baseY + h + 0.5, z),
				Color = accent,
				Material = Enum.Material.Neon,
				Transparency = 0.45,
				CanCollide = false,
				CanTouch = false,
				CanQuery = false,
				Parent = backdrop,
			})
		end
	end
end

local function buildLobby(parent: Instance): (CFrame, Cursor)
	local lobbyFolder = Instance.new("Folder")
	lobbyFolder.Name = "Lobby"
	lobbyFolder.Parent = parent

	-- Spacious spawn deck at (0, 0, 0) facing -Z
	local lobbyW = 32
	local lobbyD = 26
	createPlatform("LobbyDeck", Vector3.new(0, 0, 0), Vector3.new(lobbyW, PLATFORM_THICKNESS, lobbyD), "neutral", lobbyFolder)

	-- Roblox SpawnLocation flush inside deck
	local spawnLoc = Instance.new("SpawnLocation")
	spawnLoc.Name = "MainSpawn"
	spawnLoc.Anchored = true
	spawnLoc.Size = Vector3.new(8, 0.2, 8)
	spawnLoc.Position = Vector3.new(0, 0.05, 4)
	spawnLoc.Neutral = true
	spawnLoc.Duration = 0
	spawnLoc.Transparency = 1
	spawnLoc.CanCollide = false
	spawnLoc.Parent = lobbyFolder

	-- Sleek glowing spawn ring decal substitute (4 thin neon strips forming square pad)
	for _, offset in {
		{ Vector3.new(8.2, 0.14, 0.35), Vector3.new(0, 0.06, 0) },
		{ Vector3.new(8.2, 0.14, 0.35), Vector3.new(0, 0.06, 8) },
		{ Vector3.new(0.35, 0.14, 8.2), Vector3.new(-4, 0.06, 4) },
		{ Vector3.new(0.35, 0.14, 8.2), Vector3.new(4, 0.06, 4) },
	} do
		makePart({
			Name = "SpawnGlowFrame",
			Size = offset[1],
			Position = offset[2],
			Color = Constants.Colors.Cyan,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Parent = lobbyFolder,
		})
	end

	-- Dual cyan/magenta accent side walls (low curbs so sightline is wide open)
	makePart({
		Name = "LobbyCurbLeft",
		Size = Vector3.new(1.0, 2.2, lobbyD),
		Position = Vector3.new(-lobbyW * 0.5 + 0.5, 1.1, 0),
		Color = Constants.Colors.Cyan,
		Material = Enum.Material.Neon,
		Transparency = 0.25,
		CanCollide = true,
		Parent = lobbyFolder,
	})
	makePart({
		Name = "LobbyCurbRight",
		Size = Vector3.new(1.0, 2.2, lobbyD),
		Position = Vector3.new(lobbyW * 0.5 - 0.5, 1.1, 0),
		Color = Constants.Colors.Magenta,
		Material = Enum.Material.Neon,
		Transparency = 0.25,
		CanCollide = true,
		Parent = lobbyFolder,
	})
	makePart({
		Name = "LobbyCurbBack",
		Size = Vector3.new(lobbyW, 2.2, 1.0),
		Position = Vector3.new(0, 1.1, lobbyD * 0.5 - 0.5),
		Color = Constants.Colors.NeutralTrim,
		Material = Enum.Material.Neon,
		Transparency = 0.35,
		CanCollide = true,
		Parent = lobbyFolder,
	})

	-- Grand title gantry framing the view directly toward Stage 1
	local gantryZ = -11.5
	for _, side in { -1, 1 } do
		makePart({
			Name = "LobbyGantryPillar",
			Size = Vector3.new(1.8, 16, 1.8),
			Position = Vector3.new(side * 12, 8, gantryZ),
			Color = Constants.Colors.NeutralPillar,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = true,
			Parent = lobbyFolder,
		})
		makePart({
			Name = "LobbyGantryStrip",
			Size = Vector3.new(0.4, 15, 0.4),
			Position = Vector3.new(side * 11.0, 8, gantryZ + 0.7),
			Color = if side < 0 then Constants.Colors.Cyan else Constants.Colors.Magenta,
			Material = Enum.Material.Neon,
			CanCollide = false,
			CanQuery = false,
			Parent = lobbyFolder,
		})
	end
	local titleBar = makePart({
		Name = "LobbyTitleSign",
		Size = Vector3.new(25.8, 4.6, 1.6),
		Position = Vector3.new(0, 16.5, gantryZ),
		Color = Constants.Colors.NeutralPillar,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
		CanQuery = false,
		Parent = lobbyFolder,
	})
	addSurfaceSign(
		titleBar,
		Enum.NormalId.Back,
		"SHIFT // RUN",
		"PRESS [E] / [Q] / [SHIFT] TO TOGGLE DIMENSION",
		Constants.Colors.Cyan
	)
	addSurfaceSign(titleBar, Enum.NormalId.Front, "SHIFT // RUN", "DIMENSION-SHIFT OBBY", Constants.Colors.Magenta)

	local lobbySpawnCFrame = CFrame.lookAt(Vector3.new(0, 4.5, 4), Vector3.new(0, 4.5, -25))
	return lobbySpawnCFrame, { frontZ = -lobbyD * 0.5, topY = 0, x = 0 }
end

function WorldBuilder.buildWorld(): WorldHandle
	setupLighting()

	-- Remove any previous generated world cleanly
	local old = Workspace:FindFirstChild("ShiftRunWorld")
	if old then
		old:Destroy()
	end
	-- Remove Studio default Baseplate if present so floating skybox looks clean
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Transparency = 1
		baseplate.CanCollide = false
		baseplate.CanTouch = false
		baseplate.CanQuery = false
	end

	local root = Instance.new("Folder")
	root.Name = "ShiftRunWorld"
	root.Parent = Workspace

	local checkpoints: { [number]: CheckpointInfo } = {}
	local movingList: { MovingEntry } = {}
	local shardCounter = { value = 0 }

	buildSkylineBackdrop(root)

	local lobbySpawnCFrame, cursor = buildLobby(root)

	-- Short welcome bridge leading into Stage 1 checkpoint
	local pPos: Vector3
	pPos, cursor = advanceZ(cursor, 2.0, 0, 12, 8)
	createPlatform("IntroBridge", pPos, Vector3.new(12, PLATFORM_THICKNESS, 8), "neutral", root)
	createShard(shardCounter, pPos + Vector3.new(0, 2.8, 0), false, root)

	------------------------------------------------------------------
	-- STAGE 1: WARMUP (Wide alternating Cyan / Magenta steps)
	------------------------------------------------------------------
	local s1 = Instance.new("Folder")
	s1.Name = "Stage_01_Warmup"
	s1.Parent = root

	local cp1Pos: Vector3
	cp1Pos, cursor = advanceZ(cursor, 2.0, 0, 16, 14)
	cursor = createCheckpoint(checkpoints, 1, "WARMUP", cp1Pos, s1)

	local s1Pattern: { "neutral" | "cyan" | "magenta" } = { "cyan", "magenta", "cyan", "magenta" }
	for i, kind in s1Pattern do
		pPos, cursor = advanceZ(cursor, 4.5, 0, 12, 10)
		createPlatform("S1_Step_" .. i, pPos, Vector3.new(12, PLATFORM_THICKNESS, 10), kind, s1)
		if i == 2 or i == 4 then
			createShard(shardCounter, pPos + Vector3.new(0, 2.9, 0), false, s1)
		end
	end

	------------------------------------------------------------------
	-- STAGE 2: FIRST SWITCH (Gaps requiring mid-air phase toggle)
	------------------------------------------------------------------
	local s2 = Instance.new("Folder")
	s2.Name = "Stage_02_FirstSwitch"
	s2.Parent = root

	local cp2Pos: Vector3
	cp2Pos, cursor = advanceZ(cursor, 4.5, 0, 16, 14)
	cursor = createCheckpoint(checkpoints, 2, "FIRST SWITCH", cp2Pos, s2)

	local s2Kinds: { "cyan" | "magenta" } = { "cyan", "magenta", "cyan", "magenta", "cyan" }
	for i, kind in s2Kinds do
		local gap = if i == 1 then 5.2 else 5.8
		local dy = if i % 2 == 0 then 1.0 else 0
		pPos, cursor = advanceZ(cursor, gap, dy, 9.5, 9)
		createPlatform("S2_Pad_" .. i, pPos, Vector3.new(9.5, PLATFORM_THICKNESS, 9), kind, s2)
		if i == 1 or i == 3 or i == 5 then
			createShard(shardCounter, pPos + Vector3.new(0, 3.0, 0), false, s2)
		end
	end

	------------------------------------------------------------------
	-- STAGE 3: SPLIT PATH (Cyan-heavy easy vs Magenta-heavy bonus)
	------------------------------------------------------------------
	local s3 = Instance.new("Folder")
	s3.Name = "Stage_03_SplitPath"
	s3.Parent = root

	local cp3Pos: Vector3
	cp3Pos, cursor = advanceZ(cursor, 5.2, 0, 16, 14)
	cursor = createCheckpoint(checkpoints, 3, "SPLIT PATH", cp3Pos, s3)

	-- Wide splitter deck
	local splitPos: Vector3
	splitPos, cursor = advanceZ(cursor, 3.5, 0, 30, 8)
	createPlatform("S3_Splitter", splitPos, Vector3.new(30, PLATFORM_THICKNESS, 8), "neutral", s3)

	local branchStartZ = cursor.frontZ
	local branchBaseY = cursor.topY

	-- Left Easy Route (Cyan-heavy, X = -10)
	local leftCur: Cursor = { frontZ = branchStartZ, topY = branchBaseY, x = -10 }
	local leftKinds: { "cyan" | "magenta" } = { "cyan", "cyan", "magenta", "cyan", "cyan" }
	for i, kind in leftKinds do
		local lPos: Vector3
		lPos, leftCur = advanceZ(leftCur, 4.8, 0, 9.5, 8.5, -10)
		createPlatform("S3_Easy_" .. i, lPos, Vector3.new(9.5, PLATFORM_THICKNESS, 8.5), kind, s3)
		if i == 2 or i == 4 then
			createShard(shardCounter, lPos + Vector3.new(0, 2.9, 0), false, s3)
		end
	end

	-- Right Tricky Route (Magenta-heavy, narrower, +Bonus Shards, X = +10)
	local rightCur: Cursor = { frontZ = branchStartZ, topY = branchBaseY, x = 10 }
	local rightKinds: { "cyan" | "magenta" } = { "magenta", "cyan", "magenta", "cyan", "magenta" }
	for i, kind in rightKinds do
		local rPos: Vector3
		rPos, rightCur = advanceZ(rightCur, 5.2, if i % 2 == 0 then 0.5 else -0.5, 6.8, 8.1, 10)
		createPlatform("S3_Bonus_" .. i, rPos, Vector3.new(6.8, PLATFORM_THICKNESS, 8.1), kind, s3)
		if i == 1 or i == 3 or i == 5 then
			createShard(shardCounter, rPos + Vector3.new(0, 3.2, 0), true, s3)
		end
	end

	-- Wide merger deck (aligns with exact end of both branches)
	cursor = { frontZ = math.min(leftCur.frontZ, rightCur.frontZ), topY = branchBaseY, x = 0 }
	local mergePos: Vector3
	mergePos, cursor = advanceZ(cursor, 4.5, 0, 30, 8, 0)
	createPlatform("S3_Merger", mergePos, Vector3.new(30, PLATFORM_THICKNESS, 8), "neutral", s3)

	------------------------------------------------------------------
	-- STAGE 4: JUMP BOOST (Glowing lime Jump Pads + elevated phase decks)
	------------------------------------------------------------------
	local s4 = Instance.new("Folder")
	s4.Name = "Stage_04_JumpBoost"
	s4.Parent = root

	local cp4Pos: Vector3
	cp4Pos, cursor = advanceZ(cursor, 3.5, 0, 16, 14)
	cursor = createCheckpoint(checkpoints, 4, "JUMP BOOST", cp4Pos, s4)

	-- First Jump Pad launch onto elevated Cyan deck
	pPos, cursor = advanceZ(cursor, 3.5, 0, 10, 10)
	createPlatform("S4_Launch1", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "neutral", s4)
	createJumpPad("S4_Pad1", pPos, 7, 7, s4)

	pPos, cursor = advanceZ(cursor, 6.5, 10.5, 13, 12)
	createPlatform("S4_Land1", pPos, Vector3.new(13, PLATFORM_THICKNESS, 12), "cyan", s4)
	createShard(shardCounter, pPos + Vector3.new(0, 3.0, 0), false, s4)

	pPos, cursor = advanceZ(cursor, 5.2, 0, 11, 10)
	createPlatform("S4_Mid", pPos, Vector3.new(11, PLATFORM_THICKNESS, 10), "magenta", s4)

	-- Second Jump Pad launch onto elevated Neutral -> Cyan bridge
	pPos, cursor = advanceZ(cursor, 4.5, 0, 10, 10)
	createPlatform("S4_Launch2", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "neutral", s4)
	createJumpPad("S4_Pad2", pPos, 7, 7, s4)

	pPos, cursor = advanceZ(cursor, 6.5, 11.0, 13, 12)
	createPlatform("S4_Land2", pPos, Vector3.new(13, PLATFORM_THICKNESS, 12), "magenta", s4)
	createShard(shardCounter, pPos + Vector3.new(0, 3.0, 0), false, s4)

	------------------------------------------------------------------
	-- STAGE 5: LASER SWEEP (Moving horizontal & vertical hazards)
	------------------------------------------------------------------
	local s5 = Instance.new("Folder")
	s5.Name = "Stage_05_LaserSweep"
	s5.Parent = root

	local cp5Pos: Vector3
	cp5Pos, cursor = advanceZ(cursor, 4.5, 0, 16, 14)
	cursor = createCheckpoint(checkpoints, 5, "LASER SWEEP", cp5Pos, s5)

	-- Deck 1: Neutral deck with sliding horizontal laser bar (jump over!)
	pPos, cursor = advanceZ(cursor, 4.0, 0, 14, 22)
	createPlatform("S5_Deck1", pPos, Vector3.new(14, PLATFORM_THICKNESS, 22), "neutral", s5)
	createHazardBar(movingList, "S5_Laser1", pPos + Vector3.new(0, 1.4, 0), Vector3.new(13.6, 1.0, 1.0), Vector3.new(0, 0, 7.5), 1.9, 0, s5)
	createShard(shardCounter, pPos + Vector3.new(0, 3.8, -3), false, s5)

	-- Deck 2: Cyan platform with lateral swinging vertical pillar
	pPos, cursor = advanceZ(cursor, 4.8, 0, 14, 18)
	createPlatform("S5_Deck2", pPos, Vector3.new(14, PLATFORM_THICKNESS, 18), "cyan", s5)
	createHazardBar(movingList, "S5_Laser2", pPos + Vector3.new(0, 4.2, 0), Vector3.new(1.5, 7.5, 1.5), Vector3.new(5.5, 0, 0), 2.3, 0.5, s5)

	-- Deck 3: Magenta platform with vertical bobbing barrier
	pPos, cursor = advanceZ(cursor, 5.2, 0, 14, 18)
	createPlatform("S5_Deck3", pPos, Vector3.new(14, PLATFORM_THICKNESS, 18), "magenta", s5)
	createHazardBar(movingList, "S5_Laser3", pPos + Vector3.new(0, 4.5, 0), Vector3.new(13.6, 1.4, 1.2), Vector3.new(0, 3.5, 0), 2.1, 1.4, s5)
	createShard(shardCounter, pPos + Vector3.new(0, 3.0, -5), false, s5)

	------------------------------------------------------------------
	-- STAGE 6: MID-AIR RHYTHM (Thin alternating stepping beams)
	------------------------------------------------------------------
	local s6 = Instance.new("Folder")
	s6.Name = "Stage_06_MidAirRhythm"
	s6.Parent = root

	local cp6Pos: Vector3
	cp6Pos, cursor = advanceZ(cursor, 4.8, 0, 16, 14)
	cursor = createCheckpoint(checkpoints, 6, "MID-AIR RHYTHM", cp6Pos, s6)

	local s6Kinds: { "cyan" | "magenta" } = { "cyan", "magenta", "cyan", "magenta", "cyan", "magenta", "cyan" }
	for i, kind in s6Kinds do
		local xShift = if i % 2 == 0 then 2.8 else -2.8
		pPos, cursor = advanceZ(cursor, 5.2, if i <= 4 then 0.6 else 0, 6.4, 6.4, xShift)
		createPlatform("S6_Beam_" .. i, pPos, Vector3.new(6.4, PLATFORM_THICKNESS, 6.4), kind, s6)
		if i == 4 then
			createShard(shardCounter, pPos + Vector3.new(0, 3.2, 0), true, s6)
		elseif i == 2 or i == 6 then
			createShard(shardCounter, pPos + Vector3.new(0, 2.9, 0), false, s6)
		end
	end
	cursor.x = 0

	------------------------------------------------------------------
	-- STAGE 7: MOVING SHUTTLES (Oscillating platforms + phase gates)
	------------------------------------------------------------------
	local s7 = Instance.new("Folder")
	s7.Name = "Stage_07_MovingShuttles"
	s7.Parent = root

	local cp7Pos: Vector3
	cp7Pos, cursor = advanceZ(cursor, 4.8, 0, 16, 14, 0)
	cursor = createCheckpoint(checkpoints, 7, "MOVING SHUTTLES", cp7Pos, s7)

	-- Shuttle 1: Neutral horizontal shuttle
	pPos, cursor = advanceZ(cursor, 5.0, 0, 10, 10, 0)
	local sh1 = createPlatform("S7_Shuttle1", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "neutral", s7)
	CollectionService:AddTag(sh1, Constants.Tags.MOVING_PLATFORM)
	table.insert(movingList, {
		part = sh1,
		basePos = sh1.Position,
		offset = Vector3.new(9, 0, 0),
		speed = 1.05,
		phase = 0,
		isPlatform = true,
		lastPos = sh1.Position,
	})

	-- Static phase gate platform
	pPos, cursor = advanceZ(cursor, 5.0, 0, 12, 8, 0)
	createPlatform("S7_GateDeck1", pPos, Vector3.new(12, PLATFORM_THICKNESS, 8), "neutral", s7)
	createPhaseGate(pPos, 11.5, 9, "cyan", s7)
	createShard(shardCounter, pPos + Vector3.new(0, 2.9, 0), false, s7)

	-- Shuttle 2: Cyan vertical lift shuttle
	pPos, cursor = advanceZ(cursor, 5.2, 2.0, 10, 10, 0)
	local sh2 = createPlatform("S7_Shuttle2", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "cyan", s7)
	CollectionService:AddTag(sh2, Constants.Tags.MOVING_PLATFORM)
	table.insert(movingList, {
		part = sh2,
		basePos = sh2.Position,
		offset = Vector3.new(0, 4.0, 0),
		speed = 1.15,
		phase = 0.7,
		isPlatform = true,
		lastPos = sh2.Position,
	})

	-- Static phase gate platform (Magenta cue)
	pPos, cursor = advanceZ(cursor, 5.2, 2.5, 12, 8, 0)
	createPlatform("S7_GateDeck2", pPos, Vector3.new(12, PLATFORM_THICKNESS, 8), "neutral", s7)
	createPhaseGate(pPos, 11.5, 9, "magenta", s7)

	-- Shuttle 3: Magenta lateral shuttle
	pPos, cursor = advanceZ(cursor, 5.2, 0, 10, 10, 0)
	local sh3 = createPlatform("S7_Shuttle3", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "magenta", s7)
	CollectionService:AddTag(sh3, Constants.Tags.MOVING_PLATFORM)
	table.insert(movingList, {
		part = sh3,
		basePos = sh3.Position,
		offset = Vector3.new(-8.5, 0, 0),
		speed = 1.15,
		phase = 1.5,
		isPlatform = true,
		lastPos = sh3.Position,
	})
	createShard(shardCounter, pPos + Vector3.new(0, 3.0, 0), false, s7)

	------------------------------------------------------------------
	-- STAGE 8: ASCENT (Zigzag upward climb alternating Cyan / Magenta)
	------------------------------------------------------------------
	local s8 = Instance.new("Folder")
	s8.Name = "Stage_08_Ascent"
	s8.Parent = root

	local cp8Pos: Vector3
	cp8Pos, cursor = advanceZ(cursor, 5.0, 0, 16, 14, 0)
	cursor = createCheckpoint(checkpoints, 8, "ASCENT", cp8Pos, s8)

	-- Build crisp, wide-enough zigzag climb with verified <= 4.6 edge gap & +2.2 ΔY
	local ascentOffsets = {
		{ dx = -12.0, dz = 0, kind = "cyan" :: "cyan" | "magenta", shard = false },
		{ dx = -12.0, dz = 0, kind = "magenta" :: "cyan" | "magenta", shard = true },
		{ dx = 0, dz = -12.5, kind = "cyan" :: "cyan" | "magenta", shard = false },
		{ dx = 12.0, dz = 0, kind = "magenta" :: "cyan" | "magenta", shard = false },
		{ dx = 12.0, dz = 0, kind = "cyan" :: "cyan" | "magenta", shard = true },
		{ dx = 12.0, dz = 0, kind = "magenta" :: "cyan" | "magenta", shard = false },
		{ dx = 0, dz = -12.5, kind = "cyan" :: "cyan" | "magenta", shard = false },
		{ dx = -12.0, dz = 0, kind = "magenta" :: "cyan" | "magenta", shard = false },
	}

	local curX = 0
	local curY = cursor.topY
	local curCenterZ = cursor.frontZ - 4.0 -- entry ledge right ahead of CP8

	local entryLedge = Vector3.new(curX, curY, curCenterZ)
	createPlatform("S8_Entry", entryLedge, Vector3.new(10, PLATFORM_THICKNESS, 8), "neutral", s8)

	for i, step in ascentOffsets do
		curX += step.dx
		curCenterZ += step.dz
		curY += 2.2
		local ledgePos = Vector3.new(curX, curY, curCenterZ)
		createPlatform("S8_Ledge_" .. i, ledgePos, Vector3.new(8.2, PLATFORM_THICKNESS, 8.2), step.kind, s8)
		if step.shard then
			createShard(shardCounter, ledgePos + Vector3.new(0, 3.0, 0), false, s8)
		end
	end

	cursor = { frontZ = curCenterZ - 4.1, topY = curY, x = 0 }

	------------------------------------------------------------------
	-- STAGE 9: GAUNTLET (Jump pads, lasers, and rapid phase switches)
	------------------------------------------------------------------
	local s9 = Instance.new("Folder")
	s9.Name = "Stage_09_Gauntlet"
	s9.Parent = root

	local cp9Pos: Vector3
	cp9Pos, cursor = advanceZ(cursor, 4.5, 0, 16, 14, 0)
	cursor = createCheckpoint(checkpoints, 9, "GAUNTLET", cp9Pos, s9)

	-- Jump pad into elevated Cyan platform
	pPos, cursor = advanceZ(cursor, 3.5, 0, 10, 10)
	createPlatform("S9_Launch1", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "neutral", s9)
	createJumpPad("S9_Pad1", pPos, 7, 7, s9)

	pPos, cursor = advanceZ(cursor, 6.2, 10.0, 12, 12)
	createPlatform("S9_Deck1", pPos, Vector3.new(12, PLATFORM_THICKNESS, 12), "cyan", s9)

	-- Rapid phase steps with sweeping laser across neutral center bridge
	pPos, cursor = advanceZ(cursor, 5.2, 0, 7.2, 7.2)
	createPlatform("S9_Step1", pPos, Vector3.new(7.2, PLATFORM_THICKNESS, 7.2), "magenta", s9)
	createShard(shardCounter, pPos + Vector3.new(0, 2.9, 0), false, s9)

	pPos, cursor = advanceZ(cursor, 5.2, 0, 7.2, 7.2)
	createPlatform("S9_Step2", pPos, Vector3.new(7.2, PLATFORM_THICKNESS, 7.2), "cyan", s9)

	pPos, cursor = advanceZ(cursor, 4.5, 0, 14, 18)
	createPlatform("S9_LaserDeck", pPos, Vector3.new(14, PLATFORM_THICKNESS, 18), "neutral", s9)
	createHazardBar(movingList, "S9_LaserA", pPos + Vector3.new(0, 1.4, 3), Vector3.new(13.6, 1.0, 1.0), Vector3.new(0, 0, 5.5), 2.4, 0, s9)
	createHazardBar(movingList, "S9_LaserB", pPos + Vector3.new(0, 4.0, -3), Vector3.new(1.5, 7.0, 1.5), Vector3.new(5.5, 0, 0), 2.6, 1.1, s9)

	-- Final gauntlet boost
	pPos, cursor = advanceZ(cursor, 4.5, 0, 10, 10)
	createPlatform("S9_Launch2", pPos, Vector3.new(10, PLATFORM_THICKNESS, 10), "magenta", s9)
	createJumpPad("S9_Pad2", pPos, 7, 7, s9)

	pPos, cursor = advanceZ(cursor, 6.2, 10.5, 12, 12)
	createPlatform("S9_Deck2", pPos, Vector3.new(12, PLATFORM_THICKNESS, 12), "cyan", s9)
	createShard(shardCounter, pPos + Vector3.new(0, 3.2, 0), true, s9)

	------------------------------------------------------------------
	-- STAGE 10: FINAL SPRINT (Grand neon bridge + Finish Portal)
	------------------------------------------------------------------
	local s10 = Instance.new("Folder")
	s10.Name = "Stage_10_FinalSprint"
	s10.Parent = root

	local cp10Pos: Vector3
	cp10Pos, cursor = advanceZ(cursor, 4.5, 0, 16, 14, 0)
	cursor = createCheckpoint(checkpoints, 10, "FINAL SPRINT", cp10Pos, s10)

	local sprintKinds: { "cyan" | "magenta" | "neutral" } = { "cyan", "magenta", "neutral", "cyan", "magenta" }
	for i, kind in sprintKinds do
		local depth = if kind == "neutral" then 18 else 14
		pPos, cursor = advanceZ(cursor, 4.2, 0, 14, depth, 0)
		createPlatform("S10_Bridge_" .. i, pPos, Vector3.new(14, PLATFORM_THICKNESS, depth), kind, s10)

		if i == 1 then
			createHazardBar(movingList, "S10_Laser1", pPos + Vector3.new(0, 1.4, 0), Vector3.new(13.6, 1.0, 1.0), Vector3.new(0, 0, 5.5), 2.5, 0, s10)
		elseif i == 2 then
			createHazardBar(movingList, "S10_Laser2", pPos + Vector3.new(0, 4.0, 0), Vector3.new(1.6, 7.0, 1.6), Vector3.new(5.5, 0, 0), 2.7, 0.8, s10)
		elseif i == 3 then
			createHazardBar(movingList, "S10_Laser3A", pPos + Vector3.new(0, 1.4, 3), Vector3.new(13.6, 1.0, 1.0), Vector3.new(0, 0, 5.2), 2.6, 0, s10)
			createHazardBar(movingList, "S10_Laser3B", pPos + Vector3.new(0, 1.4, -3), Vector3.new(13.6, 1.0, 1.0), Vector3.new(0, 0, -5.2), 2.6, math.pi, s10)
			createShard(shardCounter, pPos + Vector3.new(0, 3.8, 0), false, s10)
		elseif i == 4 then
			createHazardBar(movingList, "S10_Laser4", pPos + Vector3.new(0, 4.4, 0), Vector3.new(13.6, 1.3, 1.2), Vector3.new(0, 3.4, 0), 2.5, 0.4, s10)
		elseif i == 5 then
			createJumpPad("S10_FinalPad", pPos + Vector3.new(0, 0, -3), 8, 7, s10)
		end
	end

	-- Grand Finish Plaza
	local plazaPos: Vector3
	plazaPos, cursor = advanceZ(cursor, 6.2, 10.5, 30, 28, 0)
	createPlatform("FinishPlaza", plazaPos, Vector3.new(30, PLATFORM_THICKNESS, 28), "neutral", s10)

	-- Twin victory neon beacons
	for _, side in { -1, 1 } do
		local beacon = makePart({
			Name = "FinishBeacon",
			Size = Vector3.new(1.8, 22, 1.8),
			Position = Vector3.new(side * 12.5, plazaPos.Y + 11, plazaPos.Z - 4),
			Color = if side < 0 then Constants.Colors.Cyan else Constants.Colors.Magenta,
			Material = Enum.Material.Neon,
			CanCollide = true,
			Parent = s10,
		})
		local bLight = Instance.new("PointLight")
		bLight.Color = beacon.Color
		bLight.Brightness = 2.0
		bLight.Range = 28
		bLight.Parent = beacon
	end

	-- Monumental Finish Portal
	local portalCenter = Vector3.new(0, plazaPos.Y + 9.5, plazaPos.Z - 4)
	local portalTrigger = makePart({
		Name = "FinishPortal",
		Size = Vector3.new(12, 14, 2.2),
		Position = portalCenter,
		Color = Constants.Colors.FinishGold,
		Material = Enum.Material.Glass,
		Transparency = 0.55,
		CanCollide = false,
		CanTouch = true,
		CanQuery = false,
		Parent = s10,
	})
	CollectionService:AddTag(portalTrigger, Constants.Tags.FINISH_PORTAL)

	local portalSign = makePart({
		Name = "FinishSign",
		Size = Vector3.new(20, 3.6, 1.4),
		Position = Vector3.new(0, plazaPos.Y + 19.5, plazaPos.Z - 4),
		Color = Constants.Colors.NeutralPillar,
		Material = Enum.Material.SmoothPlastic,
		CanCollide = false,
		CanQuery = false,
		Parent = s10,
	})
	addSurfaceSign(portalSign, Enum.NormalId.Back, "FINISH PORTAL", "SHIFT // RUN COMPLETE", Constants.Colors.FinishGold)
	addSurfaceSign(portalSign, Enum.NormalId.Front, "FINISH PORTAL", "+150 SHARD BONUS", Constants.Colors.FinishGold)

	-- Concentric glowing portal rings (rotated smoothly on client!)
	local ringSpecs = {
		{ size = Vector3.new(16, 16, 0.7), color = Constants.Colors.Cyan, axis = "Z", speed = 0.9 },
		{ size = Vector3.new(14, 14, 0.65), color = Constants.Colors.Magenta, axis = "Z", speed = -1.25 },
		{ size = Vector3.new(12, 12, 0.6), color = Constants.Colors.FinishGold, axis = "Z", speed = 1.6 },
	}
	for i, spec in ringSpecs do
		local ring = makePart({
			Name = "PortalRing_" .. i,
			Size = spec.size,
			Position = portalCenter,
			Color = spec.color,
			Material = Enum.Material.Neon,
			Transparency = 0.85,
			CanCollide = false,
			CanTouch = false,
			CanQuery = false,
			Parent = s10,
		})
		local sel = Instance.new("SelectionBox")
		sel.Adornee = ring
		sel.Color3 = spec.color
		sel.LineThickness = 0.14
		sel.Transparency = 0
		sel.Parent = ring

		ring:SetAttribute("SpinSpeed", spec.speed)
		CollectionService:AddTag(ring, Constants.Tags.PORTAL_RING)
	end

	local portalLight = Instance.new("PointLight")
	portalLight.Color = Constants.Colors.FinishGold
	portalLight.Brightness = 3.0
	portalLight.Range = 36
	portalLight.Parent = portalTrigger

	local celebrateEmitter = Instance.new("ParticleEmitter")
	celebrateEmitter.Name = "FinishBurst"
	celebrateEmitter.Color = Constants.makeColorSequence({
		Constants.Colors.Cyan,
		Constants.Colors.FinishGold,
		Constants.Colors.Magenta,
	})
	celebrateEmitter.LightEmission = 1
	celebrateEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.8),
		NumberSequenceKeypoint.new(1, 0),
	})
	celebrateEmitter.Speed = NumberRange.new(18, 42)
	celebrateEmitter.Lifetime = NumberRange.new(0.8, 1.5)
	celebrateEmitter.SpreadAngle = Vector2.new(180, 180)
	celebrateEmitter.Rate = 0
	celebrateEmitter.Parent = portalTrigger

	-- Ambient idle sparkles
	local idleEmitter = Instance.new("ParticleEmitter")
	idleEmitter.Color = Constants.makeColorSequence({
		Constants.Colors.Cyan,
		Constants.Colors.FinishGold,
		Constants.Colors.Magenta,
	})
	idleEmitter.LightEmission = 1
	idleEmitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0),
	})
	idleEmitter.Speed = NumberRange.new(3, 8)
	idleEmitter.Lifetime = NumberRange.new(1.0, 2.0)
	idleEmitter.SpreadAngle = Vector2.new(180, 180)
	idleEmitter.Rate = 22
	idleEmitter.Parent = portalTrigger

	-- Server-side moving hazards & shuttle platforms loop
	local startTime = os.clock()
	local heartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
		if dt <= 0 then
			return
		end
		local elapsed = os.clock() - startTime
		for _, entry in movingList do
			if entry.part.Parent then
				local angle = elapsed * entry.speed + entry.phase
				local newPos = entry.basePos + entry.offset * math.sin(angle)
				if entry.isPlatform then
					-- Exact analytical derivative prevents framerate-dependent velocity jitter
					local vel = entry.offset * (math.cos(angle) * entry.speed)
					entry.part.AssemblyLinearVelocity = vel
					entry.part.Position = newPos
					entry.lastPos = newPos
				else
					entry.part.Position = newPos
				end
			end
		end
	end)

	return {
		rootFolder = root,
		lobbySpawnCFrame = lobbySpawnCFrame,
		checkpoints = checkpoints,
		finishPortalPart = portalTrigger,
		celebrateFinish = function()
			if celebrateEmitter.Parent then
				celebrateEmitter:Emit(80)
			end
		end,
		stopAnimations = function()
			if heartbeatConn.Connected then
				heartbeatConn:Disconnect()
			end
		end,
	}
end

return WorldBuilder
