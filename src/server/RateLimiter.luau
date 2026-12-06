--!strict
-- Per-player token bucket. Each player can make `maxRequests` calls in a burst, refilled
-- evenly over `perSeconds`. Buckets are dropped when the player leaves.

local Players = game:GetService("Players")

export type RateLimiter = {
	allow: (player: Player) -> boolean,
	destroy: () -> (),
}

type Bucket = {
	tokens: number,
	updatedAt: number,
}

local RateLimiter = {}

function RateLimiter.new(maxRequests: number, perSeconds: number): RateLimiter
	assert(maxRequests > 0 and perSeconds > 0, "RateLimiter needs positive maxRequests and perSeconds")

	local refillPerSecond = maxRequests / perSeconds
	local buckets: { [Player]: Bucket } = {}

	local removingConnection = Players.PlayerRemoving:Connect(function(player: Player)
		buckets[player] = nil
	end)

	local function allow(player: Player): boolean
		local now = os.clock()
		local bucket = buckets[player]
		if not bucket then
			bucket = { tokens = maxRequests, updatedAt = now }
			buckets[player] = bucket
		end

		bucket.tokens = math.min(maxRequests, bucket.tokens + (now - bucket.updatedAt) * refillPerSecond)
		bucket.updatedAt = now

		if bucket.tokens < 1 then
			return false
		end
		bucket.tokens -= 1
		return true
	end

	local function destroy()
		removingConnection:Disconnect()
		table.clear(buckets)
	end

	return table.freeze({
		allow = allow,
		destroy = destroy,
	})
end

return table.freeze(RateLimiter)
