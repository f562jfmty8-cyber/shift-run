--!strict

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared.Constants)
local Types = require(Shared.Types)

local DataService = {}

local store: DataStore? = nil
local useMemoryFallback = false
local warnedFallback = false

local sessionData: { [number]: Types.PlayerData } = {}
local loadedUsers: { [number]: boolean } = {}
local savingUsers: { [number]: boolean } = {}
local autoSaveStarted = false
local bindToCloseRegistered = false

local function createDefaultData(): Types.PlayerData
	return {
		Shards = 0,
		BestTime = nil,
		OwnedTrails = { Constants.DEFAULT_TRAIL_ID },
		EquippedTrail = Constants.DEFAULT_TRAIL_ID,
		OwnsDoubleJump = false,
		Completions = 0,
	}
end

local function cloneArray(arr: { string }): { string }
	local out: { string } = table.create(#arr)
	for i, v in arr do
		out[i] = v
	end
	return out
end

local function sanitizeData(raw: any): Types.PlayerData
	local defaults = createDefaultData()
	if typeof(raw) ~= "table" then
		return defaults
	end

	local shards = raw.Shards
	if typeof(shards) == "number" and shards == shards and shards >= 0 then
		defaults.Shards = math.floor(shards)
	end

	local bestTime = raw.BestTime
	if typeof(bestTime) == "number" and bestTime == bestTime and bestTime > 0 and bestTime < 86400 then
		defaults.BestTime = bestTime
	end

	local completions = raw.Completions
	if typeof(completions) == "number" and completions == completions and completions >= 0 then
		defaults.Completions = math.floor(completions)
	end

	local ownsDoubleJump = raw.OwnsDoubleJump
	if typeof(ownsDoubleJump) == "boolean" then
		defaults.OwnsDoubleJump = ownsDoubleJump
	end

	local seen: { [string]: boolean } = {}
	local owned: { string } = {}
	if typeof(raw.OwnedTrails) == "table" then
		for _, id in raw.OwnedTrails do
			if typeof(id) == "string" and not seen[id] and Constants.findTrail(id) ~= nil then
				seen[id] = true
				table.insert(owned, id)
			end
		end
	end

	if not seen[Constants.DEFAULT_TRAIL_ID] then
		table.insert(owned, 1, Constants.DEFAULT_TRAIL_ID)
		seen[Constants.DEFAULT_TRAIL_ID] = true
	end
	defaults.OwnedTrails = owned

	local equipped = raw.EquippedTrail
	if typeof(equipped) == "string" and seen[equipped] then
		defaults.EquippedTrail = equipped
	else
		defaults.EquippedTrail = Constants.DEFAULT_TRAIL_ID
	end

	return defaults
end

local function enableFallback(reason: string): ()
	useMemoryFallback = true
	if not warnedFallback then
		warnedFallback = true
		warn(
			string.format(
				"[DataService] Using in-memory session fallback (DataStore unavailable): %s. "
					.. "To enable persistence in Roblox Studio, publish the place and turn on Game Settings -> Security -> Enable Studio Access to API Services.",
				reason
			)
		)
	end
end

function DataService.isUsingFallback(): boolean
	return useMemoryFallback
end

function DataService.init(): ()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Constants.DATASTORE_NAME)
	end)

	if ok and result then
		store = result
	else
		enableFallback(tostring(result))
	end

	if not autoSaveStarted then
		autoSaveStarted = true
		task.spawn(function()
			while true do
				task.wait(Constants.AUTOSAVE_INTERVAL)
				if not useMemoryFallback then
					for _, player in Players:GetPlayers() do
						if loadedUsers[player.UserId] then
							task.spawn(function()
								DataService.savePlayer(player, false)
							end)
						end
					end
				end
			end
		end)
	end

	if not bindToCloseRegistered then
		bindToCloseRegistered = true
		game:BindToClose(function()
			if useMemoryFallback then
				return
			end
			local players = Players:GetPlayers()
			if #players == 0 then
				return
			end

			local remaining = 0
			for _, player in players do
				if loadedUsers[player.UserId] then
					remaining += 1
					task.spawn(function()
						DataService.savePlayer(player, true)
						remaining -= 1
					end)
				end
			end

			local deadline = os.clock() + 8
			while remaining > 0 and os.clock() < deadline do
				task.wait(0.1)
			end
		end)
	end
end

