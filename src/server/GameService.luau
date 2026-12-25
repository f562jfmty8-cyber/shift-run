--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)
local Net = require(Shared.Net)
local Types = require(Shared.Types)

local DataService = require(script.Parent.DataService)
local WorldBuilder = require(script.Parent.WorldBuilder)

local GameService = {}

type PlayerRuntime = {
	player: Player,
	currentStage: number,
	spawnCFrame: CFrame,
	runStartTime: number,
	runActive: boolean,
	finishedRun: boolean,
	currentPhase: Types.PhaseType,
	collectedShards: { [string]: number },
	lastHazardTime: number,
	lastPhaseReportTime: number,
	lastResetTime: number,
	lastJumpPadTime: number,
	connections: { RBXScriptConnection },
	characterConnections: { RBXScriptConnection },
	stageVal: IntValue?,
	shardsVal: IntValue?,
	bestVal: StringValue?,
}

local worldHandle: WorldBuilder.WorldHandle? = nil
local runtimes: { [number]: PlayerRuntime } = {}
local activeTouchConnections: { RBXScriptConnection } = {}
local heartbeatConn: RBXScriptConnection? = nil

-- Cached remotes
local evPhaseChanged: RemoteEvent
local evStateUpdated: RemoteEvent
local evNotification: RemoteEvent
local evRunCompleted: RemoteEvent
local evShardCollected: RemoteEvent
local evShardRespawned: RemoteEvent
local evCheckpointReached: RemoteEvent
local evPlayerHazardHit: RemoteEvent
local evJumpPadUsed: RemoteEvent
local evRequestReset: RemoteEvent
local evRunTimerStarted: RemoteEvent

local fnGetInitialState: RemoteFunction
local fnPurchaseItem: RemoteFunction
local fnEquipTrail: RemoteFunction

local function getAliveCharacter(player: Player): (Model?, Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 then
		return nil, nil, nil
	end
	if not root or not root:IsA("BasePart") then
		return nil, nil, nil
	end
	return character, humanoid, root
end

local function clearConnections(list: { RBXScriptConnection }): ()
	for _, conn in list do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(list)
end

local function getElapsedTime(rt: PlayerRuntime): number
	if rt.finishedRun then
		return rt.runStartTime -- stores frozen final elapsed time while finished
	end
	if not rt.runActive then
		return 0
	end
	return math.max(0, os.clock() - rt.runStartTime)
end

local function buildStateSnapshot(rt: PlayerRuntime): Types.PlayerStateSnapshot
	local data = DataService.getData(rt.player)
	return {
		Shards = if data then data.Shards else 0,
		CurrentStage = rt.currentStage,
		BestTime = if data then data.BestTime else nil,
		RunActive = rt.runActive,
		ElapsedTime = getElapsedTime(rt),
		FinishedRun = rt.finishedRun,
		OwnedTrails = DataService.cloneOwnedTrails(rt.player),
		EquippedTrail = if data then data.EquippedTrail else Constants.DEFAULT_TRAIL_ID,
		OwnsDoubleJump = if data then data.OwnsDoubleJump else false,
		Completions = if data then data.Completions else 0,
	}
end

local function syncLeaderstats(rt: PlayerRuntime): ()
	local data = DataService.getData(rt.player)
	if rt.stageVal then
		rt.stageVal.Value = rt.currentStage
	end
	if rt.shardsVal and data then
		rt.shardsVal.Value = data.Shards
	end
	if rt.bestVal then
		if data and data.BestTime then
			rt.bestVal.Value = Constants.formatTime(data.BestTime)
		else
			rt.bestVal.Value = "--:--.--"
		end
	end
end

local function pushState(rt: PlayerRuntime): ()
	syncLeaderstats(rt)
	if rt.player.Parent == Players then
		evStateUpdated:FireClient(rt.player, buildStateSnapshot(rt))
	end
end

local function sendToast(player: Player, text: string, kind: Types.ToastKind): ()
	if player.Parent == Players then
		evNotification:FireClient(player, {
			text = text,
			kind = kind,
		} :: Types.ToastPayload)
	end
end

local function applyTrailToCharacter(player: Player, trailId: string): ()
	local character, _, root = getAliveCharacter(player)
	if not character or not root then
		return
	end

	local trailConfig = Constants.findTrail(trailId) or Constants.findTrail(Constants.DEFAULT_TRAIL_ID)
	if not trailConfig then
		return
	end

	-- Remove existing managed trail attachments cleanly
	local oldTrail = root:FindFirstChild("ShiftRunTrail")
	if oldTrail then
		oldTrail:Destroy()
	end
	local oldA0 = root:FindFirstChild("ShiftRunTrailA0")
	if oldA0 then
		oldA0:Destroy()
	end
	local oldA1 = root:FindFirstChild("ShiftRunTrailA1")
	if oldA1 then
		oldA1:Destroy()
	end

	local a0 = Instance.new("Attachment")
	a0.Name = "ShiftRunTrailA0"
	a0.Position = Vector3.new(0, 1.05, 0.25)
	a0.Parent = root

	local a1 = Instance.new("Attachment")
	a1.Name = "ShiftRunTrailA1"
	a1.Position = Vector3.new(0, -1.05, 0.25)
	a1.Parent = root

	local trail = Instance.new("Trail")
	trail.Name = "ShiftRunTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = Constants.makeColorSequence(trailConfig.colors)
	trail.Lifetime = trailConfig.lifetime
	trail.LightEmission = trailConfig.lightEmission
	trail.FaceCamera = true
	trail.MinLength = 0.08
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.08),
		NumberSequenceKeypoint.new(0.65, 0.42),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.9),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	trail.Parent = root
