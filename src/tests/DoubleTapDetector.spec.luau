--!strict
local DoubleTapDetector = require("../shared/Util/DoubleTapDetector")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	local detector = DoubleTapDetector.new(0.3)

	-- กดครั้งเดียวไม่ถือว่าเบิ้ล
	check(not detector:RecordTap("Forward", 1.0))

	-- กดปุ่มเดิมอีกครั้งภายใน 0.3s → เบิ้ลสำเร็จ
	check(detector:RecordTap("Forward", 1.25))

	-- กดครั้งที่ 3 ต่อเนื่องทันที → ต้องไม่เบิ้ลซ้ำ (รีเซ็ตหลังสำเร็จแล้ว)
	check(not detector:RecordTap("Forward", 1.35))
	-- กดครั้งที่ 4 ภายใน 0.3s จากครั้งที่ 3 → เบิ้ลรอบใหม่ได้
	check(detector:RecordTap("Forward", 1.55))

	-- กดช้ากว่า 0.3s → ไม่เบิ้ล และเริ่มนับเวลาใหม่จากครั้งล่าสุด
	check(not detector:RecordTap("Back", 5.0))
	check(not detector:RecordTap("Back", 5.31))
	check(detector:RecordTap("Back", 5.55))

	-- กดตรงขอบ window พอดี (0.3s) → เบิ้ลสำเร็จ
	local edgeDetector = DoubleTapDetector.new(0.3)
	check(not edgeDetector:RecordTap("Left", 0.0))
	check(edgeDetector:RecordTap("Left", 0.3))

	-- กดต่างปุ่มภายใน 0.3s → ไม่เบิ้ล
	check(not detector:RecordTap("Left", 20.0))
	check(not detector:RecordTap("Right", 20.1))
	check(detector:RecordTap("Right", 20.25))

	-- Reset ล้างสถานะการกดค้าง
	check(not detector:RecordTap("Forward", 30.0))
	detector:Reset()
	check(not detector:RecordTap("Forward", 30.1))

	-- input ผิดต้อง error
	check(not pcall(function()
		DoubleTapDetector.new(0)
	end))
	check(not pcall(function()
		detector:RecordTap("", 0)
	end))
	check(not pcall(function()
		detector:RecordTap("Forward", 0 / 0)
	end))
end

return suite
