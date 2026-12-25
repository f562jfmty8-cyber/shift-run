--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Constants = require(script.Parent.Constants)

local Net = {}

local cachedFolder: Folder? = nil

local function getOrCreateFolder(): Folder
	if cachedFolder and cachedFolder.Parent then
		return cachedFolder
	end

	local existing = ReplicatedStorage:FindFirstChild(Constants.Remotes.FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		cachedFolder = existing
		return existing
	end

	if RunService:IsServer() then
		local folder = Instance.new("Folder")
		folder.Name = Constants.Remotes.FOLDER_NAME
		folder.Parent = ReplicatedStorage
		cachedFolder = folder
		return folder
	end

	local waited = ReplicatedStorage:WaitForChild(Constants.Remotes.FOLDER_NAME, 15)
	if not waited or not waited:IsA("Folder") then
		error(
			string.format(
				"[Net] Timed out waiting for ReplicatedStorage.%s. Ensure Server bootstrap calls Net.initServer().",
				Constants.Remotes.FOLDER_NAME
			)
		)
	end
	cachedFolder = waited
	return waited
end

function Net.initServer(): ()
	assert(RunService:IsServer(), "[Net] initServer can only be called on the server")
	local folder = getOrCreateFolder()

	for _, eventName in Constants.Remotes.Events do
		local existing = folder:FindFirstChild(eventName)
		if existing and not existing:IsA("RemoteEvent") then
			existing:Destroy()
			existing = nil
		end
		if not existing then
			local remote = Instance.new("RemoteEvent")
			remote.Name = eventName
			remote.Parent = folder
		end
	end

	for _, funcName in Constants.Remotes.Functions do
		local existing = folder:FindFirstChild(funcName)
		if existing and not existing:IsA("RemoteFunction") then
			existing:Destroy()
			existing = nil
		end
		if not existing then
			local remote = Instance.new("RemoteFunction")
			remote.Name = funcName
			remote.Parent = folder
		end
	end
end

function Net.getEvent(name: string): RemoteEvent
	local folder = getOrCreateFolder()
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end

	if RunService:IsServer() then
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		return remote
	end

	local waited = folder:WaitForChild(name, 10)
	if not waited or not waited:IsA("RemoteEvent") then
		error(string.format("[Net] RemoteEvent '%s' not found in %s", name, Constants.Remotes.FOLDER_NAME))
	end
	return waited
end

function Net.getFunction(name: string): RemoteFunction
	local folder = getOrCreateFolder()
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("RemoteFunction") then
		return existing
	end

	if RunService:IsServer() then
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.Parent = folder
		return remote
	end

	local waited = folder:WaitForChild(name, 10)
	if not waited or not waited:IsA("RemoteFunction") then
		error(string.format("[Net] RemoteFunction '%s' not found in %s", name, Constants.Remotes.FOLDER_NAME))
	end
	return waited
end

return Net
