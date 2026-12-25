--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)
local Net = require(Shared.Net)

local PhaseController = require(script.Parent.PhaseController)

local MovementController = {}

local localPlayer = Players.LocalPlayer
local evRequestReset: RemoteEvent
local evJumpPadUsed: RemoteEvent

local ownsDoubleJump = false
local hasAirJump = false
local isAirborne = false
local airborneSince = 0
local lastJumpPadLaunch = 0
local lastResetKey = 0

local charConnections: { RBXScriptConnection } = {}
local globalConnections: { RBXScriptConnection } = {}
local jumpPadConnections: { [Instance]: RBXScriptConnection } = {}
local doubleJumpListeners: { (boolean) -> () } = {}

local function clearCharConnections(): ()
	for _, conn in charConnections do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(charConnections)
end

local function spawnShockRing(position: Vector3, color: Color3, startSize: number, endSize: number): ()
	local ring = Instance.new("Part")
	ring.Name = "ShiftRunShockRing"
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.25
	ring.Size = Vector3.new(0.18, startSize, startSize)
	ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = Workspace

	local tween = TweenService:Create(
		ring,
		TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{
			Size = Vector3.new(0.08, endSize, endSize),
			Transparency = 1,
		}
	)
	tween:Play()
	task.delay(0.32, function()
		if ring.Parent then
			ring:Destroy()
		end
	end)
end

local function getAliveRootAndHumanoid(): (BasePart?, Humanoid?)
	local character = localPlayer.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return root, humanoid
end

local function fireJumpPadLaunch(power: number): ()
	local now = os.clock()
	if now - lastJumpPadLaunch < Constants.JUMP_PAD_COOLDOWN then
		return
	end
	local root, humanoid = getAliveRootAndHumanoid()
	if not root or not humanoid then
		return
	end
	lastJumpPadLaunch = now

	local vel = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(vel.X, power, vel.Z)
	humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	isAirborne = true
	airborneSince = now
	if ownsDoubleJump then
		hasAirJump = true
	end

	spawnShockRing(root.Position - Vector3.new(0, 2.5, 0), Constants.Colors.JumpPad, 2.5, 9.5)
end

local function bindJumpPad(inst: Instance): ()
	if not inst:IsA("BasePart") or jumpPadConnections[inst] then
		return
	end
	jumpPadConnections[inst] = inst.Touched:Connect(function(hit: BasePart)
		local character = localPlayer.Character
		if not character or hit.Parent ~= character then
			return
		end
		local powerAttr = inst:GetAttribute("Power")
		local power = if typeof(powerAttr) == "number" then powerAttr else Constants.JUMP_PAD_POWER
		fireJumpPadLaunch(power)
	end)
end

local function unbindJumpPad(inst: Instance): ()
	local conn = jumpPadConnections[inst]
	if conn then
		if conn.Connected then
			conn:Disconnect()
		end
		jumpPadConnections[inst] = nil
	end
end

local function bindCharacter(character: Model): ()
	clearCharConnections()

	local humanoid = character:WaitForChild("Humanoid", 5)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end

	isAirborne = false
	hasAirJump = ownsDoubleJump

	table.insert(
		charConnections,
		humanoid.StateChanged:Connect(function(_oldState: Enum.HumanoidStateType, newState: Enum.HumanoidStateType)
			if
				newState == Enum.HumanoidStateType.Landed
				or newState == Enum.HumanoidStateType.Running
				or newState == Enum.HumanoidStateType.RunningNoPhysics
				or newState == Enum.HumanoidStateType.Climbing
				or newState == Enum.HumanoidStateType.Swimming
			then
				isAirborne = false
				hasAirJump = ownsDoubleJump
			elseif newState == Enum.HumanoidStateType.Freefall or newState == Enum.HumanoidStateType.Jumping then
				if not isAirborne then
					isAirborne = true
					airborneSince = os.clock()
				end
			end
		end)
	)

	table.insert(
		charConnections,
		humanoid.Died:Connect(function()
			isAirborne = false
			hasAirJump = false
		end)
	)
end

function MovementController.setOwnsDoubleJump(owned: boolean): ()
	ownsDoubleJump = owned
	if owned and not isAirborne then
		hasAirJump = true
	end
	for _, cb in doubleJumpListeners do
		cb(owned)
	end
end

function MovementController.onDoubleJumpChanged(callback: (boolean) -> ()): ()
	table.insert(doubleJumpListeners, callback)
end

function MovementController.tryDoubleJump(): boolean
	if not ownsDoubleJump or not hasAirJump or not isAirborne then
		return false
	end
	if os.clock() - airborneSince < 0.12 then
		return false
	end
	local root, humanoid = getAliveRootAndHumanoid()
	if not root or not humanoid then
		return false
	end

	hasAirJump = false
	local vel = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(vel.X, Constants.DOUBLE_JUMP_POWER, vel.Z)
	humanoid:ChangeState(Enum.HumanoidStateType.Jumping)

	local ringColor = if PhaseController.getPhase() == Constants.Phases.CYAN
		then Constants.Colors.Cyan
		else Constants.Colors.Magenta
	spawnShockRing(root.Position - Vector3.new(0, 2.2, 0), ringColor, 1.8, 7.2)
	return true
end

function MovementController.requestReset(mode: "checkpoint" | "speedrun"): ()
	local now = os.clock()
	if now - lastResetKey < Constants.RESET_COOLDOWN then
		return
	end
	lastResetKey = now
	if mode == "speedrun" then
		PhaseController.resetToCyan()
	end
	evRequestReset:FireServer(mode)
end

function MovementController.init(): ()
	evRequestReset = Net.getEvent("RequestReset")
	evJumpPadUsed = Net.getEvent("JumpPadUsed")

	-- Bind existing and future JumpPads
	for _, inst in CollectionService:GetTagged(Constants.Tags.JUMP_PAD) do
		bindJumpPad(inst)
	end
	table.insert(globalConnections, CollectionService:GetInstanceAddedSignal(Constants.Tags.JUMP_PAD):Connect(bindJumpPad))
	table.insert(
		globalConnections,
		CollectionService:GetInstanceRemovedSignal(Constants.Tags.JUMP_PAD):Connect(unbindJumpPad)
	)

	-- Backup server confirmation
	table.insert(
		globalConnections,
		evJumpPadUsed.OnClientEvent:Connect(function(power: any)
			if typeof(power) == "number" then
				fireJumpPadLaunch(power)
			end
		end)
	)

	-- Double jump trigger (works for both PC Spacebar and Mobile Jump button)
	table.insert(
		globalConnections,
		UserInputService.JumpRequest:Connect(function()
			MovementController.tryDoubleJump()
		end)
	)

	-- Quick checkpoint reset shortcut (R)
	table.insert(
		globalConnections,
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if gameProcessed then
				return
			end
			if input.KeyCode == Enum.KeyCode.R then
				MovementController.requestReset("checkpoint")
			end
		end)
	)

	-- Character bindings
	if localPlayer.Character then
		bindCharacter(localPlayer.Character)
	end
	table.insert(globalConnections, localPlayer.CharacterAdded:Connect(bindCharacter))
	table.insert(globalConnections, localPlayer.CharacterRemoving:Connect(clearCharConnections))
end

function MovementController.destroy(): ()
	clearCharConnections()
	for _, conn in globalConnections do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(globalConnections)
	for inst, conn in jumpPadConnections do
		if conn.Connected then
			conn:Disconnect()
		end
		jumpPadConnections[inst] = nil
	end
	table.clear(doubleJumpListeners)
end

return MovementController
