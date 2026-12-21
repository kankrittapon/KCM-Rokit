--!strict
--[[
	Progression — ตรรกะ EXP/เลเวลแบบบริสุทธิ์ (docs/BALANCE.md §1)

	รับ Balance เป็น dependency เพื่อให้ test ได้ด้วย Lune โดยไม่ต้องมี Roblox instance
	สูตร EXP ทั้งหมดอยู่ใน Config/Balance — ห้ามใส่ตัวเลขซ้ำที่นี่
]]

export type Result = {
	level: number,
	exp: number,
	leveledUp: boolean,
	levelsGained: number,
}

export type Progression = {
	AddExp: (self: Progression, level: number, exp: number, gain: number) -> Result,
	TotalExpToLevel: (self: Progression, targetLevel: number) -> number,
}

local Progression = {}
Progression.__index = Progression

local function isInteger(value: any): boolean
	return type(value) == "number" and value % 1 == 0
end

function Progression.new(balance: any): Progression
	local instance = setmetatable({}, Progression)

	-- เพิ่ม EXP แล้วคำนวณเลเวลใหม่ (รองรับหลายเลเวลในครั้งเดียว)
	function instance:AddExp(level: number, exp: number, gain: number): Result
		assert(isInteger(level) and level >= 1 and level <= balance.MAX_LEVEL, "Progression.AddExp: invalid level")
		assert(isInteger(exp) and exp >= 0, "Progression.AddExp: exp must be a non-negative integer")
		assert(isInteger(gain) and gain >= 0, "Progression.AddExp: gain must be a non-negative integer")

		if level >= balance.MAX_LEVEL then
			return {
				level = balance.MAX_LEVEL,
				exp = 0,
				leveledUp = false,
				levelsGained = 0,
			}
		end

		local newLevel = level
		local newExp = exp + gain
		local levelsGained = 0

		while newLevel < balance.MAX_LEVEL do
			local required = balance.expToNext(newLevel)
			if newExp < required then
				break
			end

			newExp -= required
			newLevel += 1
			levelsGained += 1
		end

		-- เลเวลสูงสุด: ไม่สะสม EXP ต่อ
		if newLevel >= balance.MAX_LEVEL then
			newLevel = balance.MAX_LEVEL
			newExp = 0
		end

		return {
			level = newLevel,
			exp = newExp,
			leveledUp = levelsGained > 0,
			levelsGained = levelsGained,
		}
	end

	-- EXP ที่ต้องใช้ทั้งหมดจาก Lv.1 ถึง `targetLevel` (ใช้ตรวจสอบ/แสดงผล)
	function instance:TotalExpToLevel(targetLevel: number): number
		assert(
			isInteger(targetLevel) and targetLevel >= 1 and targetLevel <= balance.MAX_LEVEL,
			"Progression.TotalExpToLevel: invalid targetLevel"
		)

		local total = 0
		for level = 1, targetLevel - 1 do
			total += balance.expToNext(level)
		end

		return total
	end

	return instance
end

return Progression