function DataService.loadPlayer(player: Player): Types.PlayerData
	local userId = player.UserId
	if sessionData[userId] then
		return sessionData[userId]
	end

	local data: Types.PlayerData = createDefaultData()

	if not useMemoryFallback and store then
		local key = string.format("player_%d", userId)
		local loaded = false
		local lastErr = ""

		for attempt = 1, Constants.DATASTORE_RETRIES do
			local ok, result = pcall(function()
				return store:GetAsync(key)
			end)
			if ok then
				data = sanitizeData(result)
				loaded = true
				break
			else
				lastErr = tostring(result)
				-- Detect Studio API access disabled or unpublished game immediately
				if
					string.find(lastErr, "StudioAccessToApisNotAllowed", 1, true)
					or string.find(lastErr, "403", 1, true)
					or string.find(lastErr, "API Services", 1, true)
					or string.find(lastErr, "must be published", 1, true)
				then
					enableFallback(lastErr)
					break
				end
				if attempt < Constants.DATASTORE_RETRIES then
					task.wait(0.6 * attempt)
				end
			end
		end

		if not loaded and not useMemoryFallback then
			warn(string.format("[DataService] Failed to load data for %s (%d): %s", player.Name, userId, lastErr))
		end
	end

	-- Guard if player already left while GetAsync was yielding
	if player.Parent ~= Players then
		return data
	end

	sessionData[userId] = data
	loadedUsers[userId] = true
	return data
end

function DataService.savePlayer(player: Player, _isClosing: boolean?): boolean
	local userId = player.UserId
	local data = sessionData[userId]
	if not data or not loadedUsers[userId] then
		return false
	end
	if useMemoryFallback or not store then
		return false
	end
	if savingUsers[userId] then
		return false
	end

	savingUsers[userId] = true
	local snapshot = sanitizeData(data)
	local key = string.format("player_%d", userId)
	local saved = false
	local lastErr = ""

	for attempt = 1, Constants.DATASTORE_RETRIES do
		local ok, err = pcall(function()
			store:UpdateAsync(key, function()
				return {
					Shards = snapshot.Shards,
					BestTime = snapshot.BestTime,
					OwnedTrails = cloneArray(snapshot.OwnedTrails),
					EquippedTrail = snapshot.EquippedTrail,
					OwnsDoubleJump = snapshot.OwnsDoubleJump,
					Completions = snapshot.Completions,
				}
			end)
		end)
		if ok then
			saved = true
			break
		else
			lastErr = tostring(err)
			if
				string.find(lastErr, "StudioAccessToApisNotAllowed", 1, true)
				or string.find(lastErr, "403", 1, true)
				or string.find(lastErr, "API Services", 1, true)
			then
				enableFallback(lastErr)
				break
			end
			if attempt < Constants.DATASTORE_RETRIES then
				task.wait(0.6 * attempt)
			end
		end
	end

	savingUsers[userId] = nil
	if not saved and not useMemoryFallback then
		warn(string.format("[DataService] Failed to save data for %s (%d): %s", player.Name, userId, lastErr))
	end
	return saved
end

function DataService.releasePlayer(player: Player): ()
	local userId = player.UserId
	if loadedUsers[userId] and not useMemoryFallback then
		DataService.savePlayer(player, false)
	end
	sessionData[userId] = nil
	loadedUsers[userId] = nil
	savingUsers[userId] = nil
end

function DataService.getData(player: Player): Types.PlayerData?
	return sessionData[player.UserId]
end

function DataService.cloneOwnedTrails(player: Player): { string }
	local data = sessionData[player.UserId]
	if not data then
		return { Constants.DEFAULT_TRAIL_ID }
	end
	return cloneArray(data.OwnedTrails)
end

function DataService.ownsTrail(player: Player, trailId: string): boolean
	local data = sessionData[player.UserId]
	if not data then
		return false
	end
	for _, ownedId in data.OwnedTrails do
		if ownedId == trailId then
			return true
		end
	end
	return false
end

function DataService.addShards(player: Player, amount: number): number
	local data = sessionData[player.UserId]
	if not data or amount <= 0 then
		return if data then data.Shards else 0
	end
	data.Shards += math.floor(amount)
	return data.Shards
end

function DataService.spendShards(player: Player, amount: number): boolean
	local data = sessionData[player.UserId]
	if not data or amount < 0 then
		return false
	end
	local cost = math.floor(amount)
	if data.Shards < cost then
		return false
	end
	data.Shards -= cost
	return true
end

function DataService.unlockTrail(player: Player, trailId: string): boolean
	local data = sessionData[player.UserId]
	if not data then
		return false
	end
	if not Constants.findTrail(trailId) then
		return false
	end
	if DataService.ownsTrail(player, trailId) then
		return false
	end
	table.insert(data.OwnedTrails, trailId)
	return true
end

function DataService.setEquippedTrail(player: Player, trailId: string): boolean
	local data = sessionData[player.UserId]
	if not data then
		return false
	end
	if not DataService.ownsTrail(player, trailId) then
		return false
	end
	data.EquippedTrail = trailId
	return true
end

function DataService.unlockDoubleJump(player: Player): boolean
	local data = sessionData[player.UserId]
	if not data or data.OwnsDoubleJump then
		return false
	end
	data.OwnsDoubleJump = true
	return true
end

function DataService.recordCompletion(player: Player, elapsedSeconds: number): boolean
	local data = sessionData[player.UserId]
	if not data then
		return false
	end
	data.Completions += 1
	local isNewBest = false
	if data.BestTime == nil or elapsedSeconds < data.BestTime then
		data.BestTime = elapsedSeconds
		isNewBest = true
	end
	return isNewBest
end

return DataService