end

local function applyPhaseAura(player: Player, phase: Types.PhaseType): ()
	local character, _, root = getAliveCharacter(player)
	if not character or not root then
		return
	end
	local color = if phase == Constants.Phases.CYAN then Constants.Colors.Cyan else Constants.Colors.Magenta

	local existingLight = root:FindFirstChild("ShiftRunPhaseLight")
	local pointLight: PointLight
	if existingLight and existingLight:IsA("PointLight") then
		pointLight = existingLight
	else
		local newLight = Instance.new("PointLight")
		newLight.Name = "ShiftRunPhaseLight"
		newLight.Range = 9
		newLight.Brightness = 0.9
		newLight.Parent = root
		pointLight = newLight
	end
	pointLight.Color = color

	local existingHighlight = character:FindFirstChild("ShiftRunPhaseOutline")
	local highlight: Highlight
	if existingHighlight and existingHighlight:IsA("Highlight") then
		highlight = existingHighlight
	else
		local newHighlight = Instance.new("Highlight")
		newHighlight.Name = "ShiftRunPhaseOutline"
		newHighlight.DepthMode = Enum.HighlightDepthMode.Occluded
		newHighlight.FillTransparency = 0.92
		newHighlight.OutlineTransparency = 0.35
		newHighlight.Parent = character
		highlight = newHighlight
	end
	highlight.FillColor = color
	highlight.OutlineColor = color
end

local function teleportToCFrame(player: Player, targetCFrame: CFrame): ()
	local character, humanoid, root = getAliveCharacter(player)
	if not character or not humanoid or not root then
		return
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	humanoid.Sit = false
	character:PivotTo(targetCFrame)
end

local function respawnAtCheckpoint(rt: PlayerRuntime, flashHazard: boolean): ()
	teleportToCFrame(rt.player, rt.spawnCFrame)
	if flashHazard then
		evPlayerHazardHit:FireClient(rt.player)
	end
end

local function resetRunToLobby(rt: PlayerRuntime): ()
	if not worldHandle then
		return
	end
	rt.currentStage = 1
	rt.spawnCFrame = worldHandle.lobbySpawnCFrame
	rt.runActive = false
	rt.runStartTime = 0
	rt.finishedRun = false
	table.clear(rt.collectedShards)
	evShardRespawned:FireClient(rt.player, "ALL")
	teleportToCFrame(rt.player, worldHandle.lobbySpawnCFrame)
	evCheckpointReached:FireClient(rt.player, 0)
	pushState(rt)
	sendToast(rt.player, "Speedrun reset! Cross the gantry to start the timer.", "info")
