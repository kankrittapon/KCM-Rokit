--!strict
-- Scheduler.spec — dt ที่ callback ได้ต้องรวมเท่าเวลาจริง แม้เฟรมไม่ลงตัวกับ interval

local fs = require("@lune/fs")
local TestStubs = require("./TestStubs")

local function run()
	local heartbeat = TestStubs.MakeSignal()
	local chunk, err = (loadstring :: any)(fs.readFile("src/server/Core/Scheduler.luau"), "=Scheduler")
	assert(chunk, err)
	setfenv(
		chunk,
		setmetatable({
			game = {
				GetService = function()
					return { Heartbeat = heartbeat }
				end,
			},
			script = { Parent = TestStubs.MakeNode("Core") },
			require = function()
				return {
					scope = function()
						return { error = error }
					end,
				}
			end,
		}, { __index = getfenv(0) }) :: any
	)
	local scheduler = chunk()

	local calls, total = 0, 0
	local cancel = scheduler.every(0.1, function(dt: number)
		calls += 1
		total += dt
	end)
	scheduler.start()

	for _ = 1, 70 do -- 7 เฟรมต่อรอบที่ 60 FPS = 10 รอบพอดี
		heartbeat:Fire(1 / 60)
	end
	assert(calls == 10, "expected 10 calls, got " .. calls)
	assert(math.abs(total - 70 / 60) < 1e-6, "dt must add up to real time, got " .. total)

	heartbeat:Fire(1) -- lag: เรียกครั้งเดียวพร้อมเวลาจริงทั้งหมด
	assert(calls == 11 and math.abs(total - (70 / 60 + 1)) < 1e-6, "lag must give one call with full time")

	cancel()
	heartbeat:Fire(1)
	assert(calls == 11, "cancelled callback must stop")
	scheduler.stop()
end

return { run = run }
