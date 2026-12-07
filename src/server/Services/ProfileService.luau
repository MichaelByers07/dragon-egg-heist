--!strict
-- Loads and saves the versioned profile. Every DataStore call is wrapped in
-- pcall with backoff. Studio with API access off keeps the session in memory
-- and warns once, instead of erroring the server.
-- https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits
-- https://create.roblox.com/docs/reference/engine/classes/GlobalDataStore#UpdateAsync

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Attributes = require(ReplicatedStorage.Shared.Attributes)
local Config = require(ReplicatedStorage.Shared.Config)
local OfflinePay = require(ReplicatedStorage.Shared.Logic.OfflinePay)
local PenMath = require(ReplicatedStorage.Shared.Logic.PenMath)
local SaveBlob = require(ReplicatedStorage.Shared.Logic.SaveBlob)
local SaveSchema = require(ReplicatedStorage.Shared.Logic.SaveSchema)
local SessionLock = require(ReplicatedStorage.Shared.Logic.SessionLock)
local StudioCash = require(ReplicatedStorage.Shared.Logic.StudioCash)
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
-- UserId -> the session generation that released the lock. See SessionLock.stampRelease.
local released: { [number]: number? } = {}
local gens: { [Player]: number } = setmetatable({}, { __mode = "k" }) :: any
local tokens: { [Player]: string } = {}
local bonus: { [Player]: number } = {}
local sessionGen: { [number]: number } = {}
local retrying: { [Player]: boolean } = {}
local store: DataStore? = nil
local memoryMode = false
local warnedAccess = false
local announcedStore = false
local shutdownDeadline: number? = nil

local function now(): number
	return workspace:GetServerTimeNow()
end

local studioJobId = SessionLock.studioJob(HttpService:GenerateGUID(false))

local function jobId(): string
	if game.JobId == "" then
		return studioJobId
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

local save: (Player, boolean, boolean) -> boolean

local function walletOf(player: Player, profile: Profile): StudioCash.Wallet
	return { persisted = profile.cash, bonus = bonus[player] or 0 }
end

local function displayOf(player: Player, profile: Profile): number
	return StudioCash.display(walletOf(player, profile))
end

local function isReleased(player: Player): boolean
	return SessionLock.isReleased(released[player.UserId], gens[player])
end

local function markReleased(player: Player)
	local userId = player.UserId
	released[userId] = SessionLock.stampRelease(released[userId], sessionGen[userId], gens[player])
end

local function markDirty(player: Player)
	if retrying[player] or isReleased(player) then
		return
	end
	retrying[player] = true
	task.delay(2, function()
		retrying[player] = nil
		if profiles[player] and player.Parent ~= nil and not isReleased(player) then
			save(player, false, false)
		end
	end)
end

local function hasBudget(): boolean
	local ok, budget = pcall(function(): number
		return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.UpdateAsync)
	end)
	if not ok or type(budget) ~= "number" then
		return true
	end
	return budget > 0
end

local function pastDeadline(): boolean
	return shutdownDeadline ~= nil and os.clock() >= shutdownDeadline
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

local function update(dataStore: DataStore, key: string, transform: (any) -> any?): (boolean, any, string?)
	local lastErr: any = nil
	local attempt = 0
	while attempt < Config.Data.RetryCount do
		if pastDeadline() then
			return false, "deadline", "deadline"
		end
		if not hasBudget() then
			return false, "budget", "budget"
		end
		attempt += 1
		local ok, result = pcall(function(): any
			return dataStore:UpdateAsync(key, transform)
		end)
		if ok then
			return true, result, nil
		end
		lastErr = result
		if isAccessError(result) then
			return false, result, "access"
		end
		if attempt < Config.Data.RetryCount then
			task.wait(Config.Data.RetryBackoffSeconds * (2 ^ (attempt - 1)))
		end
	end
	return false, lastErr, "error"
end

local function toBlob(profile: Profile, lock: string?, token: string?): { [string]: any }
	return SaveBlob.build(profile, lock, token, now())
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
	player:SetAttribute(Attributes.Cash, displayOf(player, profile))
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
		cash.Value = displayOf(player, profile)
	end
end

function ProfileService.displayCash(player: Player): number
	local profile = profiles[player]
	if not profile then
		return 0
	end
	return displayOf(player, profile)
end

function ProfileService.spend(player: Player, amount: number): boolean
	local profile = profiles[player]
	if not profile then
		return false
	end
	local nextWallet = StudioCash.spend(walletOf(player, profile), amount)
	if not nextWallet then
		return false
	end
	profile.cash = nextWallet.persisted
	bonus[player] = nextWallet.bonus
	return true
end

