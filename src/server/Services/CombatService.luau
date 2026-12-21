--!strict
--[[
	CombatService — คำนวณผลการโจมตีฝั่ง Server (docs/BALANCE.md §2.2)

	- Base Damage, Crit, Hit Chance, Damage Cap (ZoneCap) ทั้งหมดผ่าน CombatCalc (pure)
	- RNG เกิดฝั่ง Server เท่านั้น — ห้ามรับผลคริ/ผลโดนจาก Client
	- ZoneCap ต่อโซนเป็น TBD (ผู้ใช้จะกำหนดภายหลัง) — ถ้าไม่ส่ง zoneCap = ไม่หัก cap
]]

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local CombatCalcModule = require(Shared:WaitForChild("Util"):WaitForChild("CombatCalc") :: ModuleScript)

local CombatCalc = CombatCalcModule.new(Balance)

export type AttackerStats = CombatCalcModule.AttackerStats
export type TargetStats = CombatCalcModule.TargetStats
export type AttackOptions = CombatCalcModule.AttackOptions
export type AttackResult = CombatCalcModule.AttackResult

local CombatService = {
	Name = "CombatService",
}

function CombatService:Init()
	-- ไม่มี state ถาวร
end

function CombatService:Start()
	-- ไม่มีงานเป็นคาบเวลา — การโจมตีถูกเรียกจาก handler ฝั่ง Server
end

function CombatService:GearScore(ap: number, dp: number): number
	return CombatCalc:GearScore(ap, dp)
end

-- ดาเมจก่อนคิดคริ/ก่อนสุ่ม (ใช้แสดงผลหรือตรวจสอบ)
function CombatService:ComputeDamage(
	ap: number,
	targetDp: number,
	skillMultiplier: number,
	zoneCap: number?
): CombatCalcModule.DamageResult
	return CombatCalc:ComputeDamage(ap, targetDp, skillMultiplier, zoneCap)
end

function CombatService:ResolveAttack(
	attacker: AttackerStats,
	target: TargetStats,
	options: AttackOptions?
): AttackResult
	return CombatCalc:ResolveAttack(attacker, target, options)
end

-- Basic Attack ใช้ SkillMultiplier เริ่มต้นจาก BALANCE (1.0)
function CombatService:ResolveBasicAttack(attacker: AttackerStats, target: TargetStats, zoneCap: number?): AttackResult
	return CombatCalc:ResolveAttack(attacker, target, {
		zoneCap = zoneCap,
	})
end

return CombatService
