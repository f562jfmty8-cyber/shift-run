--!strict

local Types = require(script.Parent.Types)

local Constants = {}

Constants.GAME_NAME = "SHIFT // RUN"
Constants.TOTAL_STAGES = 10
Constants.KILL_HEIGHT = -40
Constants.FALLEN_PARTS_DESTROY_HEIGHT = -200

Constants.DEFAULT_WALK_SPEED = 16
Constants.DEFAULT_JUMP_HEIGHT = 7.2
Constants.DEFAULT_GRAVITY = 196.2
Constants.JUMP_PAD_POWER = 92
Constants.JUMP_PAD_COOLDOWN = 0.35
Constants.DOUBLE_JUMP_POWER = 54
Constants.PHASE_COOLDOWN = 0.14

Constants.SHARD_VALUE = 10
Constants.BONUS_SHARD_VALUE = 25
Constants.FINISH_BONUS_SHARDS = 150
Constants.SHARD_RESPAWN_SECONDS = 30

Constants.HAZARD_DEBOUNCE = 0.45
Constants.RESET_COOLDOWN = 0.45
Constants.RUN_START_Z_THRESHOLD = -12

Constants.DATASTORE_NAME = "ShiftRun_PlayerData_v1"
Constants.DATASTORE_RETRIES = 3
Constants.AUTOSAVE_INTERVAL = 60

Constants.Phases = {
	CYAN = "CYAN" :: Types.PhaseType,
	MAGENTA = "MAGENTA" :: Types.PhaseType,
}

Constants.Tags = {
	PHASE_CYAN = "PhaseCyan",
	PHASE_MAGENTA = "PhaseMagenta",
	HAZARD = "Hazard",
	CHECKPOINT = "Checkpoint",
	JUMP_PAD = "JumpPad",
	SHARD = "Shard",
	FINISH_PORTAL = "FinishPortal",
	MOVING_PLATFORM = "MovingPlatform",
	PORTAL_RING = "PortalRing",
}

Constants.PlatformVisuals = {
	SOLID_TRANSPARENCY = 0.05,
	GHOST_TRANSPARENCY = 0.78,
	OUTLINE_SOLID_TRANSPARENCY = 0.04,
	OUTLINE_GHOST_TRANSPARENCY = 0.74,
	OUTLINE_SOLID_THICKNESS = 0.065,
	OUTLINE_GHOST_THICKNESS = 0.025,
	OUTLINE_SOLID_SURFACE = 0.82,
	OUTLINE_GHOST_SURFACE = 0.96,
}

Constants.Colors = {
	Cyan = Color3.fromRGB(0, 238, 255),
	CyanDeep = Color3.fromRGB(0, 128, 165),
	Magenta = Color3.fromRGB(255, 42, 185),
	MagentaDeep = Color3.fromRGB(145, 22, 108),
	NeutralDeck = Color3.fromRGB(28, 34, 50),
	NeutralTrim = Color3.fromRGB(205, 222, 245),
	NeutralPillar = Color3.fromRGB(18, 22, 34),
	CheckpointIdle = Color3.fromRGB(120, 138, 172),
	CheckpointActive = Color3.fromRGB(68, 255, 178),
	Hazard = Color3.fromRGB(255, 46, 78),
	HazardCore = Color3.fromRGB(255, 145, 162),
	JumpPad = Color3.fromRGB(132, 255, 62),
	Shard = Color3.fromRGB(255, 214, 56),
	BonusShard = Color3.fromRGB(255, 122, 255),
	FinishGold = Color3.fromRGB(255, 228, 118),
	BgDark = Color3.fromRGB(9, 13, 24),
	BgPanel = Color3.fromRGB(15, 21, 36),
	BgPanelLight = Color3.fromRGB(24, 33, 54),
	BorderSubtle = Color3.fromRGB(58, 76, 112),
	TextPrimary = Color3.fromRGB(242, 247, 255),
	TextMuted = Color3.fromRGB(148, 166, 198),
	Success = Color3.fromRGB(72, 255, 176),
	Warn = Color3.fromRGB(255, 196, 68),
	Error = Color3.fromRGB(255, 76, 98),
}

