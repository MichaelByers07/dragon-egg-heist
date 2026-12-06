--!strict
-- Loads and saves the versioned profile. Every DataStore call is wrapped in
-- pcall with backoff. Studio with API access off keeps the session in memory
-- and warns once, instead of erroring the server.
-- https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits
-- https://create.roblox.com/docs/reference/engine/classes/GlobalDataStore#UpdateAsync

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local OfflinePay = require(ReplicatedStorage.Shared.Logic.OfflinePay)
local PenMath = require(ReplicatedStorage.Shared.Logic.PenMath)
local SaveSchema = require(ReplicatedStorage.Shared.Logic.SaveSchema)
local Telemetry = require(script.Parent.Parent.Telemetry)

local ProfileService = {}

type Profile = SaveSchema.Profile

local profiles: { [Player]: Profile } = {}
local memoryOnly: { [Player]: boolean } = {}
local joinedAt: { [Player]: number } = {}
local listeners: { (Player) -> () } = {}
local busy: { [Player]: boolean } = {}
local followUp: { [Player]: boolean } = {}
local followRelease: { [Player]: boolean } = {}
local released: { [number]: boolean } = {}
local store: DataStore? = nil
local memoryMode = false
local warnedAccess = false
local announcedStore = false

local function now(): number
	return workspace:GetServerTimeNow()
end

local function jobId(): string
	if game.JobId == "" then
		return "studio"
	end
	return game.JobId
end

local function isAccessError(err: any): boolean
	local text = string.lower(tostring(err))
	return string.find(text, "studioaccesstoapisnotallowed", 1, true) ~= nil
		or string.find(text, "api access", 1, true) ~= nil
		or string.find(text, "api services", 1, true) ~= nil
		or string.find(text, "must publish", 1, true) ~= nil
end

local function warnAccess()
	if warnedAccess then
		return
	end
	warnedAccess = true
	memoryMode = true
	warn(
		`{Config.LogPrefix}[Server] DataStores are unavailable. Enable Studio Access to API Services under Game Settings, Security. This session is kept in memory only.`
	)
end

local function payConfig(): OfflinePay.PayConfig
	return {
		offlineRate = Config.Hoard.OfflineRate,
		maxSeconds = Config.Hoard.OfflineMaxSeconds,
		capFloor = Config.Hoard.CapFloor,
		capSeconds = Config.Hoard.CapSeconds,
		cashPerSecond = {
			Common = Config.Tiers.Common.CashPerSecond,
			Uncommon = Config.Tiers.Uncommon.CashPerSecond,
			Rare = Config.Tiers.Rare.CashPerSecond,
			Epic = Config.Tiers.Epic.CashPerSecond,
		},
	}
end

local function penConfig(): PenMath.PenConfig
	return {
		StartingSlots = Config.Pen.StartingSlots,
		MaxLevel = Config.Pen.MaxLevel,
		LevelCost = Config.Pen.LevelCost,
		CapFloor = Config.Hoard.CapFloor,
		CapSeconds = Config.Hoard.CapSeconds,
	}
end

local function incomeOf(profile: Profile): number
	return OfflinePay.incomePerSecond(profile.dragons, now(), payConfig())
end

local function storeName(): string
	-- IsStudio is false on published servers, so debug sessions cannot open the live store.
	if RunService:IsStudio() then
		return Config.Data.StudioStoreName
	end
	return Config.Data.StoreName
end

local function grantStudioCash(profile: Profile)
	if not RunService:IsStudio() then
		return
	end
	local grant = Config.Debug.StudioCash
	if grant > 0 and profile.cash < grant then
		profile.cash = grant
	end
end

local function getStore(): DataStore?
	if memoryMode then
		return nil
	end
	if store then
		return store
	end
	local name = storeName()
	local ok, result = pcall(function(): DataStore
		return DataStoreService:GetDataStore(name)
	end)
	if not ok then
		if isAccessError(result) then
			warnAccess()
		else
			warn(`{Config.LogPrefix}[Server] DataStore open failed: {result}`)
			memoryMode = true
		end
		return nil
	end
	store = result
	if not announcedStore then
		announcedStore = true
		print(`{Config.LogPrefix}[Server] Using DataStore {name}`)
	end
	return store
end

local function update(dataStore: DataStore, key: string, transform: (any) -> any?): (boolean, any)
	local lastErr: any = nil
	for attempt = 1, Config.Data.RetryCount do
		local ok, result = pcall(function(): any
			return dataStore:UpdateAsync(key, transform)
		end)
		if ok then
			return true, result
		end
		lastErr = result
		if isAccessError(result) then
			return false, result
		end
		if attempt < Config.Data.RetryCount then
			task.wait(Config.Data.RetryBackoffSeconds * (2 ^ (attempt - 1)))
		end
	end
	return false, lastErr
