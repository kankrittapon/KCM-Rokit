--!strict
--[[
	DoubleTapDetector — ตรวจจับการกดปุ่มเดิมซ้ำ 2 ครั้งภายในช่วงเวลา (pure — test ได้ด้วย Lune)

	- ผู้เรียกส่งเวลา `now` เข้ามาเอง ไม่พึ่ง os.clock / Roblox API
	- เมื่อตรวจเจอเบิ้ลสำเร็จจะรีเซ็ตสถานะทันที เพื่อไม่ให้กดครั้งที่ 3 ติดต่อกันนับเป็นเบิ้ลซ้ำ
]]

export type DoubleTapDetector = {
	RecordTap: (self: DoubleTapDetector, key: string, now: number) -> boolean,
	Reset: (self: DoubleTapDetector) -> (),
}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local DoubleTapDetector = {}
DoubleTapDetector.__index = DoubleTapDetector

function DoubleTapDetector.new(windowSeconds: number): DoubleTapDetector
	assert(
		isFiniteNumber(windowSeconds) and windowSeconds > 0,
		"DoubleTapDetector.new: windowSeconds must be a finite number > 0"
	)

	local instance = setmetatable({}, DoubleTapDetector)
	local lastKey: string? = nil
	local lastTime: number? = nil

	function instance:RecordTap(key: string, now: number): boolean
		assert(type(key) == "string" and key ~= "", "DoubleTapDetector.RecordTap: key must be a non-empty string")
		assert(isFiniteNumber(now), "DoubleTapDetector.RecordTap: now must be a finite number")

		if lastKey == key and lastTime ~= nil and now >= lastTime and (now - lastTime) <= windowSeconds then
			lastKey = nil
			lastTime = nil
			return true
		end

		lastKey = key
		lastTime = now
		return false
	end

	function instance:Reset()
		lastKey = nil
		lastTime = nil
	end

	return instance
end

return DoubleTapDetector