Constants.Shop = {
	Trails = {
		{
			id = "cyan_pulse",
			name = "Cyan Pulse",
			cost = 0,
			description = "Standard neural runner stream.",
			colors = {
				Color3.fromRGB(0, 238, 255),
				Color3.fromRGB(60, 140, 255),
			},
			lifetime = 0.38,
			lightEmission = 0.85,
		} :: Types.TrailItem,
		{
			id = "solar_gold",
			name = "Solar Gold",
			cost = 50,
			description = "Blazing amber-gold photon wake.",
			colors = {
				Color3.fromRGB(255, 242, 140),
				Color3.fromRGB(255, 168, 32),
				Color3.fromRGB(255, 92, 24),
			},
			lifetime = 0.45,
			lightEmission = 0.9,
		} :: Types.TrailItem,
		{
			id = "neon_violet",
			name = "Neon Violet",
			cost = 100,
			description = "Hyper-saturated plasma arc.",
			colors = {
				Color3.fromRGB(190, 96, 255),
				Color3.fromRGB(255, 42, 185),
				Color3.fromRGB(92, 24, 255),
			},
			lifetime = 0.5,
			lightEmission = 0.95,
		} :: Types.TrailItem,
		{
			id = "hyper_rainbow",
			name = "Hyper Prism",
			cost = 250,
			description = "Full-spectrum chromatic overdrive.",
			colors = {
				Color3.fromRGB(255, 58, 92),
				Color3.fromRGB(255, 192, 48),
				Color3.fromRGB(82, 255, 142),
				Color3.fromRGB(0, 238, 255),
				Color3.fromRGB(185, 86, 255),
			},
			lifetime = 0.6,
			lightEmission = 1.0,
		} :: Types.TrailItem,
	},
	Upgrades = {
		{
			id = "double_jump",
			name = "Double Jump",
			cost = 150,
			description = "Trigger one extra mid-air jump per ground touch.",
		} :: Types.UpgradeItem,
	},
}

Constants.DEFAULT_TRAIL_ID = "cyan_pulse"

Constants.Remotes = {
	FOLDER_NAME = "ShiftRunRemotes",
	Events = {
		"PhaseChanged",
		"StateUpdated",
		"Notification",
		"RunCompleted",
		"ShardCollected",
		"ShardRespawned",
		"CheckpointReached",
		"PlayerHazardHit",
		"JumpPadUsed",
		"RequestReset",
		"RunTimerStarted",
	},
	Functions = {
		"GetInitialState",
		"PurchaseItem",
		"EquipTrail",
	},
}

function Constants.findTrail(trailId: string): Types.TrailItem?
	for _, item in Constants.Shop.Trails do
		if item.id == trailId then
			return item
		end
	end
	return nil
end

function Constants.findUpgrade(upgradeId: string): Types.UpgradeItem?
	for _, item in Constants.Shop.Upgrades do
		if item.id == upgradeId then
			return item
		end
	end
	return nil
end

function Constants.formatTime(seconds: number?): string
	if seconds == nil or seconds <= 0 then
		return "--:--.--"
	end
	local totalHundredths = math.floor(seconds * 100 + 0.5)
	local mins = math.floor(totalHundredths / 6000)
	local secs = math.floor((totalHundredths % 6000) / 100)
	local hundredths = totalHundredths % 100
	return string.format("%02d:%02d.%02d", mins, secs, hundredths)
end

function Constants.makeColorSequence(colors: { Color3 }): ColorSequence
	local count = #colors
	if count == 0 then
		return ColorSequence.new(Color3.new(1, 1, 1))
	end
	if count == 1 then
		return ColorSequence.new(colors[1])
	end
	local keypoints: { ColorSequenceKeypoint } = table.create(count)
	for i, c in colors do
		local t = (i - 1) / (count - 1)
		table.insert(keypoints, ColorSequenceKeypoint.new(t, c))
	end
	return ColorSequence.new(keypoints)
end

return Constants
