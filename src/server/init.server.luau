--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)
local Net = require(Shared.Net)

local DataService = require(script.DataService)
local WorldBuilder = require(script.WorldBuilder)
local GameService = require(script.GameService)

-- Deterministic physics configuration so jump reach math always holds
Workspace.Gravity = Constants.DEFAULT_GRAVITY
pcall(function()
	Workspace.FallenPartsDestroyHeight = Constants.FALLEN_PARTS_DESTROY_HEIGHT
end)
pcall(function()
	StarterPlayer.CharacterUseJumpPower = false
	StarterPlayer.CharacterJumpHeight = Constants.DEFAULT_JUMP_HEIGHT
	StarterPlayer.CharacterWalkSpeed = Constants.DEFAULT_WALK_SPEED
end)

-- Strict dependency order:
-- 1. Network remotes
Net.initServer()

-- 2. DataStore wrapper (with graceful Studio fallback)
DataService.init()

-- 3. Procedural world & all 10 stages
local worldHandle = WorldBuilder.buildWorld()

-- 4. Gameplay loop, validation, checkpoints, shop & player lifecycle
GameService.init(worldHandle)

print(string.format("[%s] Server initialized successfully.", Constants.GAME_NAME))