local function writeProfile(player: Player, releaseLock: boolean): boolean
	local profile = profiles[player]
	local dataStore = getStore()
	if not profile or not dataStore or memoryOnly[player] then
		return false
	end
	if releaseLock and pastDeadline() then
		warn(
			`{Config.LogPrefix}[Server] Shutdown save for {player.Name} missed the deadline. The session lock stays in place.`
		)
		return false
	end
	local token = tokens[player] or ""
	profile.lastSeenUnix = now()
	local key = `p_{player.UserId}`
	local lock = if releaseLock then nil else jobId()
	local savedToken = if releaseLock then nil else token
	local ok, result, reason = update(dataStore, key, function(old: any): any?
		if type(old) == "table" then
			local _migrated, status = SaveSchema.migrate(old, now())
			if status == "future" then
				return nil
			end
		end
		if not SessionLock.writeAllowed(old, token) then
			return nil
		end
		return toBlob(profile, lock, savedToken)
	end)
	if reason == "budget" then
		markDirty(player)
		return false
	end
	if reason == "deadline" then
		warn(
			`{Config.LogPrefix}[Server] Shutdown save for {player.Name} missed the deadline. The session lock stays in place.`
		)
		return false
	end
	if not ok then
		if reason == "access" or isAccessError(result) then
			warnAccess()
			memoryOnly[player] = true
		else
			warn(`{Config.LogPrefix}[Server] Save failed for {player.Name}: {result}`)
			markDirty(player)
		end
		return false
	end
	if result == nil then
		warn(
			`{Config.LogPrefix}[Server] Save for {player.Name} was rejected (lock, token, or newer schema). This session will not be written.`
		)
		memoryOnly[player] = true
		return false
	end
	retrying[player] = nil
	return true
end

function save(player: Player, releaseLock: boolean, ignoreReleased: boolean): boolean
	if memoryOnly[player] or profiles[player] == nil then
		if releaseLock then
			markReleased(player)
			profiles[player] = nil
			memoryOnly[player] = nil
			tokens[player] = nil
			bonus[player] = nil
		end
		return false
	end
	if isReleased(player) and not ignoreReleased then
		return false
	end
	if busy[player] then
		followUp[player] = true
		if releaseLock then
			followRelease[player] = true
		end
		return false
	end
	busy[player] = true
	local wrote = writeProfile(player, releaseLock)
	busy[player] = nil
	if releaseLock and wrote then
		markReleased(player)
		profiles[player] = nil
		memoryOnly[player] = nil
		tokens[player] = nil
		bonus[player] = nil
	end
	if followUp[player] then
		local alsoRelease = followRelease[player] == true
		followUp[player] = nil
		followRelease[player] = nil
		task.spawn(function()
			save(player, alsoRelease, false)
		end)
	end
	return wrote
end

local function load(player: Player, token: string): (Profile, boolean)
	local dataStore = getStore()
	if not dataStore then
		return SaveSchema.fresh(now()), true
	end
	local key = `p_{player.UserId}`
	local outcome = "ok"
	local ok, stored, reason = update(dataStore, key, function(old: any): any?
		local migrated, status = SaveSchema.migrate(old, now())
		if status == "future" or migrated == nil then
			outcome = "future"
			return nil
		end
		if not SessionLock.acquireAllowed(old, jobId(), token, now(), Config.Data.LockTimeoutSeconds) then
			outcome = "locked"
			return nil
		end
		local paid = SaveSchema.clone(migrated)
		paid.hoardAmount = OfflinePay.apply(paid.dragons, paid.hoardAmount, paid.lastSeenUnix, now(), payConfig())
		paid.lastSeenUnix = now()
		return toBlob(paid, jobId(), token)
	end)
	if not ok then
		if reason == "budget" then
			warn(
				`{Config.LogPrefix}[Server] Load for {player.Name} skipped; DataStore budget is empty. Playing in memory.`
			)
		elseif isAccessError(stored) then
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

local function releaseIfHeld(player: Player, profile: Profile, token: string)
	profiles[player] = profile
	tokens[player] = token
	memoryOnly[player] = false
	-- Leave may already have flagged this user. The unlock still has to run.
	save(player, true, true)
end

local function begin(player: Player)
	-- One generation per Player object. start() can see a join twice.
	if gens[player] ~= nil then
		return
	end
	joinedAt[player] = os.clock()
	local userId = player.UserId
	local gen = (sessionGen[userId] or 0) + 1
	sessionGen[userId] = gen
	gens[player] = gen
	local token = SessionLock.makeToken(jobId(), userId, gen)
	task.spawn(function()
		local profile, inMemory = load(player, token)
		local stale = sessionGen[userId] ~= gen or player.Parent == nil
		if stale then
			-- A newer join already owns this user. Do not unlock over it.
			if not inMemory and sessionGen[userId] == gen then
				releaseIfHeld(player, profile, token)
			end
			return
		end
		profiles[player] = profile
		tokens[player] = token
		memoryOnly[player] = inMemory
		local granted = StudioCash.wallet(profile.cash, Config.Debug.StudioCash, RunService:IsStudio())
		bonus[player] = granted.bonus
		ProfileService.publish(player)
		for _, listener in listeners do
			listener(player)
		end
		local where = if inMemory then "memory" else "DataStore"
		print(
			`{Config.LogPrefix}[Server] Loaded {player.Name} ({where}), cash {displayOf(player, profile)}, pen level {profile.penLevel}`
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
		save(player, false, false)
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
		save(player, true, false)
		joinedAt[player] = nil
		retrying[player] = nil
	end)

	game:BindToClose(function()
		shutdownDeadline = os.clock() + Config.Data.ShutdownWaitSeconds
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				save(player, true, false)
				pending -= 1
			end)
		end
		while pending > 0 and not pastDeadline() do
			task.wait(0.1)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(Config.Data.AutosaveSeconds)
			for player in profiles do
				if player.Parent ~= nil and not isReleased(player) then
					save(player, false, false)
				end
			end
		end
	end)
end

return table.freeze(ProfileService)
