--!strict
--[[
	Balance — ตำแหน่งเดียวสำหรับตัวเลขสมดุลเกมฝั่ง Shared (AGENT.md §1 ข้อ 6)

	ทุกค่าที่ใส่ที่นี่ต้องตรงกับ docs/BALANCE.md ใน commit เดียวกัน
	ค่า TBD ห้ามเดาเอง — ให้ถามก่อนแล้วค่อยเติมพร้อมอัปเดต BALANCE.md
]]

-- Progression (docs/BALANCE.md §1)
local MAX_LEVEL = 70 -- เมืองแรก 1–20, เมืองที่ 2–6 เมืองละ 10 เลเวล (21–70)
local FIRST_CITY_MAX_LEVEL = 20

-- EXP (docs/BALANCE.md §1.2)
local EXP_MONSTER_COEFFICIENT = 10
local EXP_MONSTER_EXPONENT = 1.2
local KILLS_PER_LEVEL = 15

-- EXP ที่มอนสเตอร์เลเวล `level` (มอนสเตอร์ปกติ) ให้เมื่อฆ่า 1 ตัว
local function expFromMonster(level: number): number
	return math.floor(EXP_MONSTER_COEFFICIENT * level ^ EXP_MONSTER_EXPONENT + 0.5)
end

-- EXP ที่ต้องใช้เลื่อนจากเลเวล `level` ไปเลเวลถัดไป
local function expToNext(level: number): number
	return KILLS_PER_LEVEL * expFromMonster(level)
end

local Balance = {
	MAX_LEVEL = MAX_LEVEL,
	FIRST_CITY_MAX_LEVEL = FIRST_CITY_MAX_LEVEL,
	expFromMonster = expFromMonster,
	expToNext = expToNext,

	-- TBD: progression.baseHp / baseMp / baseStamina / baseCarryWeight (base status ของตัวละคร)
	-- TBD: progression.hpPerLevel / mpPerLevel / staminaPerLevel
	-- TBD: progression.healthPerLevel (สุขภาพ -> เพิ่ม HP + MP)
	-- TBD: progression.breathPerLevel (ลมหายใจ -> เพิ่ม Stamina)
	-- TBD: progression.strengthPerLevel (กำลัง -> เพิ่ม Carry Weight)
	-- TBD: stats.conversion (สุขภาพ -> HP/MP, ลมหายใจ -> Stamina, กำลัง -> Carry Weight)
	-- TBD: progression.expFalloffWhenMonsterLowerLevel
	-- TBD: combat.damageFormula (ค่าดาเมจมาจากการอัปสกิล + Gear Score เท่านั้น — BALANCE §2.1)
	-- TBD: combat.gearScoreFormula
	-- TBD: stamina.regenPerSecond (LOCKED: ฟื้นเองเมื่อไม่ได้ใช้), sprintCostPerSecond, skillCosts
	-- TBD: economy.marketplaceFeePct
	-- TBD: inventory.characterSlots
	-- TBD: pets.tierRates
	-- NOTE: Damage Cap (Diminishing Returns) ถูกตัดออกชั่วคราว — BALANCE §14 ห้ามเพิ่มค่าที่นี่จนกว่าจะสั่ง
}

return Balance
