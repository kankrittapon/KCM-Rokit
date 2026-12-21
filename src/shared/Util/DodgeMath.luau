--!strict
--[[
	DodgeMath — คณิตศาสตร์การหลบ/กลิ้งแบบบริสุทธิ์ (docs/BALANCE.md §2.1.5)

	- ไม่พึ่ง Roblox API / Vector3 — รับแกน X, Z แยกเพื่อให้ test ด้วย Lune ได้ตรง ๆ
	- แปลง MoveDirection เทียบกับทิศตัวละครเป็น enum 4 ทิศ (ยืนนิ่ง = "Back")
	- คำนวณความเร็วแนวนอน (vx, vz) = unitDir * (distance / duration)
]]

export type DodgeDirection = "Forward" | "Back" | "Left" | "Right"

local DIRECTIONS: { [string]: boolean } = {
	Forward = true,
	Back = true,
	Left = true,
	Right = true,
}

local MIN_MOVE_SQ = 1e-4

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function normalize2D(x: number, z: number): (number, number)
	local mag = math.sqrt(x * x + z * z)
	if mag < 1e-6 then
		return 0, -1
	end
	return x / mag, z / mag
end

local DodgeMath = {}

DodgeMath.DIRECTIONS = DIRECTIONS

function DodgeMath.IsDirection(value: any): boolean
	return type(value) == "string" and DIRECTIONS[value] == true
end

function DodgeMath.ComputeSpeed(distance: number, duration: number): number
	assert(isFiniteNumber(distance) and distance > 0, "DodgeMath.ComputeSpeed: distance must be > 0")
	assert(isFiniteNumber(duration) and duration > 0, "DodgeMath.ComputeSpeed: duration must be > 0")
	return distance / duration
end

-- แปลง MoveDirection (moveX, moveZ) เทียบกับ LookVector/RightVector ของตัวละคร → 4 ทิศ (ยืนนิ่ง = "Back")
function DodgeMath.ResolveDirection(
	moveX: number,
	moveZ: number,
	lookX: number,
	lookZ: number,
	rightX: number,
	rightZ: number
): DodgeDirection
	if moveX * moveX + moveZ * moveZ < MIN_MOVE_SQ then
		return "Back"
	end

	local lx, lz = normalize2D(lookX, lookZ)
	local rx, rz = normalize2D(rightX, rightZ)

	local forwardDot = moveX * lx + moveZ * lz
	local rightDot = moveX * rx + moveZ * rz

	if math.abs(forwardDot) >= math.abs(rightDot) then
		return if forwardDot >= 0 then "Forward" else "Back"
	end
	return if rightDot >= 0 then "Right" else "Left"
end

-- คำนวณเวกเตอร์ความเร็วแนวนอน (vx, vz) จากทิศ enum และฐานทิศของตัวละคร
function DodgeMath.ComputeVelocity(
	direction: DodgeDirection,
	lookX: number,
	lookZ: number,
	rightX: number,
	rightZ: number,
	distance: number,
	duration: number
): (number, number)
	assert(DodgeMath.IsDirection(direction), "DodgeMath.ComputeVelocity: invalid direction")
	local speed = DodgeMath.ComputeSpeed(distance, duration)

	local lx, lz = normalize2D(lookX, lookZ)
	local rx, rz = normalize2D(rightX, rightZ)

	if direction == "Forward" then
		return lx * speed, lz * speed
	elseif direction == "Back" then
		return -lx * speed, -lz * speed
	elseif direction == "Right" then
		return rx * speed, rz * speed
	else
		return -rx * speed, -rz * speed
	end
end

return DodgeMath
