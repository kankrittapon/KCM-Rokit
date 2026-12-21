--!strict
local Balance = require("../shared/Config/Balance")
local DodgeMath = require("../shared/Util/DodgeMath")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function approx(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

local suite = {}

function suite.run()
	-- ตรวจค่า Balance.Movement สำหรับ Dodge
	check(Balance.Movement.DODGE_DISTANCE == 5)
	check(Balance.Movement.DODGE_DURATION == 0.25)

	-- IsDirection
	check(DodgeMath.IsDirection("Forward"))
	check(DodgeMath.IsDirection("Back"))
	check(DodgeMath.IsDirection("Left"))
	check(DodgeMath.IsDirection("Right"))
	check(not DodgeMath.IsDirection("Up"))
	check(not DodgeMath.IsDirection(""))
	check(not DodgeMath.IsDirection(nil))

	-- ComputeSpeed = distance / duration (5 / 0.25 = 20)
	check(approx(DodgeMath.ComputeSpeed(Balance.Movement.DODGE_DISTANCE, Balance.Movement.DODGE_DURATION), 20))
	check(not pcall(function()
		DodgeMath.ComputeSpeed(0, 0.25)
	end))
	check(not pcall(function()
		DodgeMath.ComputeSpeed(5, 0)
	end))

	-- ตัวละครหันไปทาง -Z (Look = (0, -1), Right = (1, 0))
	-- ยืนนิ่ง → "Back"
	check(DodgeMath.ResolveDirection(0, 0, 0, -1, 1, 0) == "Back")
	-- เดินหน้า (-Z) → "Forward"
	check(DodgeMath.ResolveDirection(0, -1, 0, -1, 1, 0) == "Forward")
	-- เดินถอยหลัง (+Z) → "Back"
	check(DodgeMath.ResolveDirection(0, 1, 0, -1, 1, 0) == "Back")
	-- เดินขวา (+X) → "Right"
	check(DodgeMath.ResolveDirection(1, 0, 0, -1, 1, 0) == "Right")
	-- เดินซ้าย (-X) → "Left"
	check(DodgeMath.ResolveDirection(-1, 0, 0, -1, 1, 0) == "Left")

	-- ตัวละครหันไปทาง +X (Look = (1, 0), Right = (0, 1))
	check(DodgeMath.ResolveDirection(1, 0, 1, 0, 0, 1) == "Forward")
	check(DodgeMath.ResolveDirection(-1, 0, 1, 0, 0, 1) == "Back")
	check(DodgeMath.ResolveDirection(0, 1, 1, 0, 0, 1) == "Right")
	check(DodgeMath.ResolveDirection(0, -1, 1, 0, 0, 1) == "Left")

	-- ComputeVelocity ตาม 4 ทิศ (speed = 20)
	local vx, vz = DodgeMath.ComputeVelocity("Forward", 0, -1, 1, 0, 5, 0.25)
	check(approx(vx, 0) and approx(vz, -20))

	vx, vz = DodgeMath.ComputeVelocity("Back", 0, -1, 1, 0, 5, 0.25)
	check(approx(vx, 0) and approx(vz, 20))

	vx, vz = DodgeMath.ComputeVelocity("Right", 0, -1, 1, 0, 5, 0.25)
	check(approx(vx, 20) and approx(vz, 0))

	vx, vz = DodgeMath.ComputeVelocity("Left", 0, -1, 1, 0, 5, 0.25)
	check(approx(vx, -20) and approx(vz, 0))

	-- ทิศผิดต้อง error
	check(not pcall(function()
		DodgeMath.ComputeVelocity("Up" :: any, 0, -1, 1, 0, 5, 0.25)
	end))
end

return suite