end

local function startRunTimerIfNeeded(rt: PlayerRuntime): ()
	if not rt.runActive and not rt.finishedRun then
		rt.runActive = true
		rt.runStartTime = os.clock()
		evRunTimerStarted:FireClient(rt.player, 0)
		pushState(rt)
	end
end

local function playerFromHitPart(hit: BasePart): (Player?, PlayerRuntime?)
	local model = hit.Parent
	if not model or not model:IsA("Model") then
		return nil, nil
	end
	local player = Players:GetPlayerFromCharacter(model)
	if not player then
		return nil, nil
	end
	local rt = runtimes[player.UserId]
	if not rt then
		return nil, nil
	end
	return player, rt
end

local function handleCheckpointTouch(cpPart: BasePart, hit: BasePart): ()
	local player, rt = playerFromHitPart(hit)
	if not player or not rt then
		return
	end
	local _, _, root = getAliveCharacter(player)
	if not root then
		return
	end
	local stageAttr = cpPart:GetAttribute("Stage")
	if typeof(stageAttr) ~= "number" then
		return
	end
	local stageNum = math.floor(stageAttr)

	-- Distance check prevents spoofed or out-of-range triggers
	if (root.Position - cpPart.Position).Magnitude > 28 then
		return
	end

	local spawnAttr = cpPart:GetAttribute("SpawnCFrame")
	if typeof(spawnAttr) ~= "CFrame" then
		return
	end

	if stageNum == 1 then
		startRunTimerIfNeeded(rt)
		if rt.currentStage == 1 then
			rt.spawnCFrame = spawnAttr
			evCheckpointReached:FireClient(player, 1)
		end
		return
	end

	-- Strict sequential anti-skip validation
	if stageNum == rt.currentStage + 1 then
		startRunTimerIfNeeded(rt)
		rt.currentStage = stageNum
		rt.spawnCFrame = spawnAttr
		evCheckpointReached:FireClient(player, stageNum)
		pushState(rt)
		sendToast(player, string.format("STAGE %02d REACHED", stageNum), "success")
	end
end

local function handleHazardTouch(hazardPart: BasePart, hit: BasePart): ()
	local player, rt = playerFromHitPart(hit)
	if not player or not rt then
		return
	end
	local _, _, root = getAliveCharacter(player)
	if not root then
		return
	end
	if (root.Position - hazardPart.Position).Magnitude > 26 then
		return
	end

	local now = os.clock()
	if now - rt.lastHazardTime < Constants.HAZARD_DEBOUNCE then
		return
	end
	rt.lastHazardTime = now
	respawnAtCheckpoint(rt, true)
end

local function handleShardTouch(shardPart: BasePart, hit: BasePart): ()
	local player, rt = playerFromHitPart(hit)
	if not player or not rt then
		return
	end
	local _, _, root = getAliveCharacter(player)
	if not root then
		return
	end

	local shardId = shardPart:GetAttribute("ShardId")
	local shardValue = shardPart:GetAttribute("Value")
	local isBonus = shardPart:GetAttribute("IsBonus") == true
	if typeof(shardId) ~= "string" or typeof(shardValue) ~= "number" then
		return
	end

	-- Authoritative distance check
	if (root.Position - shardPart.Position).Magnitude > 18 then
		return
	end

	local now = os.clock()
	local expiry = rt.collectedShards[shardId]
	if expiry and now < expiry then
		return
	end

	rt.collectedShards[shardId] = now + Constants.SHARD_RESPAWN_SECONDS
	local amount = math.max(1, math.floor(shardValue))
	DataService.addShards(player, amount)

	evShardCollected:FireClient(player, {
		shardId = shardId,
		amount = amount,
		isBonus = isBonus,
		position = shardPart.Position,
	} :: Types.ShardCollectedPayload)
	pushState(rt)

	-- Schedule individual shard respawn for this player
	task.delay(Constants.SHARD_RESPAWN_SECONDS, function()
		local activeRt = runtimes[player.UserId]
		if not activeRt then
			return
		end
		if activeRt.collectedShards[shardId] and os.clock() >= activeRt.collectedShards[shardId] then
			activeRt.collectedShards[shardId] = nil
			if player.Parent == Players then
				evShardRespawned:FireClient(player, shardId)
			end
		end
	end)
