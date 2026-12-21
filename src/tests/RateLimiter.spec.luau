--!strict
local Balance = require("../shared/Config/Balance")
local RateLimiter = require("../shared/Net/RateLimiter")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	local dodge = Balance.Net.RATE_LIMITS.DODGE_INTENT -- capacity 2, refill 1/s
	local limiter = RateLimiter.new()

	-- ใช้ได้ครบ capacity ที่เวลาเดิม
	check(limiter:Check("p1", dodge, 0))
	check(limiter:Check("p1", dodge, 0))
	check(not limiter:Check("p1", dodge, 0), "should be denied when tokens exhausted")

	-- คำขอที่ถูกปฏิเสธไม่หัก token — ที่ 0.5 วิได้ 0.5 token ยังไม่พอ
	check(not limiter:Check("p1", dodge, 0.5))
	-- ที่ 1 วิได้ 1 token → ผ่าน 1 ครั้ง แล้วครั้งถัดไปไม่ผ่าน
	check(limiter:Check("p1", dodge, 1.0))
	check(not limiter:Check("p1", dodge, 1.0))

	-- token ไม่เกิน capacity แม้เวลาผ่านไปนาน
	check(limiter:Check("p1", dodge, 100))
	check(limiter:Check("p1", dodge, 100))
	check(not limiter:Check("p1", dodge, 100))

	-- key อื่นไม่กระทบกัน
	check(limiter:Check("p2", dodge, 100))

	-- Remove → bucket ใหม่
	limiter:Remove("p2")
	check(limiter:Check("p2", dodge, 100))
	check(limiter:Check("p2", dodge, 100))
	check(not limiter:Check("p2", dodge, 100))

	-- Clear → ล้างทุก key
	limiter:Clear()
	check(limiter:Check("p1", dodge, 100))

	-- เวลาย้อนหลัง (ไม่ควรเติม token หรือ error)
	local backwards = RateLimiter.new()
	check(backwards:Check("a", dodge, 10))
	check(backwards:Check("a", dodge, 10))
	check(not backwards:Check("a", dodge, 9))

	-- SprintIntent: capacity 10, refill 5/s
	local sprint = Balance.Net.RATE_LIMITS.SPRINT_INTENT
	local sprintLimiter = RateLimiter.new()
	for _ = 1, sprint.capacity do
		check(sprintLimiter:Check("s", sprint, 0))
	end
	check(not sprintLimiter:Check("s", sprint, 0))
	for _ = 1, 5 do
		check(sprintLimiter:Check("s", sprint, 1.0))
	end
	check(not sprintLimiter:Check("s", sprint, 1.0))

	-- ค่าคงที่ใน Balance ต้องอยู่ในรูปที่ใช้ได้
	check(dodge.capacity == 2 and dodge.refillPerSecond == 1)
	check(Balance.Net.RATE_LIMITS.JUMP_INTENT.capacity == 4)
	check(Balance.Net.SNAPSHOT_INTERVAL_SECONDS == 0.1)

	-- input ผิดต้อง error
	check(not pcall(function()
		limiter:Check("", dodge, 0)
	end))
	check(not pcall(function()
		limiter:Check("x", { capacity = 0, refillPerSecond = 1 }, 0)
	end))
	check(not pcall(function()
		limiter:Check("x", { capacity = 1, refillPerSecond = 0 }, 0)
	end))
	check(not pcall(function()
		limiter:Check("x", dodge, 0 / 0)
	end))
end

return suite
