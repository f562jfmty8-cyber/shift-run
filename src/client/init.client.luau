--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Ensure Shared modules are replicated before starting controllers
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)

local PhaseController = require(script.PhaseController)
local MovementController = require(script.MovementController)
local UIController = require(script.UIController)

-- Boot client controllers in deterministic order
PhaseController.init()
MovementController.init()
UIController.init()

print(string.format("[%s] Client initialized successfully.", Constants.GAME_NAME))