end

local function handleFinishPortalTouch(portalPart: BasePart, hit: BasePart): ()
	local player, rt = playerFromHitPart(hit)
	if not player or not rt or not worldHandle then
		return
	end
	local _, _, root = getAliveCharacter(player)
	if not root then
		return
	end
	if rt.finishedRun then
		return
	end
	-- Server-authoritative check: must have reached Stage 10!
	if rt.currentStage < Constants.TOTAL_STAGES then
		return
	end
	if (root.Position - portalPart.Position).Magnitude > 26 then
		return
	end

	local finishTime = if rt.runActive then math.max(0.01, os.clock() - rt.runStartTime) else 0.01
	rt.finishedRun = true
	rt.runActive = false
	rt.runStartTime = finishTime

	local isNewBest = DataService.recordCompletion(player, finishTime)
	DataService.addShards(player, Constants.FINISH_BONUS_SHARDS)

	-- Refresh personal shards for next run
	table.clear(rt.collectedShards)
	evShardRespawned:FireClient(player, "ALL")

	local data = DataService.getData(player)
	local bestTime = if data and data.BestTime then data.BestTime else finishTime
	local completions = if data then data.Completions else 1

	worldHandle.celebrateFinish()

	evRunCompleted:FireClient(player, {
		finishTime = finishTime,
		bestTime = bestTime,
		isNewBest = isNewBest,
		bonusShards = Constants.FINISH_BONUS_SHARDS,
		completions = completions,
	} :: Types.RunCompletePayload)

	pushState(rt)

	if isNewBest then
		sendToast(player, string.format("NEW BEST TIME! %s (+%d Shards)", Constants.formatTime(finishTime), Constants.FINISH_BONUS_SHARDS), "gold")
	else
		sendToast(player, string.format("RUN COMPLETE! +%d Shards", Constants.FINISH_BONUS_SHARDS), "gold")
	end

	-- Async save on completion milestone
	task.spawn(function()
		DataService.savePlayer(player, false)
	end)
end

local function handleJumpPadTouch(padPart: BasePart, hit: BasePart): ()
	local player, rt = playerFromHitPart(hit)
	if not player or not rt then
		return
	end
	local now = os.clock()
	if now - rt.lastJumpPadTime < Constants.JUMP_PAD_COOLDOWN then
		return
	end
	local powerAttr = padPart:GetAttribute("Power")
	local power = if typeof(powerAttr) == "number" then powerAttr else Constants.JUMP_PAD_POWER
	rt.lastJumpPadTime = now
	evJumpPadUsed:FireClient(player, power)
end

local function bindWorldInteractions(): ()
	clearConnections(activeTouchConnections)

	for _, inst in CollectionService:GetTagged(Constants.Tags.CHECKPOINT) do
		if inst:IsA("BasePart") then
			table.insert(
				activeTouchConnections,
				inst.Touched:Connect(function(hit: BasePart)
					handleCheckpointTouch(inst, hit)
				end)
			)
		end
	end

	for _, inst in CollectionService:GetTagged(Constants.Tags.HAZARD) do
		if inst:IsA("BasePart") then
			table.insert(
				activeTouchConnections,
				inst.Touched:Connect(function(hit: BasePart)
					handleHazardTouch(inst, hit)
				end)
			)
		end
	end

	for _, inst in CollectionService:GetTagged(Constants.Tags.SHARD) do
		if inst:IsA("BasePart") then
			table.insert(
				activeTouchConnections,
				inst.Touched:Connect(function(hit: BasePart)
					handleShardTouch(inst, hit)
				end)
			)
		end
	end

	for _, inst in CollectionService:GetTagged(Constants.Tags.FINISH_PORTAL) do
		if inst:IsA("BasePart") then
			table.insert(
				activeTouchConnections,
				inst.Touched:Connect(function(hit: BasePart)
					handleFinishPortalTouch(inst, hit)
				end)
			)
		end
	end

	for _, inst in CollectionService:GetTagged(Constants.Tags.JUMP_PAD) do
		if inst:IsA("BasePart") then
			table.insert(
				activeTouchConnections,
				inst.Touched:Connect(function(hit: BasePart)
					handleJumpPadTouch(inst, hit)
				end)
			)
		end
	end
