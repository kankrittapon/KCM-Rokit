--!strict
--[[
	RateLimiter — token bucket ต่อ key (ต่อผู้เล่นต่อ remote) (docs/BALANCE.md §12)

	- Pure logic: ผู้เรียกส่ง `now` เข้ามาเอง (Server ใช้ os.clock()) — test ได้ด้วย Lune
	- เติม token ตามเวลา: capacity = จำนวน token สูงสุด, refillPerSecond = เติมต่อวินาที
	- คำขอที่ถูกปฏิเสธไม่หัก token
	- ค่า limit ทั้งหมดมาจาก Config/Balance (Balance.Net.RATE_LIMITS) — ห้าม hardcode ที่นี่
]]

export type Limit = {
	capacity: number,
	refillPerSecond: number,
}

type Bucket = {
	tokens: number,
	lastRefill: number,
}

export type RateLimiter = {
	Check: (self: RateLimiter, key: string, limit: Limit, now: number) -> boolean,
	Remove: (self: RateLimiter, key: string) -> (),
	Clear: (self: RateLimiter) -> (),
}

local RateLimiter = {}
RateLimiter.__index = RateLimiter

local function assertLimit(limit: Limit)
	assert(type(limit) == "table", "RateLimiter: limit must be a table")
	assert(type(limit.capacity) == "number" and limit.capacity >= 1, "RateLimiter: limit.capacity must be >= 1")
	assert(
		type(limit.refillPerSecond) == "number" and limit.refillPerSecond > 0,
		"RateLimiter: limit.refillPerSecond must be > 0"
	)
end

function RateLimiter.new(): RateLimiter
	local instance = setmetatable({}, RateLimiter)
	local buckets: { [string]: Bucket } = {}

	function instance:Check(key: string, limit: Limit, now: number): boolean
		assert(type(key) == "string" and key ~= "", "RateLimiter.Check: key is required")
		assert(type(now) == "number" and now == now, "RateLimiter.Check: now must be a number")
		assertLimit(limit)

		local bucket = buckets[key]
		if bucket == nil then
			bucket = { tokens = limit.capacity, lastRefill = now }
			buckets[key] = bucket
		else
			local elapsed = now - bucket.lastRefill
			if elapsed > 0 then
				bucket.tokens = math.min(limit.capacity, bucket.tokens + elapsed * limit.refillPerSecond)
				bucket.lastRefill = now
			end
		end

		if bucket.tokens < 1 then
			return false
		end

		bucket.tokens -= 1
		return true
	end

	function instance:Remove(key: string)
		buckets[key] = nil
	end

	function instance:Clear()
		table.clear(buckets)
	end

	return instance
end

return RateLimiter
