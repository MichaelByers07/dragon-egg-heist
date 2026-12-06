--!strict
-- Every tunable number from the MVP design (v1.1) plus Michael's answers.
-- Change values here; gameplay code reads them instead of hardcoding.
-- Colors are RGB 0-255 triplets so this module stays free of Roblox types.

local Config = {
	GameName = "Dragon Egg Heist",
	Version = "0.3.0",
	LogPrefix = "[DragonEggHeist]",

	-- Design cap. Michael sets the real Players.MaxPlayers in Studio Game Settings.
	Server = table.freeze({
		MaxPlayers = 8,
	}),

	-- Studio Play only. Live servers never read these. There is no remote for them.
	Debug = table.freeze({
		-- On join in Studio, cash is raised to this if it is lower. 0 turns it off.
		-- Enough to buy the first pen slot (600) without waiting on hoard income.
		StudioCash = 5000,
	}),

	Dev = table.freeze({
		-- Skip greybox generation when a real map already provides EggSlot tags,
		-- or set this false once the map builder's place is in the datamodel.
		SpawnGreybox = true,
		-- Verbose dog state text ("Patrol", "Chase", ...). Telegraphs like "?"
		-- are separate and always on once the chase loop exists.
		ShowDogStateBillboard = true,
	}),

	-- Default budget for client -> server remotes that don't set their own.
	RemoteRateLimit = table.freeze({
		MaxRequests = 10,
		PerSeconds = 1,
	}),

	RemoteLimits = table.freeze({
		ClientReady = table.freeze({ MaxRequests = 2, PerSeconds = 10 }),
		RequestMoveMode = table.freeze({ MaxRequests = 12, PerSeconds = 1 }),
		RequestBonk = table.freeze({ MaxRequests = 4, PerSeconds = 1 }),
		RequestBuyPenSlot = table.freeze({ MaxRequests = 2, PerSeconds = 2 }),
		RequestCollectHoard = table.freeze({ MaxRequests = 4, PerSeconds = 1 }),
	}),

	Nest = table.freeze({
		SlotCount = 10,
		-- Server rejects a grab this many studs past the prompt distance so a
		-- legitimate hold isn't dropped for a single replication frame.
		GrabDistanceSlack = 1,
		CatchReturnCooldown = 10,
		HoldSeconds = 0.5,
		-- Hide-spot spacing along a return route (studs). "Every N or less."
		HideSpacing = table.freeze({
			Common = 15,
			Uncommon = 25,
			Rare = 20,
			Epic = 18,
		}),
		-- Minimum safe window the layout is aiming at (studs / seconds). Informational
		-- for the greybox; the dog does not read these.
		SafeDistance = 40,
	}),

	-- index = tier name. NestSlots is how many of the 10 pedestals use that tier.
	Tiers = table.freeze({
		Common = table.freeze({
			EggName = "Pebble Egg",
			DragonName = "Pebblewing",
			NestSlots = 5,
			SpawnWeight = 0.5,
			HatchSeconds = 20,
			CashPerSecond = 1,
			RespawnSeconds = 40,
			GrabDistance = 8,
			PathLength = 30,
			Color = table.freeze({ 186, 164, 140 }),
		}),
		Uncommon = table.freeze({
			EggName = "Mossy Egg",
			DragonName = "Mossback",
			NestSlots = 3,
			SpawnWeight = 0.3,
			HatchSeconds = 60,
			CashPerSecond = 4,
			RespawnSeconds = 75,
			GrabDistance = 8,
			PathLength = 50,
			Color = table.freeze({ 92, 158, 86 }),
		}),
		Rare = table.freeze({
			EggName = "Crystal Egg",
			DragonName = "Glimmerfang",
			NestSlots = 1,
			SpawnWeight = 0.1,
			HatchSeconds = 180,
			CashPerSecond = 14,
			RespawnSeconds = 180,
			GrabDistance = 12,
			PathLength = 80,
			Color = table.freeze({ 120, 210, 230 }),
		}),
		Epic = table.freeze({
			EggName = "Golden Egg",
			DragonName = "Sunscale",
			NestSlots = 1,
			SpawnWeight = 0.1,
			HatchSeconds = 360,
			CashPerSecond = 50,
			RespawnSeconds = 480,
			GrabDistance = 12,
			PathLength = 120,
			Color = table.freeze({ 255, 196, 64 }),
		}),
	}),

	TierOrder = table.freeze({ "Common", "Uncommon", "Rare", "Epic" }),

	Pen = table.freeze({
		StartingSlots = 4,
		MaxSlots = 12,
		MaxLevel = 8,
		FirstHatchSeconds = 5,
		WobbleSeconds = 5,
		ReleaseHoldSeconds = 1.5,
		ReleaseConfirmSeconds = 5,
		ReleaseCash = 0,
		-- Cost in cash to buy that level (index 1 = first purchase, 4 -> 5 cradles).
		LevelCost = table.freeze({ 600, 1400, 3200, 7500, 17000, 38000, 85000, 190000 }),
		BuyDistance = 12,
	}),

	Hoard = table.freeze({
		CapFloor = 200,
		-- Cap = max(CapFloor, cashPerSecond * CapSeconds). 1200 s = 20 minutes.
		CapSeconds = 1200,
		CollectSeconds = 0.5,
		CollectDistance = 10,
		OfflineRate = 0.5,
		OfflineMaxSeconds = 24 * 60 * 60,
		VisualStages = 4,
	}),

	Movement = table.freeze({
		WalkSpeed = 14,
		SneakSpeed = 7,
		SprintSpeed = 22,
		CarryWalkSpeed = 11.5,
		CarrySneakSpeed = 6,
		JumpHeight = 5,
		CarryJumpHeight = 3,
		StaminaMax = 100,
		SprintDrainPerSecond = 25,
		RegenPerSecond = 20,
		RegenDelaySeconds = 1,
		StaminaToSprint = 20,
		-- Only clamp horizontal velocity this far above the allowed speed, so a
		-- normal jump arc is left alone and a speed hack is not.
		VelocityClampSlack = 12,
		MaxVerticalSpeed = 60,
		-- Position samples spend a distance budget (MovementStep). It refills at
		-- speed * SpeedTolerance + RateSlack studs/s and holds at most
		-- BurstSeconds of that plus BurstSlack, so a lag catch-up passes and a
		-- sustained fast path snaps back to the last accepted spot.
		SpeedTolerance = 1.1,
		RateSlack = 2,
		BurstSeconds = 0.5,
		BurstSlack = 4,
		-- How long the server keeps the root after a snap-back before the
		-- client gets network ownership again.
		SnapOwnSeconds = 0.25,
	}),

	Bonk = table.freeze({
		Range = 5,
		-- Reject the swing when the Handle is farther than this from HumanoidRootPart.
		-- A real grip sits within a couple of studs; a moved Handle does not.
		HandleSlack = 4,
		ArcDegrees = 100,
		WindupSeconds = 0.2,
		ActiveSeconds = 0.15,
		RecoverySeconds = 0.4,
		CooldownSeconds = 8,
		DizzySeconds = 1.5,
		-- Per dog, shared by every player. Starts when Dizzy ends. v1.1.
		ImmunitySeconds = 5,
		WarySeconds = 15,
		WaryFillMultiplier = 1.5,
		NoiseRadius = 20,
		SuspiciousAwareness = 60,
	}),

	Dog = table.freeze({
		-- design.md 5.8. Speeds and perception ranges do not scale with the model.
		Speed = table.freeze({
			Patrol = 10,
			Suspicious = 13,
			Chase = 19,
			Search = 16,
			Return = 12,
			Catch = 0,
			Dizzy = 0,
		}),
		WaypointCount = 6,
		WaypointPauseSeconds = 2,
		DenPauseSeconds = 5,
		HeadSweepDegrees = 60,
		RouteLengthTarget = 260,
		ArriveDistance = 4,
		StuckSeconds = 10,

		SuspiciousFreezeSeconds = 0.5,
		SuspiciousLookSeconds = 3,
		ChaseWindupSeconds = 0.6,
		SearchLookSeconds = 5,
		SearchSniffAtSeconds = 1.5,
		SniffRadius = 6,
		SniffTelegraphSeconds = 1,
		GateSearchSeconds = 3,
		LoseTrackSeconds = 3,
		-- design.md 5.8. Measured from the head, front 180 degrees, chase target only.
		CatchRadius = 2.5,
		-- design.md 5.8. Cosmetic pull to the mouth after a catch. Never decides a catch.
		MouthRadius = 1.2,
		MouthPullSeconds = 0.15,
		-- design.md 5.8. Fallback only when the Eyes attachment is missing.
		SightHeight = 7.75,
		-- design.md 5.8. Peak of the catch toss. The kitten still lands on NestEntrance.
		TossArcHeight = 10,
		-- design.md 5.8. AdjustSpeed = actual speed / this. The walk cycle is authored at patrol speed.
		AuthoredStrideSpeed = 10,
		CatchScruffSeconds = 0.8,
		TossSeconds = 1.2,
		StunSeconds = 2,
		ReturnAfterCatchSeconds = 6,
		-- design.md 5.8. Greybox mesh is authored at 12 and scaled to this.
		ShoulderHeight = 5,
		LeashDistance = 110,
		TossMinDistance = 40,

		-- design.md 5.8. Perception ranges do not scale with the model.
		VisionRange = 40,
		VisionConeDegrees = 80,
		NearSense = 6,
		FillPerSecond = 50,
		DistanceFullStuds = 12,
		DistanceFullMultiplier = 1,
		DistanceFarStuds = 40,
		DistanceFarMultiplier = 0.25,
		SuspiciousThreshold = 40,
		ChaseThreshold = 100,
		DecayPerSecond = 15,
		DecayDelaySeconds = 1.5,
		PostSearchAwareness = 30,

		StanceMultiplier = table.freeze({
			Still = 0.2,
			Sneak = 0.4,
			Walk = 1,
			Sprint = 1.6,
		}),
		CarryAwarenessMultiplier = 1.2,

		Hearing = table.freeze({
			PulseSeconds = 0.5,
			AwarenessPerSecond = 35,
			WallRadiusMultiplier = 0.6,
			Radius = table.freeze({
				Still = 0,
				Hidden = 0,
				Sneak = 3,
				Walk = 12,
				Sprint = 28,
				Land = 14,
				CarryWalk = 14,
				CarrySneak = 4,
				Bonk = 20,
			}),
		}),

		-- v1.1 multiplayer rules (section 5.7).
		TrampleGraceSeconds = 0.8,
		SwapHoldSeconds = 1,
		ChaseChainCooldownSeconds = 4,

		Mercy = table.freeze({
			FirstDeliveryMultiplier = 0.5,
			StreakCount = 3,
			StreakMultiplier = 0.75,
		}),
	}),

	-- Greybox placement anchors. Egg path lengths come from Tiers, not from here.
	Greybox = table.freeze({
		EntranceX = 0,
		EntranceZ = 124,
		DenX = 0,
		DenZ = 0,
		SurfaceY = 2,
	}),

	Data = table.freeze({
		StoreName = "DragonEggHeist_v1",
		-- Studio Play writes here. Live servers keep using StoreName.
		StudioStoreName = "DragonEggHeist_v1_studio",
		SchemaVersion = 1,
		AutosaveSeconds = 60,
		LockTimeoutSeconds = 300,
		-- BindToClose may run this long. A save that misses it leaves the lock held.
		ShutdownWaitSeconds = 30,
		RetryCount = 5,
		RetryBackoffSeconds = 0.5,
	}),

	Telemetry = table.freeze({
		DogStateIntervalSeconds = 15,
		NestIntervalSeconds = 15,
	}),

	-- Particle counts by Enum.SavedQualitySetting value 1 (lowest) through 10.
	-- Automatic (0) uses AutomaticFallback. Low levels stay sparse on purpose.
	Vfx = table.freeze({
		AutomaticFallback = 5,
		Rates = table.freeze({
			table.freeze({ hatch = 4, bonk = 3, coins = 3 }),
			table.freeze({ hatch = 6, bonk = 4, coins = 4 }),
			table.freeze({ hatch = 8, bonk = 6, coins = 6 }),
			table.freeze({ hatch = 10, bonk = 8, coins = 8 }),
			table.freeze({ hatch = 14, bonk = 10, coins = 10 }),
			table.freeze({ hatch = 18, bonk = 12, coins = 12 }),
			table.freeze({ hatch = 24, bonk = 16, coins = 14 }),
			table.freeze({ hatch = 30, bonk = 20, coins = 16 }),
			table.freeze({ hatch = 36, bonk = 24, coins = 20 }),
			table.freeze({ hatch = 44, bonk = 28, coins = 24 }),
		}),
	}),
}

return table.freeze(Config)