end

local function setupCharacter(rt: PlayerRuntime, character: Model): ()
	clearConnections(rt.characterConnections)

	local humanoid = character:WaitForChild("Humanoid", 5)
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if not humanoid or not humanoid:IsA("Humanoid") or not root or not root:IsA("BasePart") then
		return
	end
	if rt.player.Character ~= character then
		return
	end

	-- Enforce deterministic jump/walk physics on every spawn
	humanoid.UseJumpPower = false
	humanoid.JumpHeight = Constants.DEFAULT_JUMP_HEIGHT
	humanoid.WalkSpeed = Constants.DEFAULT_WALK_SPEED

	-- Move player directly to active checkpoint / lobby spawn
	task.defer(function()
		if rt.player.Character == character and humanoid.Health > 0 then
			teleportToCFrame(rt.player, rt.spawnCFrame)
			local data = DataService.getData(rt.player)
			applyTrailToCharacter(rt.player, if data then data.EquippedTrail else Constants.DEFAULT_TRAIL_ID)
			applyPhaseAura(rt.player, rt.currentPhase)
		end
	end)

	table.insert(
		rt.characterConnections,
		humanoid.Died:Connect(function()
			-- Quick zero-frustration auto respawn to checkpoint
			task.delay(0.8, function()
				if rt.player.Parent == Players and rt.player.Character == character then
					rt.player:LoadCharacter()
				end
			end)
		end)
	)
end

local function createLeaderstats(rt: PlayerRuntime): ()
	local existing = rt.player:FindFirstChild("leaderstats")
	if existing then
		existing:Destroy()
	end

	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	folder.Parent = rt.player

	local stageVal = Instance.new("IntValue")
	stageVal.Name = "Stage"
	stageVal.Value = rt.currentStage
	stageVal.Parent = folder

	local shardsVal = Instance.new("IntValue")
	shardsVal.Name = "Shards"
	shardsVal.Value = 0
	shardsVal.Parent = folder

	local bestVal = Instance.new("StringValue")
	bestVal.Name = "Best"
	bestVal.Value = "--:--.--"
	bestVal.Parent = folder

	rt.stageVal = stageVal
	rt.shardsVal = shardsVal
	rt.bestVal = bestVal
end

local function onPlayerAdded(player: Player): ()
	if not worldHandle then
		return
	end

	local rt: PlayerRuntime = {
		player = player,
		currentStage = 1,
		spawnCFrame = worldHandle.lobbySpawnCFrame,
		runStartTime = 0,
		runActive = false,
		finishedRun = false,
		currentPhase = Constants.Phases.CYAN,
		collectedShards = {},
		lastHazardTime = 0,
		lastPhaseReportTime = 0,
		lastResetTime = 0,
		lastJumpPadTime = 0,
		connections = {},
		characterConnections = {},
		stageVal = nil,
		shardsVal = nil,
		bestVal = nil,
	}
	runtimes[player.UserId] = rt
	createLeaderstats(rt)

	-- Bind character lifecycle immediately so we never miss initial spawn
	table.insert(
		rt.connections,
		player.CharacterAdded:Connect(function(character: Model)
			setupCharacter(rt, character)
		end)
	)
	table.insert(
		rt.connections,
		player.CharacterRemoving:Connect(function()
			clearConnections(rt.characterConnections)
		end)
	)

	-- Load persistent data safely (yields with fallback)
	local data = DataService.loadPlayer(player)
	if player.Parent ~= Players or runtimes[player.UserId] ~= rt then
		return
	end

	syncLeaderstats(rt)
	pushState(rt)

	-- Apply equipped trail if character already spawned while loading
	if player.Character then
		setupCharacter(rt, player.Character)
		applyTrailToCharacter(player, data.EquippedTrail)
		applyPhaseAura(player, rt.currentPhase)
	end
