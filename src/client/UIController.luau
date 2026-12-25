--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)
local Net = require(Shared.Net)
local Types = require(Shared.Types)

local PhaseController = require(script.Parent.PhaseController)
local MovementController = require(script.Parent.MovementController)

local UIController = {}

local localPlayer = Players.LocalPlayer
local isTouchDevice = UserInputService.TouchEnabled

local screenGui: ScreenGui
local uiScale: UIScale

-- State cache
local currentState: Types.PlayerStateSnapshot = {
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

local localRunStartClock = 0
local isMuted = false
local shopBusy = false
local hiddenShards: { [string]: boolean } = {}
local shardPartsById: { [string]: BasePart } = {}

-- Dynamic UI refs
local lblStage: TextLabel
local lblTimer: TextLabel
local lblBest: TextLabel
local lblShards: TextLabel
local btnMute: TextButton
local phaseButton: TextButton
local phaseButtonStroke: UIStroke
local phaseButtonTitle: TextLabel
local phaseButtonHint: TextLabel
local doubleJumpBtn: TextButton?
local vignetteStroke: UIStroke

local shopOverlay: Frame
local shopShardsLabel: TextLabel
local shopScroll: ScrollingFrame

local completeOverlay: Frame
local completeTimeLabel: TextLabel
local completeBestLabel: TextLabel
local completeNewBestBadge: TextLabel
local completeBonusLabel: TextLabel
local completeRunsLabel: TextLabel

local toastContainer: Frame

local activeConnections: { RBXScriptConnection } = {}
local evStateUpdated: RemoteEvent
local evNotification: RemoteEvent
local evRunCompleted: RemoteEvent
local evShardCollected: RemoteEvent
local evShardRespawned: RemoteEvent
local evCheckpointReached: RemoteEvent
local evPlayerHazardHit: RemoteEvent
local evRunTimerStarted: RemoteEvent

local fnGetInitialState: RemoteFunction
local fnPurchaseItem: RemoteFunction
local fnEquipTrail: RemoteFunction

local function addCorner(parent: GuiObject, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function addStroke(parent: GuiObject, color: Color3, thickness: number, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function ownsTrailLocal(trailId: string): boolean
	for _, id in currentState.OwnedTrails do
		if id == trailId then
			return true
		end
	end
	return false
end

local function flashVignette(color: Color3, startAlpha: number, duration: number): ()
	if not vignetteStroke then
		return
	end
	vignetteStroke.Color = color
	vignetteStroke.Transparency = startAlpha
	TweenService:Create(
		vignetteStroke,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	):Play()
end

local function showToast(text: string, kind: Types.ToastKind): ()
	local accent = Constants.Colors.Cyan
	if kind == "success" then
		accent = Constants.Colors.Success
	elseif kind == "warn" then
		accent = Constants.Colors.Warn
	elseif kind == "error" then
		accent = Constants.Colors.Error
	elseif kind == "gold" then
		accent = Constants.Colors.Shard
	end

	local toast = Instance.new("Frame")
	toast.Size = UDim2.new(0, 320, 0, 36)
	toast.BackgroundColor3 = Constants.Colors.BgPanel
	toast.BackgroundTransparency = 0.08
	toast.BorderSizePixel = 0
	toast.Parent = toastContainer
	addCorner(toast, 10)
	local stroke = addStroke(toast, accent, 1.5, 0.1)

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -20, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.Font = Enum.Font.GothamBold
	label.Text = text
	label.TextColor3 = Constants.Colors.TextPrimary
	label.TextSize = 14
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = toast

	toast.BackgroundTransparency = 1
	label.TextTransparency = 1
	stroke.Transparency = 1

	TweenService:Create(toast, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0.1,
	}):Play()
	TweenService:Create(label, TweenInfo.new(0.18), { TextTransparency = 0 }):Play()
	TweenService:Create(stroke, TweenInfo.new(0.18), { Transparency = 0.05 }):Play()

	task.delay(2.5, function()
		if not toast.Parent then
			return
		end
		local out = TweenService:Create(toast, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
		})
		TweenService:Create(label, TweenInfo.new(0.28), { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, TweenInfo.new(0.28), { Transparency = 1 }):Play()
		out:Play()
		out.Completed:Wait()
		if toast.Parent then
			toast:Destroy()
		end
	end)
end

local function spawnShardBurst(pos: Vector3, isBonus: boolean): ()
	local color = if isBonus then Constants.Colors.BonusShard else Constants.Colors.Shard
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.5, 0.5, 0.5)
	anchor.Position = pos
	anchor.Parent = Workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Speed = NumberRange.new(10, 22)
	emitter.Lifetime = NumberRange.new(0.25, 0.55)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Rate = 0
	emitter.Parent = anchor
	emitter:Emit(18)

	task.delay(0.7, function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
end

local function setShardVisualHidden(shardId: string, hidden: boolean): ()
	hiddenShards[shardId] = if hidden then true else nil
	local part = shardPartsById[shardId]
	if not part or not part.Parent then
		return
	end
	part.Transparency = if hidden then 1 else 0
	local light = part:FindFirstChildOfClass("PointLight")
	if light then
		light.Enabled = not hidden
	end
end

local function updateActiveCheckpointHighlight(activeStage: number): ()
	for _, cp in CollectionService:GetTagged(Constants.Tags.CHECKPOINT) do
		if cp:IsA("BasePart") then
			local stageAttr = cp:GetAttribute("Stage")
			local isCurrent = (typeof(stageAttr) == "number" and stageAttr == activeStage)
			for _, child in cp:GetChildren() do
				if child:IsA("BasePart") and child:GetAttribute("IsCheckpointGlow") == true then
					child.Color = if isCurrent
						then Constants.Colors.CheckpointActive
						else Constants.Colors.CheckpointIdle
					child.Transparency = if isCurrent then 0.12 else 0.62
				end
			end
		end
	end
end

local function updatePhaseUI(phase: Types.PhaseType): ()
	local isCyan = (phase == Constants.Phases.CYAN)
	local accent = if isCyan then Constants.Colors.Cyan else Constants.Colors.Magenta
	phaseButtonStroke.Color = accent
	phaseButtonTitle.Text = if isCyan then "CYAN" else "MAGENTA"
	phaseButtonTitle.TextColor3 = accent
	phaseButton.BackgroundColor3 = if isCyan then Color3.fromRGB(10, 30, 44) else Color3.fromRGB(40, 12, 36)
	flashVignette(accent, 0.32, 0.28)
end

local function updateHUD(): ()
	lblStage.Text = string.format("STAGE %02d / %02d", currentState.CurrentStage, Constants.TOTAL_STAGES)
	lblShards.Text = tostring(currentState.Shards)
	lblBest.Text = "BEST " .. Constants.formatTime(currentState.BestTime)
	shopShardsLabel.Text = string.format("SHARDS: %d", currentState.Shards)
	if doubleJumpBtn then
		doubleJumpBtn.Visible = isTouchDevice and currentState.OwnsDoubleJump
	end
end

local function rebuildShopItems(): ()
	for _, child in shopScroll:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end

	local order = 0

	local function makeSectionHeader(text: string): ()
		order += 1
		local h = Instance.new("TextLabel")
		h.LayoutOrder = order
		h.Size = UDim2.new(1, -8, 0, 26)
		h.BackgroundTransparency = 1
		h.Font = Enum.Font.GothamBlack
		h.Text = text
		h.TextSize = 14
		h.TextColor3 = Constants.Colors.Cyan
		h.TextXAlignment = Enum.TextXAlignment.Left
		h.Parent = shopScroll
	end

	makeSectionHeader("TRAILS")

	for _, trail in Constants.Shop.Trails do
		order += 1
		local owned = ownsTrailLocal(trail.id)
		local equipped = (currentState.EquippedTrail == trail.id)

		local card = Instance.new("Frame")
		card.LayoutOrder = order
		card.Size = UDim2.new(1, -8, 0, 68)
		card.BackgroundColor3 = Constants.Colors.BgPanelLight
		card.BorderSizePixel = 0
		card.Parent = shopScroll
		addCorner(card, 10)
		addStroke(
			card,
			if equipped then Constants.Colors.Success elseif owned then Constants.Colors.BorderSubtle else Constants.Colors.CyanDeep,
			if equipped then 1.8 else 1.2,
			0.15
		)

		-- Procedural gradient preview swatch (zero external textures!)
		local swatch = Instance.new("Frame")
		swatch.Size = UDim2.new(0, 56, 0, 14)
		swatch.Position = UDim2.new(0, 14, 0, 14)
		swatch.BackgroundColor3 = Color3.new(1, 1, 1)
		swatch.BorderSizePixel = 0
		swatch.Parent = card
		addCorner(swatch, 7)

		local grad = Instance.new("UIGradient")
		grad.Color = Constants.makeColorSequence(trail.colors)
		grad.Parent = swatch

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.new(0, 80, 0, 8)
		title.Size = UDim2.new(1, -210, 0, 24)
		title.Font = Enum.Font.GothamBold
		title.Text = trail.name
		title.TextColor3 = Constants.Colors.TextPrimary
		title.TextSize = 16
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Parent = card

		local desc = Instance.new("TextLabel")
		desc.BackgroundTransparency = 1
		desc.Position = UDim2.new(0, 14, 0, 36)
		desc.Size = UDim2.new(1, -155, 0, 22)
		desc.Font = Enum.Font.Gotham
		desc.Text = trail.description
		desc.TextColor3 = Constants.Colors.TextMuted
		desc.TextSize = 12
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		desc.Parent = card

		local actionBtn = Instance.new("TextButton")
		actionBtn.AnchorPoint = Vector2.new(1, 0.5)
		actionBtn.Position = UDim2.new(1, -12, 0.5, 0)
		actionBtn.Size = UDim2.new(0, 118, 0, 38)
		actionBtn.Font = Enum.Font.GothamBlack
		actionBtn.TextSize = 13
		actionBtn.BorderSizePixel = 0
		actionBtn.AutoButtonColor = not equipped
		actionBtn.Parent = card
		addCorner(actionBtn, 8)

		if equipped then
			actionBtn.Text = "EQUIPPED"
			actionBtn.TextColor3 = Constants.Colors.BgDark
			actionBtn.BackgroundColor3 = Constants.Colors.Success
		elseif owned then
			actionBtn.Text = "EQUIP"
			actionBtn.TextColor3 = Constants.Colors.TextPrimary
			actionBtn.BackgroundColor3 = Constants.Colors.CyanDeep
		else
			local canAfford = currentState.Shards >= trail.cost
			actionBtn.Text = string.format("%d SHARDS", trail.cost)
			actionBtn.TextColor3 = if canAfford then Constants.Colors.BgDark else Constants.Colors.TextMuted
			actionBtn.BackgroundColor3 = if canAfford then Constants.Colors.Shard else Constants.Colors.BgPanel
		end

		actionBtn.Activated:Connect(function()
			if shopBusy or equipped then
				return
			end
			shopBusy = true
			if owned then
				local ok, res = pcall(function()
					return fnEquipTrail:InvokeServer(trail.id)
				end)
				if ok and typeof(res) == "table" and res.state then
					currentState = res.state
					updateHUD()
					rebuildShopItems()
				end
			else
				local ok, res = pcall(function()
					return fnPurchaseItem:InvokeServer("trail", trail.id)
				end)
				if ok and typeof(res) == "table" then
					if res.state then
						currentState = res.state
					end
					if not res.ok and typeof(res.message) == "string" then
						showToast(res.message, "error")
					end
					updateHUD()
					rebuildShopItems()
				end
			end
			shopBusy = false
		end)
	end

	makeSectionHeader("UPGRADES")

	for _, upg in Constants.Shop.Upgrades do
		order += 1
		local owned = (upg.id == "double_jump" and currentState.OwnsDoubleJump)

		local card = Instance.new("Frame")
		card.LayoutOrder = order
		card.Size = UDim2.new(1, -8, 0, 68)
		card.BackgroundColor3 = Constants.Colors.BgPanelLight
		card.BorderSizePixel = 0
		card.Parent = shopScroll
		addCorner(card, 10)
		addStroke(card, if owned then Constants.Colors.Success else Constants.Colors.MagentaDeep, 1.4, 0.15)

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.new(0, 14, 0, 9)
		title.Size = UDim2.new(1, -155, 0, 24)
		title.Font = Enum.Font.GothamBold
		title.Text = upg.name
		title.TextColor3 = Constants.Colors.TextPrimary
		title.TextSize = 16
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Parent = card

		local desc = Instance.new("TextLabel")
		desc.BackgroundTransparency = 1
		desc.Position = UDim2.new(0, 14, 0, 36)
		desc.Size = UDim2.new(1, -155, 0, 22)
		desc.Font = Enum.Font.Gotham
		desc.Text = upg.description
		desc.TextColor3 = Constants.Colors.TextMuted
		desc.TextSize = 12
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextTruncate = Enum.TextTruncate.AtEnd
		desc.Parent = card

		local actionBtn = Instance.new("TextButton")
		actionBtn.AnchorPoint = Vector2.new(1, 0.5)
		actionBtn.Position = UDim2.new(1, -12, 0.5, 0)
		actionBtn.Size = UDim2.new(0, 118, 0, 38)
		actionBtn.Font = Enum.Font.GothamBlack
		actionBtn.TextSize = 13
		actionBtn.BorderSizePixel = 0
		actionBtn.AutoButtonColor = not owned
		actionBtn.Parent = card
		addCorner(actionBtn, 8)

		if owned then
			actionBtn.Text = "OWNED"
			actionBtn.TextColor3 = Constants.Colors.BgDark
			actionBtn.BackgroundColor3 = Constants.Colors.Success
		else
			local canAfford = currentState.Shards >= upg.cost
			actionBtn.Text = string.format("%d SHARDS", upg.cost)
			actionBtn.TextColor3 = if canAfford then Constants.Colors.BgDark else Constants.Colors.TextMuted
			actionBtn.BackgroundColor3 = if canAfford then Constants.Colors.Shard else Constants.Colors.BgPanel
		end

		actionBtn.Activated:Connect(function()
			if shopBusy or owned then
				return
			end
			shopBusy = true
			local ok, res = pcall(function()
				return fnPurchaseItem:InvokeServer("upgrade", upg.id)
			end)
			if ok and typeof(res) == "table" then
				if res.state then
					currentState = res.state
					MovementController.setOwnsDoubleJump(currentState.OwnsDoubleJump)
				end
				if not res.ok and typeof(res.message) == "string" then
					showToast(res.message, "error")
				end
				updateHUD()
				rebuildShopItems()
			end
			shopBusy = false
		end)
	end
end

local function applyServerState(state: Types.PlayerStateSnapshot): ()
	currentState = state
	if state.RunActive then
		localRunStartClock = os.clock() - state.ElapsedTime
	else
		localRunStartClock = 0
	end
	MovementController.setOwnsDoubleJump(state.OwnsDoubleJump)
	updateActiveCheckpointHighlight(state.CurrentStage)
	updateHUD()
	if shopOverlay.Visible then
		rebuildShopItems()
	end
end

local function updateResponsiveScale(): ()
	local camera = Workspace.CurrentCamera
	if not camera or not uiScale then
		return
	end
	local view = camera.ViewportSize
	local scale = math.clamp(math.min(view.X / 1280, view.Y / 720), 0.58, 1.15)
	uiScale.Scale = scale
end

local function buildInterface(): ()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("ShiftRunHUD")
	if existing then
		existing:Destroy()
	end

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "ShiftRunHUD"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui

	-- Subtle full-screen phase / hazard edge pulse vignette
	local vignette = Instance.new("Frame")
	vignette.Name = "Vignette"
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundTransparency = 1
	vignette.ZIndex = 1
	vignette.Parent = screenGui
	vignetteStroke = addStroke(vignette, Constants.Colors.Cyan, 8, 1)

	local hudRoot = Instance.new("Frame")
	hudRoot.Name = "HUDRoot"
	hudRoot.Size = UDim2.fromScale(1, 1)
	hudRoot.BackgroundTransparency = 1
	hudRoot.ZIndex = 2
	hudRoot.Parent = screenGui

	uiScale = Instance.new("UIScale")
	uiScale.Parent = hudRoot
	updateResponsiveScale()

	-- TOP CENTER: Stage / Timer / Best Pill
	local topPill = Instance.new("Frame")
	topPill.Name = "TopStatusPill"
	topPill.AnchorPoint = Vector2.new(0.5, 0)
	topPill.Position = UDim2.new(0.5, 0, 0, 14)
	topPill.Size = UDim2.new(0, 296, 0, 56)
	topPill.BackgroundColor3 = Constants.Colors.BgPanel
	topPill.BackgroundTransparency = 0.14
	topPill.BorderSizePixel = 0
	topPill.Parent = hudRoot
	addCorner(topPill, 14)
	addStroke(topPill, Constants.Colors.Cyan, 1.5, 0.35)

	lblStage = Instance.new("TextLabel")
	lblStage.BackgroundTransparency = 1
	lblStage.Position = UDim2.new(0, 14, 0, 7)
	lblStage.Size = UDim2.new(0.5, -14, 0, 18)
	lblStage.Font = Enum.Font.GothamBlack
	lblStage.Text = "STAGE 01 / 10"
	lblStage.TextColor3 = Constants.Colors.Cyan
	lblStage.TextSize = 14
	lblStage.TextXAlignment = Enum.TextXAlignment.Left
	lblStage.Parent = topPill

	lblBest = Instance.new("TextLabel")
	lblBest.BackgroundTransparency = 1
	lblBest.Position = UDim2.new(0.5, 0, 0, 7)
	lblBest.Size = UDim2.new(0.5, -14, 0, 18)
	lblBest.Font = Enum.Font.GothamBold
	lblBest.Text = "BEST --:--.--"
	lblBest.TextColor3 = Constants.Colors.TextMuted
	lblBest.TextSize = 12
	lblBest.TextXAlignment = Enum.TextXAlignment.Right
	lblBest.Parent = topPill

	lblTimer = Instance.new("TextLabel")
	lblTimer.BackgroundTransparency = 1
	lblTimer.Position = UDim2.new(0, 14, 0, 26)
	lblTimer.Size = UDim2.new(1, -28, 0, 26)
	lblTimer.Font = Enum.Font.Code
	lblTimer.Text = "00:00.00"
	lblTimer.TextColor3 = Constants.Colors.TextPrimary
	lblTimer.TextSize = 23
	lblTimer.TextXAlignment = Enum.TextXAlignment.Center
	lblTimer.Parent = topPill

	-- TOP RIGHT: Shards + Utility Controls
	local topRight = Instance.new("Frame")
	topRight.Name = "TopRightBar"
	topRight.AnchorPoint = Vector2.new(1, 0)
	topRight.Position = UDim2.new(1, -16, 0, 16)
	topRight.Size = UDim2.new(0, 316, 0, 40)
	topRight.BackgroundTransparency = 1
	topRight.Parent = hudRoot

	local topRightLayout = Instance.new("UIListLayout")
	topRightLayout.FillDirection = Enum.FillDirection.Horizontal
	topRightLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	topRightLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	topRightLayout.Padding = UDim.new(0, 6)
	topRightLayout.Parent = topRight

	-- Shard Pill
	local shardPill = Instance.new("Frame")
	shardPill.LayoutOrder = 1
	shardPill.Size = UDim2.new(0, 92, 0, 38)
	shardPill.BackgroundColor3 = Constants.Colors.BgPanel
	shardPill.BackgroundTransparency = 0.14
	shardPill.BorderSizePixel = 0
	shardPill.Parent = topRight
	addCorner(shardPill, 10)
	addStroke(shardPill, Constants.Colors.Shard, 1.5, 0.2)

	local diamond = Instance.new("Frame")
	diamond.AnchorPoint = Vector2.new(0, 0.5)
	diamond.Position = UDim2.new(0, 11, 0.5, 0)
	diamond.Size = UDim2.new(0, 12, 0, 12)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = Constants.Colors.Shard
	diamond.BorderSizePixel = 0
	diamond.Parent = shardPill

	lblShards = Instance.new("TextLabel")
	lblShards.BackgroundTransparency = 1
	lblShards.Position = UDim2.new(0, 29, 0, 0)
	lblShards.Size = UDim2.new(1, -35, 1, 0)
	lblShards.Font = Enum.Font.GothamBlack
	lblShards.Text = "0"
	lblShards.TextColor3 = Constants.Colors.Shard
	lblShards.TextSize = 15
	lblShards.TextXAlignment = Enum.TextXAlignment.Left
	lblShards.Parent = shardPill

	local function makeTopButton(order: number, width: number, text: string, strokeColor: Color3): TextButton
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = order
		btn.Size = UDim2.new(0, width, 0, 38)
		btn.BackgroundColor3 = Constants.Colors.BgPanel
		btn.BackgroundTransparency = 0.14
		btn.Font = Enum.Font.GothamBlack
		btn.Text = text
		btn.TextColor3 = Constants.Colors.TextPrimary
		btn.TextSize = 12
		btn.BorderSizePixel = 0
		btn.Parent = topRight
		addCorner(btn, 10)
		addStroke(btn, strokeColor, 1.4, 0.25)
		return btn
	end

	local btnShop = makeTopButton(2, 66, "SHOP", Constants.Colors.Magenta)
	local btnReset = makeTopButton(3, 66, "RESET", Constants.Colors.BorderSubtle)
	btnMute = makeTopButton(4, 66, "SFX ON", Constants.Colors.CyanDeep)

	btnShop.Activated:Connect(function()
		completeOverlay.Visible = false
		shopOverlay.Visible = not shopOverlay.Visible
		if shopOverlay.Visible then
			rebuildShopItems()
		end
	end)

	btnReset.Activated:Connect(function()
		MovementController.requestReset("checkpoint")
		showToast("Respawned at checkpoint", "info")
	end)

	btnMute.Activated:Connect(function()
		isMuted = not isMuted
		btnMute.Text = if isMuted then "MUTED" else "SFX ON"
		btnMute.TextColor3 = if isMuted then Constants.Colors.TextMuted else Constants.Colors.TextPrimary
		-- Note: Visual/procedural audio hook gated by isMuted (zero external rbxassetid:// used).
	end)

	-- Toast container directly under top status pill
	toastContainer = Instance.new("Frame")
	toastContainer.Name = "Toasts"
	toastContainer.AnchorPoint = Vector2.new(0.5, 0)
	toastContainer.Position = UDim2.new(0.5, 0, 0, 82)
	toastContainer.Size = UDim2.new(0, 340, 0, 140)
	toastContainer.BackgroundTransparency = 1
	toastContainer.Parent = hudRoot

	local toastLayout = Instance.new("UIListLayout")
	toastLayout.FillDirection = Enum.FillDirection.Vertical
	toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	toastLayout.Padding = UDim.new(0, 6)
	toastLayout.Parent = toastContainer

	-- PHASE SHIFT BUTTON (Bottom-center on PC, thumb-friendly right-side on Mobile)
	phaseButton = Instance.new("TextButton")
	phaseButton.Name = "PhaseShiftButton"
	phaseButton.Text = ""
	phaseButton.BorderSizePixel = 0
	phaseButton.BackgroundColor3 = Color3.fromRGB(10, 30, 44)
	phaseButton.BackgroundTransparency = 0.08
	phaseButton.AutoButtonColor = true
	phaseButton.Parent = hudRoot

	if isTouchDevice then
		phaseButton.AnchorPoint = Vector2.new(1, 1)
		phaseButton.Position = UDim2.new(1, -24, 1, -138)
		phaseButton.Size = UDim2.new(0, 118, 0, 64)
		addCorner(phaseButton, 18)
	else
		phaseButton.AnchorPoint = Vector2.new(0.5, 1)
		phaseButton.Position = UDim2.new(0.5, 0, 1, -26)
		phaseButton.Size = UDim2.new(0, 224, 0, 58)
		addCorner(phaseButton, 16)
	end

	phaseButtonStroke = addStroke(phaseButton, Constants.Colors.Cyan, 2.5, 0)

	phaseButtonTitle = Instance.new("TextLabel")
	phaseButtonTitle.BackgroundTransparency = 1
	phaseButtonTitle.Position = UDim2.new(0, 0, 0, 6)
	phaseButtonTitle.Size = UDim2.new(1, 0, 0, 28)
	phaseButtonTitle.Font = Enum.Font.GothamBlack
	phaseButtonTitle.Text = "CYAN"
	phaseButtonTitle.TextColor3 = Constants.Colors.Cyan
	phaseButtonTitle.TextSize = if isTouchDevice then 19 else 22
	phaseButtonTitle.Parent = phaseButton

	phaseButtonHint = Instance.new("TextLabel")
	phaseButtonHint.BackgroundTransparency = 1
	phaseButtonHint.Position = UDim2.new(0, 0, 1, -22)
	phaseButtonHint.Size = UDim2.new(1, 0, 0, 18)
	phaseButtonHint.Font = Enum.Font.GothamBold
	phaseButtonHint.Text = if isTouchDevice then "TAP TO SHIFT" else "[E / Q / SHIFT]  •  [R] RESET"
	phaseButtonHint.TextColor3 = Constants.Colors.TextMuted
	phaseButtonHint.TextSize = if isTouchDevice then 10 else 11
	phaseButtonHint.Parent = phaseButton

	phaseButton.Activated:Connect(function()
		PhaseController.togglePhase()
	end)

	-- Mobile-only Double Jump touch button (visible once owned)
	if isTouchDevice then
		local djBtn = Instance.new("TextButton")
		djBtn.Name = "DoubleJumpButton"
		djBtn.AnchorPoint = Vector2.new(1, 1)
		djBtn.Position = UDim2.new(1, -152, 1, -138)
		djBtn.Size = UDim2.new(0, 88, 0, 64)
		djBtn.BackgroundColor3 = Constants.Colors.BgPanel
		djBtn.BackgroundTransparency = 0.08
		djBtn.Font = Enum.Font.GothamBlack
		djBtn.Text = "2X\nJUMP"
		djBtn.TextColor3 = Constants.Colors.Success
		djBtn.TextSize = 14
		djBtn.Visible = false
		djBtn.BorderSizePixel = 0
		djBtn.Parent = hudRoot
		addCorner(djBtn, 16)
		addStroke(djBtn, Constants.Colors.Success, 2, 0.1)

		djBtn.Activated:Connect(function()
			MovementController.tryDoubleJump()
		end)
		doubleJumpBtn = djBtn
	end

	-- SHOP MODAL
	shopOverlay = Instance.new("Frame")
	shopOverlay.Name = "ShopOverlay"
	shopOverlay.Size = UDim2.fromScale(1, 1)
	shopOverlay.BackgroundColor3 = Color3.fromRGB(4, 6, 12)
	shopOverlay.BackgroundTransparency = 0.42
	shopOverlay.Visible = false
	shopOverlay.ZIndex = 10
	shopOverlay.Parent = screenGui

	local shopCard = Instance.new("Frame")
	shopCard.AnchorPoint = Vector2.new(0.5, 0.5)
	shopCard.Position = UDim2.fromScale(0.5, 0.5)
	shopCard.Size = UDim2.new(0.92, 0, 0.78, 0)
	shopCard.BackgroundColor3 = Constants.Colors.BgPanel
	shopCard.BorderSizePixel = 0
	shopCard.Parent = shopOverlay
	addCorner(shopCard, 16)
	addStroke(shopCard, Constants.Colors.Cyan, 2, 0.15)

	local shopConstraint = Instance.new("UISizeConstraint")
	shopConstraint.MaxSize = Vector2.new(540, 520)
	shopConstraint.MinSize = Vector2.new(300, 320)
	shopConstraint.Parent = shopCard

	local shopHeader = Instance.new("TextLabel")
	shopHeader.BackgroundTransparency = 1
	shopHeader.Position = UDim2.new(0, 20, 0, 14)
	shopHeader.Size = UDim2.new(0.55, 0, 0, 32)
	shopHeader.Font = Enum.Font.GothamBlack
	shopHeader.Text = "CYBER SHOP"
	shopHeader.TextColor3 = Constants.Colors.TextPrimary
	shopHeader.TextSize = 22
	shopHeader.TextXAlignment = Enum.TextXAlignment.Left
	shopHeader.Parent = shopCard

	shopShardsLabel = Instance.new("TextLabel")
	shopShardsLabel.BackgroundTransparency = 1
	shopShardsLabel.Position = UDim2.new(0, 20, 0, 44)
	shopShardsLabel.Size = UDim2.new(0.6, 0, 0, 20)
	shopShardsLabel.Font = Enum.Font.GothamBold
	shopShardsLabel.Text = "SHARDS: 0"
	shopShardsLabel.TextColor3 = Constants.Colors.Shard
	shopShardsLabel.TextSize = 13
	shopShardsLabel.TextXAlignment = Enum.TextXAlignment.Left
	shopShardsLabel.Parent = shopCard

	local closeShop = Instance.new("TextButton")
	closeShop.AnchorPoint = Vector2.new(1, 0)
	closeShop.Position = UDim2.new(1, -16, 0, 16)
	closeShop.Size = UDim2.new(0, 36, 0, 36)
	closeShop.BackgroundColor3 = Constants.Colors.BgPanelLight
	closeShop.Font = Enum.Font.GothamBlack
	closeShop.Text = "X"
	closeShop.TextColor3 = Constants.Colors.TextPrimary
	closeShop.TextSize = 16
	closeShop.BorderSizePixel = 0
	closeShop.Parent = shopCard
	addCorner(closeShop, 10)
	addStroke(closeShop, Constants.Colors.BorderSubtle, 1.2, 0.2)
	closeShop.Activated:Connect(function()
		shopOverlay.Visible = false
	end)

	local speedrunShopBtn = Instance.new("TextButton")
	speedrunShopBtn.AnchorPoint = Vector2.new(1, 0)
	speedrunShopBtn.Position = UDim2.new(1, -60, 0, 16)
	speedrunShopBtn.Size = UDim2.new(0, 118, 0, 36)
	speedrunShopBtn.BackgroundColor3 = Constants.Colors.BgPanelLight
	speedrunShopBtn.Font = Enum.Font.GothamBlack
	speedrunShopBtn.Text = "NEW SPEEDRUN"
	speedrunShopBtn.TextColor3 = Constants.Colors.Cyan
	speedrunShopBtn.TextSize = 11
	speedrunShopBtn.BorderSizePixel = 0
	speedrunShopBtn.Parent = shopCard
	addCorner(speedrunShopBtn, 10)
	addStroke(speedrunShopBtn, Constants.Colors.CyanDeep, 1.2, 0.2)
	speedrunShopBtn.Activated:Connect(function()
		shopOverlay.Visible = false
		MovementController.requestReset("speedrun")
	end)

	shopScroll = Instance.new("ScrollingFrame")
	shopScroll.Position = UDim2.new(0, 16, 0, 74)
	shopScroll.Size = UDim2.new(1, -32, 1, -90)
	shopScroll.BackgroundTransparency = 1
	shopScroll.BorderSizePixel = 0
	shopScroll.ScrollBarThickness = 5
	shopScroll.ScrollBarImageColor3 = Constants.Colors.Cyan
	shopScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	shopScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	shopScroll.Parent = shopCard

	local scrollLayout = Instance.new("UIListLayout")
	scrollLayout.FillDirection = Enum.FillDirection.Vertical
	scrollLayout.Padding = UDim.new(0, 10)
	scrollLayout.SortOrder = Enum.SortOrder.LayoutOrder
	scrollLayout.Parent = shopScroll

	-- RUN COMPLETE MODAL
	completeOverlay = Instance.new("Frame")
	completeOverlay.Name = "CompleteOverlay"
	completeOverlay.Size = UDim2.fromScale(1, 1)
	completeOverlay.BackgroundColor3 = Color3.fromRGB(4, 6, 12)
	completeOverlay.BackgroundTransparency = 0.45
	completeOverlay.Visible = false
	completeOverlay.ZIndex = 12
	completeOverlay.Parent = screenGui

	local cCard = Instance.new("Frame")
	cCard.AnchorPoint = Vector2.new(0.5, 0.5)
	cCard.Position = UDim2.fromScale(0.5, 0.5)
	cCard.Size = UDim2.new(0.9, 0, 0, 320)
	cCard.BackgroundColor3 = Constants.Colors.BgPanel
	cCard.BorderSizePixel = 0
	cCard.Parent = completeOverlay
	addCorner(cCard, 18)
	addStroke(cCard, Constants.Colors.FinishGold, 2.5, 0.05)

	local cConstraint = Instance.new("UISizeConstraint")
	cConstraint.MaxSize = Vector2.new(440, 340)
	cConstraint.Parent = cCard

	local cTitle = Instance.new("TextLabel")
	cTitle.BackgroundTransparency = 1
	cTitle.Position = UDim2.new(0, 0, 0, 22)
	cTitle.Size = UDim2.new(1, 0, 0, 34)
	cTitle.Font = Enum.Font.GothamBlack
	cTitle.Text = "RUN COMPLETE!"
	cTitle.TextColor3 = Constants.Colors.FinishGold
	cTitle.TextSize = 28
	cTitle.Parent = cCard

	completeNewBestBadge = Instance.new("TextLabel")
	completeNewBestBadge.BackgroundTransparency = 1
	completeNewBestBadge.Position = UDim2.new(0, 0, 0, 56)
	completeNewBestBadge.Size = UDim2.new(1, 0, 0, 20)
	completeNewBestBadge.Font = Enum.Font.GothamBlack
	completeNewBestBadge.Text = "NEW PERSONAL BEST!"
	completeNewBestBadge.TextColor3 = Constants.Colors.Success
	completeNewBestBadge.TextSize = 14
	completeNewBestBadge.Visible = false
	completeNewBestBadge.Parent = cCard

	completeTimeLabel = Instance.new("TextLabel")
	completeTimeLabel.BackgroundTransparency = 1
	completeTimeLabel.Position = UDim2.new(0, 0, 0, 86)
	completeTimeLabel.Size = UDim2.new(1, 0, 0, 46)
	completeTimeLabel.Font = Enum.Font.Code
	completeTimeLabel.Text = "00:00.00"
	completeTimeLabel.TextColor3 = Constants.Colors.TextPrimary
	completeTimeLabel.TextSize = 42
	completeTimeLabel.Parent = cCard

	completeBestLabel = Instance.new("TextLabel")
	completeBestLabel.BackgroundTransparency = 1
	completeBestLabel.Position = UDim2.new(0, 0, 0, 138)
	completeBestLabel.Size = UDim2.new(1, 0, 0, 22)
	completeBestLabel.Font = Enum.Font.GothamBold
	completeBestLabel.Text = "BEST: --:--.--"
	completeBestLabel.TextColor3 = Constants.Colors.TextMuted
	completeBestLabel.TextSize = 14
	completeBestLabel.Parent = cCard

	completeBonusLabel = Instance.new("TextLabel")
	completeBonusLabel.BackgroundTransparency = 1
	completeBonusLabel.Position = UDim2.new(0, 0, 0, 168)
	completeBonusLabel.Size = UDim2.new(1, 0, 0, 26)
	completeBonusLabel.Font = Enum.Font.GothamBlack
	completeBonusLabel.Text = "+150 BONUS SHARDS"
	completeBonusLabel.TextColor3 = Constants.Colors.Shard
	completeBonusLabel.TextSize = 18
	completeBonusLabel.Parent = cCard

	completeRunsLabel = Instance.new("TextLabel")
	completeRunsLabel.BackgroundTransparency = 1
	completeRunsLabel.Position = UDim2.new(0, 0, 0, 198)
	completeRunsLabel.Size = UDim2.new(1, 0, 0, 20)
	completeRunsLabel.Font = Enum.Font.Gotham
	completeRunsLabel.Text = "Completions: 1"
	completeRunsLabel.TextColor3 = Constants.Colors.TextMuted
	completeRunsLabel.TextSize = 13
	completeRunsLabel.Parent = cCard

	local playAgainBtn = Instance.new("TextButton")
	playAgainBtn.Position = UDim2.new(0.08, 0, 1, -68)
	playAgainBtn.Size = UDim2.new(0.5, -6, 0, 46)
	playAgainBtn.BackgroundColor3 = Constants.Colors.Cyan
	playAgainBtn.Font = Enum.Font.GothamBlack
	playAgainBtn.Text = "PLAY AGAIN"
	playAgainBtn.TextColor3 = Constants.Colors.BgDark
	playAgainBtn.TextSize = 15
	playAgainBtn.BorderSizePixel = 0
	playAgainBtn.Parent = cCard
	addCorner(playAgainBtn, 10)
	playAgainBtn.Activated:Connect(function()
		completeOverlay.Visible = false
		MovementController.requestReset("speedrun")
	end)

	local openShopBtn = Instance.new("TextButton")
	openShopBtn.Position = UDim2.new(0.58, 6, 1, -68)
	openShopBtn.Size = UDim2.new(0.34, 0, 0, 46)
	openShopBtn.BackgroundColor3 = Constants.Colors.Magenta
	openShopBtn.Font = Enum.Font.GothamBlack
	openShopBtn.Text = "SHOP"
	openShopBtn.TextColor3 = Constants.Colors.TextPrimary
	openShopBtn.TextSize = 15
	openShopBtn.BorderSizePixel = 0
	openShopBtn.Parent = cCard
	addCorner(openShopBtn, 10)
	openShopBtn.Activated:Connect(function()
		completeOverlay.Visible = false
		shopOverlay.Visible = true
		rebuildShopItems()
	end)

	updatePhaseUI(PhaseController.getPhase())
end

local function registerShardPart(inst: Instance): ()
	if not inst:IsA("BasePart") then
		return
	end
	local shardId = inst:GetAttribute("ShardId")
	if typeof(shardId) == "string" then
		shardPartsById[shardId] = inst
		if hiddenShards[shardId] then
			setShardVisualHidden(shardId, true)
		end
	end
end

function UIController.init(): ()
	evStateUpdated = Net.getEvent("StateUpdated")
	evNotification = Net.getEvent("Notification")
	evRunCompleted = Net.getEvent("RunCompleted")
	evShardCollected = Net.getEvent("ShardCollected")
	evShardRespawned = Net.getEvent("ShardRespawned")
	evCheckpointReached = Net.getEvent("CheckpointReached")
	evPlayerHazardHit = Net.getEvent("PlayerHazardHit")
	evRunTimerStarted = Net.getEvent("RunTimerStarted")

	fnGetInitialState = Net.getFunction("GetInitialState")
	fnPurchaseItem = Net.getFunction("PurchaseItem")
	fnEquipTrail = Net.getFunction("EquipTrail")

	buildInterface()

	-- Index existing and streamed shards
	for _, inst in CollectionService:GetTagged(Constants.Tags.SHARD) do
		registerShardPart(inst)
	end
	table.insert(activeConnections, CollectionService:GetInstanceAddedSignal(Constants.Tags.SHARD):Connect(registerShardPart))

	-- Listen to viewport resize for responsive scaling
	local camera = Workspace.CurrentCamera
	if camera then
		table.insert(
			activeConnections,
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateResponsiveScale)
		)
	end

	-- Local PhaseController instant HUD sync
	PhaseController.onPhaseChanged(updatePhaseUI)

	-- Remote event handlers
	table.insert(
		activeConnections,
		evStateUpdated.OnClientEvent:Connect(function(snapshot: any)
			if typeof(snapshot) == "table" then
				applyServerState(snapshot :: Types.PlayerStateSnapshot)
			end
		end)
	)

	table.insert(
		activeConnections,
		evNotification.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) == "table" and typeof(payload.text) == "string" then
				showToast(payload.text, payload.kind or "info")
			end
		end)
	)

	table.insert(
		activeConnections,
		evRunTimerStarted.OnClientEvent:Connect(function()
			currentState.RunActive = true
			currentState.FinishedRun = false
			localRunStartClock = os.clock()
		end)
	)

	table.insert(
		activeConnections,
		evShardCollected.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) == "table" and typeof(payload.shardId) == "string" then
				setShardVisualHidden(payload.shardId, true)
				if typeof(payload.position) == "Vector3" then
					spawnShardBurst(payload.position, payload.isBonus == true)
				end
				if payload.isBonus == true then
					showToast(string.format("+%d BONUS SHARDS!", payload.amount or Constants.BONUS_SHARD_VALUE), "gold")
				end
			end
		end)
	)

	table.insert(
		activeConnections,
		evShardRespawned.OnClientEvent:Connect(function(shardId: any)
			if shardId == "ALL" then
				for id in shardPartsById do
					setShardVisualHidden(id, false)
				end
				table.clear(hiddenShards)
			elseif typeof(shardId) == "string" then
				setShardVisualHidden(shardId, false)
			end
		end)
	)

	table.insert(
		activeConnections,
		evCheckpointReached.OnClientEvent:Connect(function(stageNum: any)
			if typeof(stageNum) == "number" then
				updateActiveCheckpointHighlight(stageNum)
				if stageNum > 0 then
					flashVignette(Constants.Colors.CheckpointActive, 0.45, 0.35)
				end
			end
		end)
	)

	table.insert(
		activeConnections,
		evPlayerHazardHit.OnClientEvent:Connect(function()
			flashVignette(Constants.Colors.Error, 0.18, 0.4)
		end)
	)

	table.insert(
		activeConnections,
		evRunCompleted.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) ~= "table" then
				return
			end
			local data = payload :: Types.RunCompletePayload
			completeTimeLabel.Text = Constants.formatTime(data.finishTime)
			completeBestLabel.Text = "BEST: " .. Constants.formatTime(data.bestTime)
			completeNewBestBadge.Visible = data.isNewBest
			completeBonusLabel.Text = string.format("+%d BONUS SHARDS", data.bonusShards)
			completeRunsLabel.Text = string.format("Completions: %d", data.completions)
			shopOverlay.Visible = false
			completeOverlay.Visible = true
			flashVignette(Constants.Colors.FinishGold, 0.15, 0.65)
		end)
	)

	-- 60 FPS RenderStepped loop: timer readout + spinning shards + Finish Portal rings
	local animStart = os.clock()
	table.insert(
		activeConnections,
		RunService.RenderStepped:Connect(function()
			local t = os.clock() - animStart

			-- Live Speedrun Timer display
			if currentState.FinishedRun then
				lblTimer.Text = Constants.formatTime(currentState.ElapsedTime)
			elseif currentState.RunActive and localRunStartClock > 0 then
				lblTimer.Text = Constants.formatTime(os.clock() - localRunStartClock)
			else
				lblTimer.Text = "00:00.00"
			end

			-- Smooth client-side shard bobbing & spin
			for shardId, part in shardPartsById do
				if part.Parent and not hiddenShards[shardId] then
					local baseY = part:GetAttribute("BaseY")
					if typeof(baseY) == "number" then
						local pos = part.Position
						local bobY = baseY + math.sin(t * 2.8 + pos.Z * 0.1) * 0.48
						part.CFrame = CFrame.new(pos.X, bobY, pos.Z)
							* CFrame.Angles(math.rad(45), t * 2.2 + pos.X * 0.2, math.rad(15))
					end
				end
			end

			-- Smooth client-side Finish Portal ring rotation
			for _, ring in CollectionService:GetTagged(Constants.Tags.PORTAL_RING) do
				if ring:IsA("BasePart") then
					local speed = ring:GetAttribute("SpinSpeed")
					local spd = if typeof(speed) == "number" then speed else 1.0
					ring.CFrame = CFrame.new(ring.Position) * CFrame.Angles(0, 0, t * spd)
				end
			end
		end)
	)

	-- Pull authoritative initial state once UI is ready
	task.spawn(function()
		local ok, state = pcall(function()
			return fnGetInitialState:InvokeServer()
		end)
		if ok and typeof(state) == "table" then
			applyServerState(state :: Types.PlayerStateSnapshot)
		end
	end)
end

function UIController.destroy(): ()
	for _, conn in activeConnections do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(activeConnections)
	if screenGui and screenGui.Parent then
		screenGui:Destroy()
	end
end

return UIController
