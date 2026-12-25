--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)
local Net = require(Shared.Net)
local Types = require(Shared.Types)

local PhaseController = {}

local currentPhase: Types.PhaseType = Constants.Phases.CYAN
local lastToggleTime = 0
local baseFov = 70
local activeFovTween: Tween? = nil

local evPhaseChanged: RemoteEvent
local listeners: { (Types.PhaseType) -> () } = {}
local inputConn: RBXScriptConnection? = nil
local cyanAddedConn: RBXScriptConnection? = nil
local magentaAddedConn: RBXScriptConnection? = nil

local function applyVisualToPart(part: Instance, isSolid: boolean): ()
	if not part:IsA("BasePart") then
		return
	end
	part.CanCollide = isSolid
	part.Transparency = if isSolid
		then Constants.PlatformVisuals.SOLID_TRANSPARENCY
		else Constants.PlatformVisuals.GHOST_TRANSPARENCY

	local outline = part:FindFirstChild("PhaseOutline")
	if outline and outline:IsA("SelectionBox") then
		outline.Transparency = if isSolid
			then Constants.PlatformVisuals.OUTLINE_SOLID_TRANSPARENCY
			else Constants.PlatformVisuals.OUTLINE_GHOST_TRANSPARENCY
		outline.LineThickness = if isSolid
			then Constants.PlatformVisuals.OUTLINE_SOLID_THICKNESS
			else Constants.PlatformVisuals.OUTLINE_GHOST_THICKNESS
		outline.SurfaceTransparency = if isSolid
			then Constants.PlatformVisuals.OUTLINE_SOLID_SURFACE
			else Constants.PlatformVisuals.OUTLINE_GHOST_SURFACE
	end
end

local function applyPhaseToWorld(phase: Types.PhaseType): ()
	local cyanSolid = (phase == Constants.Phases.CYAN)
	local magentaSolid = (phase == Constants.Phases.MAGENTA)

	for _, inst in CollectionService:GetTagged(Constants.Tags.PHASE_CYAN) do
		applyVisualToPart(inst, cyanSolid)
	end
	for _, inst in CollectionService:GetTagged(Constants.Tags.PHASE_MAGENTA) do
		applyVisualToPart(inst, magentaSolid)
	end
end

local function playFovPulse(): ()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	if activeFovTween then
		activeFovTween:Cancel()
		activeFovTween = nil
	end

	camera.FieldOfView = baseFov + 4.5
	local tween = TweenService:Create(
		camera,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ FieldOfView = baseFov }
	)
	activeFovTween = tween
	tween:Play()
end

function PhaseController.getPhase(): Types.PhaseType
	return currentPhase
end

function PhaseController.onPhaseChanged(callback: (Types.PhaseType) -> ()): ()
	table.insert(listeners, callback)
end

function PhaseController.setPhase(newPhase: Types.PhaseType, silent: boolean?): ()
	if newPhase ~= Constants.Phases.CYAN and newPhase ~= Constants.Phases.MAGENTA then
		return
	end
	currentPhase = newPhase
	applyPhaseToWorld(currentPhase)

	if not silent then
		playFovPulse()
		evPhaseChanged:FireServer(currentPhase)
	end

	for _, cb in listeners do
		cb(currentPhase)
	end
end

function PhaseController.togglePhase(): boolean
	local now = os.clock()
	if now - lastToggleTime < Constants.PHASE_COOLDOWN then
		return false
	end
	lastToggleTime = now

	local nextPhase: Types.PhaseType = if currentPhase == Constants.Phases.CYAN
		then Constants.Phases.MAGENTA
		else Constants.Phases.CYAN

	PhaseController.setPhase(nextPhase, false)
	return true
end

function PhaseController.resetToCyan(): ()
	PhaseController.setPhase(Constants.Phases.CYAN, false)
end

function PhaseController.init(): ()
	evPhaseChanged = Net.getEvent("PhaseChanged")

	local camera = Workspace.CurrentCamera
	if camera then
		baseFov = camera.FieldOfView
	end

	-- Apply initial CYAN phase immediately
	applyPhaseToWorld(currentPhase)

	-- Ensure any streamed/dynamically added phase platforms match current phase
	cyanAddedConn = CollectionService:GetInstanceAddedSignal(Constants.Tags.PHASE_CYAN):Connect(function(inst)
		applyVisualToPart(inst, currentPhase == Constants.Phases.CYAN)
	end)
	magentaAddedConn = CollectionService:GetInstanceAddedSignal(Constants.Tags.PHASE_MAGENTA):Connect(function(inst)
		applyVisualToPart(inst, currentPhase == Constants.Phases.MAGENTA)
	end)

	-- Keyboard bindings: E, Q, LeftShift, RightShift
	inputConn = UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		local key = input.KeyCode
		if
			key == Enum.KeyCode.E
			or key == Enum.KeyCode.Q
			or key == Enum.KeyCode.LeftShift
			or key == Enum.KeyCode.RightShift
		then
			PhaseController.togglePhase()
		end
	end)
end

function PhaseController.destroy(): ()
	if inputConn and inputConn.Connected then
		inputConn:Disconnect()
	end
	if cyanAddedConn and cyanAddedConn.Connected then
		cyanAddedConn:Disconnect()
	end
	if magentaAddedConn and magentaAddedConn.Connected then
		magentaAddedConn:Disconnect()
	end
	if activeFovTween then
		activeFovTween:Cancel()
	end
	table.clear(listeners)
end

return PhaseController