end

local function toBlob(profile: Profile, lock: string?): { [string]: any }
	local copy = SaveSchema.clone(profile)
	return {
		schemaVersion = copy.schemaVersion,
		cash = copy.cash,
		hoardAmount = copy.hoardAmount,
		lastSeenUnix = copy.lastSeenUnix,
		penLevel = copy.penLevel,
		mercyStreak = copy.mercyStreak,
		tutorialDone = copy.tutorialDone,
		dragons = copy.dragons,
		eggCooldowns = copy.eggCooldowns,
		sessionLock = lock,
		sessionLockAt = if lock then now() else nil,
	}
end

function ProfileService.income(player: Player): number
	local profile = profiles[player]
	if not profile then
		return 0
	end
	return incomeOf(profile)
end

function ProfileService.publish(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	local slots = PenMath.slotsForLevel(profile.penLevel, penConfig())
	local income = incomeOf(profile)
	player:SetAttribute(Attributes.Cash, profile.cash)
	player:SetAttribute(Attributes.PenLevel, profile.penLevel)
	player:SetAttribute(Attributes.PenSlotsUnlocked, slots)
	player:SetAttribute(Attributes.NextPenCost, PenMath.costForNext(profile.penLevel, penConfig()))
	player:SetAttribute(Attributes.HoardAmount, profile.hoardAmount)
	player:SetAttribute(Attributes.HoardCap, PenMath.hoardCap(income, penConfig()))
	for slotId = 1, Config.Nest.SlotCount do
		local readyAt = profile.eggCooldowns[tostring(slotId)] or 0
		player:SetAttribute(Attributes.eggCooldown(slotId), readyAt)
	end

	local foundStats = player:FindFirstChild("leaderstats")
	local stats: Instance
	if foundStats == nil then
		local folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
		stats = folder
	else
		stats = foundStats
	end
	local foundCash = stats:FindFirstChild("Cash")
	local cash: Instance
	if foundCash == nil then
		local value = Instance.new("IntValue")
		value.Name = "Cash"
		value.Parent = stats
		cash = value
	else
		cash = foundCash
	end
	if cash:IsA("IntValue") then
		cash.Value = profile.cash
	end
end

local function writeProfile(player: Player, releaseLock: boolean): boolean
	local profile = profiles[player]
	local dataStore = getStore()
	if not profile or not dataStore or memoryOnly[player] then
		return false
	end
	profile.lastSeenUnix = now()
	local key = `p_{player.UserId}`
	local lock = if releaseLock then nil else jobId()
	local ok, result = update(dataStore, key, function(old: any): any?
		if type(old) == "table" then
			local held = old.sessionLock
			if type(held) == "string" and held ~= jobId() and held ~= "" then
				local lockAt = old.sessionLockAt
				local age = now() - (if type(lockAt) == "number" then lockAt else 0)
				if age < Config.Data.LockTimeoutSeconds then
					return nil
				end
			end
			local _migrated, status = SaveSchema.migrate(old, now())
			if status == "future" then
				return nil
			end
		end
		return toBlob(profile, lock)
	end)
	if not ok then
		if isAccessError(result) then
			warnAccess()
			memoryOnly[player] = true
		else
			warn(`{Config.LogPrefix}[Server] Save failed for {player.Name}: {result}`)
		end
		return false
	end
	if result == nil then
		warn(
			`{Config.LogPrefix}[Server] Save for {player.Name} was rejected (lock or newer schema). This session will not be written.`
		)
		memoryOnly[player] = true
		return false
	end
	return true
end

local function save(player: Player, releaseLock: boolean)
	if memoryOnly[player] or profiles[player] == nil then
		if releaseLock then
			released[player.UserId] = true
			profiles[player] = nil
			memoryOnly[player] = nil
		end
		return
	end
	if releaseLock and released[player.UserId] then
		return
	end
	if not releaseLock and released[player.UserId] then
		return
	end
	if busy[player] then
		followUp[player] = true
		if releaseLock then
			followRelease[player] = true
		end
		return
	end
	busy[player] = true
	local wrote = writeProfile(player, releaseLock)
	busy[player] = nil
	if releaseLock and wrote then
		released[player.UserId] = true
		profiles[player] = nil
		memoryOnly[player] = nil
	end
	if followUp[player] then
		local alsoRelease = followRelease[player] == true
		followUp[player] = nil
		followRelease[player] = nil
		task.spawn(function()
			save(player, alsoRelease)
		end)
	end
end

local function load(player: Player): (Profile, boolean)
	local dataStore = getStore()
	if not dataStore then
		return SaveSchema.fresh(now()), true
	end
	local key = `p_{player.UserId}`
	local outcome = "ok"
	local ok, stored = update(dataStore, key, function(old: any): any?
		local migrated, status = SaveSchema.migrate(old, now())
		if status == "future" or migrated == nil then
			outcome = "future"
			return nil
		end
		if type(old) == "table" then
			local held = old.sessionLock
			local lockAt = old.sessionLockAt
			if type(held) == "string" and held ~= jobId() and held ~= "" then
				local age = now() - (if type(lockAt) == "number" then lockAt else 0)
				if age < Config.Data.LockTimeoutSeconds then
					outcome = "locked"
					return nil
				end
			end
		end
		local paid = SaveSchema.clone(migrated)
		paid.hoardAmount = OfflinePay.apply(paid.dragons, paid.hoardAmount, paid.lastSeenUnix, now(), payConfig())
		paid.lastSeenUnix = now()
		return toBlob(paid, jobId())
	end)
	if not ok then
		if isAccessError(stored) then
			warnAccess()
		else
			warn(`{Config.LogPrefix}[Server] Load failed for {player.Name}: {stored}. Playing in memory.`)
		end
		return SaveSchema.fresh(now()), true
	end
	if outcome == "future" then
		warn(`{Config.LogPrefix}[Server] {player.Name} has a newer save. This server will not overwrite it.`)
		return SaveSchema.fresh(now()), true
	end
	if outcome == "locked" or stored == nil then
		warn(
			`{Config.LogPrefix}[Server] {player.Name}'s save is locked by another server. This session will not be written.`
		)
		return SaveSchema.fresh(now()), true
	end
	local migrated, status = SaveSchema.migrate(stored, now())
	if status ~= "ok" or migrated == nil then
		return SaveSchema.fresh(now()), true
	end
	return migrated, false
end

local function begin(player: Player)
	joinedAt[player] = os.clock()
	task.spawn(function()
		local profile, inMemory = load(player)
		if player.Parent == nil then
			if not inMemory then
				profiles[player] = profile
				memoryOnly[player] = false
				save(player, true)
				profiles[player] = nil
			end
			return
		end
		profiles[player] = profile
		memoryOnly[player] = inMemory
		grantStudioCash(profile)
		ProfileService.publish(player)
		for _, listener in listeners do
			listener(player)
		end
		local where = if inMemory then "memory" else "DataStore"
		print(
			`{Config.LogPrefix}[Server] Loaded {player.Name} ({where}), cash {profile.cash}, pen level {profile.penLevel}`
		)
	end)
end

function ProfileService.onLoaded(listener: (Player) -> ())
	table.insert(listeners, listener)
	for player in profiles do
		task.spawn(listener, player)
	end
end

function ProfileService.get(player: Player): Profile?
	return profiles[player]
end

function ProfileService.isLoaded(player: Player): boolean
	return profiles[player] ~= nil
end

function ProfileService.saveSoon(player: Player)
	task.spawn(function()
		save(player, false)
	end)
end

function ProfileService.mercy(player: Player): number
	local profile = profiles[player]
	if not profile or not profile.tutorialDone then
		return Config.Dog.Mercy.FirstDeliveryMultiplier
	end
	if profile.mercyStreak >= Config.Dog.Mercy.StreakCount then
		return Config.Dog.Mercy.StreakMultiplier
	end
	return 1
end

function ProfileService.noteCatch(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	profile.mercyStreak += 1
end

function ProfileService.start()
	Players.PlayerAdded:Connect(begin)
	for _, player in Players:GetPlayers() do
		begin(player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		local started = joinedAt[player]
		if started then
			Telemetry.line(`session_length player={player.Name} seconds={math.floor(os.clock() - started)}`)
		end
		save(player, true)
		joinedAt[player] = nil
	end)

	game:BindToClose(function()
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				save(player, true)
				pending -= 1
			end)
		end
		local started = os.clock()
		while pending > 0 and os.clock() - started < 20 do
			task.wait(0.1)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(Config.Data.AutosaveSeconds)
			for player in profiles do
				if player.Parent ~= nil and not released[player.UserId] then
					save(player, false)
				end
			end
		end
	end)
end

return table.freeze(ProfileService)