end

local function onPlayerRemoving(player: Player): ()
	local rt = runtimes[player.UserId]
	if rt then
		clearConnections(rt.characterConnections)
		clearConnections(rt.connections)
		runtimes[player.UserId] = nil
	end
	DataService.releasePlayer(player)
end

function GameService.init(world: WorldBuilder.WorldHandle): ()
	worldHandle = world

	evPhaseChanged = Net.getEvent("PhaseChanged")
	evStateUpdated = Net.getEvent("StateUpdated")
	evNotification = Net.getEvent("Notification")
	evRunCompleted = Net.getEvent("RunCompleted")
	evShardCollected = Net.getEvent("ShardCollected")
	evShardRespawned = Net.getEvent("ShardRespawned")
	evCheckpointReached = Net.getEvent("CheckpointReached")
	evPlayerHazardHit = Net.getEvent("PlayerHazardHit")
	evJumpPadUsed = Net.getEvent("JumpPadUsed")
	evRequestReset = Net.getEvent("RequestReset")
	evRunTimerStarted = Net.getEvent("RunTimerStarted")

	fnGetInitialState = Net.getFunction("GetInitialState")
	fnPurchaseItem = Net.getFunction("PurchaseItem")
	fnEquipTrail = Net.getFunction("EquipTrail")

	bindWorldInteractions()

	-- Phase aura sync (client already toggled locally for zero latency)
	evPhaseChanged.OnServerEvent:Connect(function(player: Player, phase: any)
		local rt = runtimes[player.UserId]
		if not rt then
			return
		end
		if phase ~= Constants.Phases.CYAN and phase ~= Constants.Phases.MAGENTA then
			return
		end
		local now = os.clock()
		if now - rt.lastPhaseReportTime < 0.05 then
			return
		end
		rt.lastPhaseReportTime = now
		rt.currentPhase = phase
		applyPhaseAura(player, phase)
	end)

	-- Reset / Speedrun request
	evRequestReset.OnServerEvent:Connect(function(player: Player, mode: any)
		local rt = runtimes[player.UserId]
		if not rt then
			return
		end
		local now = os.clock()
		if now - rt.lastResetTime < Constants.RESET_COOLDOWN then
			return
		end
		rt.lastResetTime = now

		if mode == "speedrun" then
			resetRunToLobby(rt)
		else
			respawnAtCheckpoint(rt, false)
		end
	end)

	-- Initial snapshot pull (avoids race conditions on client startup)
	fnGetInitialState.OnServerInvoke = function(player: Player): Types.PlayerStateSnapshot
		local rt = runtimes[player.UserId]
		if not rt then
			-- Wait briefly if PlayerAdded is still initializing
			local deadline = os.clock() + 5
			while not runtimes[player.UserId] and os.clock() < deadline do
				task.wait(0.05)
			end
			rt = runtimes[player.UserId]
		end
		if not rt then
			return {
				Shards = 0,
				CurrentStage = 1,
				BestTime = nil,
				RunActive = false,
				ElapsedTime = 0,
				FinishedRun = false,
				OwnedTrails = { Constants.DEFAULT_TRAIL_ID },
				EquippedTrail = Constants.DEFAULT_TRAIL_ID,
				OwnsDoubleJump = false,
				Completions = 0,
			}
		end
		return buildStateSnapshot(rt)
	end

	-- Authoritative Shop purchase
	fnPurchaseItem.OnServerInvoke = function(player: Player, category: any, itemId: any): Types.ShopActionResult
		local rt = runtimes[player.UserId]
		if not rt then
			return { ok = false, message = "Player state not ready.", state = nil }
		end
		if typeof(category) ~= "string" or typeof(itemId) ~= "string" then
			return { ok = false, message = "Invalid purchase request.", state = buildStateSnapshot(rt) }
		end

		if category == "trail" then
			local trail = Constants.findTrail(itemId)
			if not trail then
				return { ok = false, message = "Unknown trail item.", state = buildStateSnapshot(rt) }
			end
			if DataService.ownsTrail(player, itemId) then
				return { ok = false, message = "Already owned.", state = buildStateSnapshot(rt) }
			end
			if not DataService.spendShards(player, trail.cost) then
				return { ok = false, message = "Not enough Shards!", state = buildStateSnapshot(rt) }
			end
			DataService.unlockTrail(player, itemId)
			DataService.setEquippedTrail(player, itemId)
			applyTrailToCharacter(player, itemId)
			pushState(rt)
			sendToast(player, string.format("Unlocked & equipped %s!", trail.name), "gold")
			return { ok = true, message = "Purchased " .. trail.name, state = buildStateSnapshot(rt) }
		elseif category == "upgrade" then
			local upgrade = Constants.findUpgrade(itemId)
			if not upgrade or itemId ~= "double_jump" then
				return { ok = false, message = "Unknown upgrade.", state = buildStateSnapshot(rt) }
			end
			local data = DataService.getData(player)
			if data and data.OwnsDoubleJump then
				return { ok = false, message = "Already owned.", state = buildStateSnapshot(rt) }
			end
			if not DataService.spendShards(player, upgrade.cost) then
				return { ok = false, message = "Not enough Shards!", state = buildStateSnapshot(rt) }
			end
			DataService.unlockDoubleJump(player)
			pushState(rt)
			sendToast(player, "Double Jump unlocked! Press Jump mid-air.", "gold")
			return { ok = true, message = "Unlocked Double Jump!", state = buildStateSnapshot(rt) }
		end

		return { ok = false, message = "Unknown category.", state = buildStateSnapshot(rt) }
	end

	-- Authoritative Trail equip
	fnEquipTrail.OnServerInvoke = function(player: Player, trailId: any): Types.ShopActionResult
		local rt = runtimes[player.UserId]
		if not rt then
			return { ok = false, message = "Player state not ready.", state = nil }
		end
		if typeof(trailId) ~= "string" then
			return { ok = false, message = "Invalid trail ID.", state = buildStateSnapshot(rt) }
		end
		local trail = Constants.findTrail(trailId)
		if not trail then
			return { ok = false, message = "Trail not found.", state = buildStateSnapshot(rt) }
		end
		if not DataService.setEquippedTrail(player, trailId) then
			return { ok = false, message = "You don't own this trail yet.", state = buildStateSnapshot(rt) }
		end
		applyTrailToCharacter(player, trailId)
		pushState(rt)
		sendToast(player, string.format("Equipped %s", trail.name), "info")
		return { ok = true, message = "Equipped " .. trail.name, state = buildStateSnapshot(rt) }
	end

	-- Single Heartbeat watcher for kill-height & automatic run timer start
	heartbeatConn = RunService.Heartbeat:Connect(function()
		for _, rt in runtimes do
			local _, _, root = getAliveCharacter(rt.player)
			if root then
				if root.Position.Y < Constants.KILL_HEIGHT then
					respawnAtCheckpoint(rt, true)
				elseif not rt.runActive and not rt.finishedRun and root.Position.Z < Constants.RUN_START_Z_THRESHOLD then
					startRunTimerIfNeeded(rt)
				end
			end
		end
	end)

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

function GameService.shutdown(): ()
	if heartbeatConn and heartbeatConn.Connected then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end
	clearConnections(activeTouchConnections)
	for _, rt in runtimes do
		clearConnections(rt.characterConnections)
		clearConnections(rt.connections)
	end
	table.clear(runtimes)
end

return GameService
