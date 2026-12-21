--!strict
local MonstersConfig = require("../shared/Config/Monsters")
local MonsterAI = require("../shared/Util/MonsterAI")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local function makeContext(
	archetype: string,
	candidates: { MonsterAI.TargetCandidate },
	now: number,
	hasAllyInBuffRadius: boolean?
): MonsterAI.StepContext
	return {
		now = now,
		candidates = candidates,
		hasAllyInBuffRadius = hasAllyInBuffRadius == true,
		aggroRange = MonstersConfig.GLOBAL.AGGRO_RANGE,
		leashRange = MonstersConfig.GLOBAL.LEASH_RANGE,
		returnStopDistance = MonstersConfig.GLOBAL.RETURN_STOP_DISTANCE,
		archetypeConfig = MonstersConfig.ARCHETYPES[archetype],
	}
end

local suite = {}

function suite.run()
	-- 1) FindNearestTarget: เลือกเป้าที่มีชีวิตและใกล้ที่สุดใน AggroRange (40)
	local target = MonsterAI.FindNearestTarget(0, 0, {
		{ id = "dead", x = 5, z = 0, alive = false },
		{ id = "far", x = 45, z = 0, alive = true },
		{ id = "p2", x = 30, z = 0, alive = true },
		{ id = "p1", x = 12, z = 0, alive = true },
	}, 40)
	check(target ~= nil and target.id == "p1")

	-- 2) Melee: Idle -> Chase (เป้า 20 studs) -> Attack (เป้า 5 studs <= 6)
	local melee: MonsterAI.MonsterSnapshot = {
		archetype = "Melee",
		state = "Idle",
		x = 0,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = nil,
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dChase = MonsterAI.Step(melee, makeContext("Melee", { { id = "p1", x = 20, z = 0, alive = true } }, 10))
	check(dChase.nextState == "Chase" and dChase.targetId == "p1" and dChase.moveTarget ~= nil)
	check(dChase.attackTargetId == nil)

	local dAttack = MonsterAI.Step(melee, makeContext("Melee", { { id = "p1", x = 5, z = 0, alive = true } }, 10))
	check(dAttack.nextState == "Attack" and dAttack.attackTargetId == "p1" and dAttack.moveTarget == nil)

	-- 3) Ranged: ยิงจากระยะ 25 (<= 30) ไม่ต้องขยับ; ถ้าเป้าเข้ามาใกล้กว่า 15 → ถอยรักษาระยะและยิงได้
	local ranged: MonsterAI.MonsterSnapshot = {
		archetype = "Ranged",
		state = "Idle",
		x = 0,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = nil,
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dRangeStand =
		MonsterAI.Step(ranged, makeContext("Ranged", { { id = "p1", x = 25, z = 0, alive = true } }, 10))
	check(dRangeStand.nextState == "Attack" and dRangeStand.attackTargetId == "p1" and dRangeStand.moveTarget == nil)

	local dRangeKite = MonsterAI.Step(ranged, makeContext("Ranged", { { id = "p1", x = 8, z = 0, alive = true } }, 10))
	check(dRangeKite.nextState == "Attack" and dRangeKite.attackTargetId == "p1")
	check(dRangeKite.moveTarget ~= nil and dRangeKite.moveTarget.x < 0, "ranged must kite away from target")

	-- 4) Support: บัฟเพื่อนเมื่อถึงคูลดาวน์และมีเพื่อนในรัศมี 25
	local support: MonsterAI.MonsterSnapshot = {
		archetype = "Support",
		state = "Chase",
		x = 0,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = "p1",
		nextAttackAt = 15,
		nextBuffAt = 10,
	}
	local dSupportBuff =
		MonsterAI.Step(support, makeContext("Support", { { id = "p1", x = 18, z = 0, alive = true } }, 10, true))
	check(dSupportBuff.castSupportBuff == true)

	-- 5) Leash: มอนหรือเป้าไกลจากบ้านเกิน 80 → Return + resetHp = true
	local leashed: MonsterAI.MonsterSnapshot = {
		archetype = "Melee",
		state = "Chase",
		x = 85,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = "p1",
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dReturn = MonsterAI.Step(leashed, makeContext("Melee", { { id = "p1", x = 86, z = 0, alive = true } }, 10))
	check(dReturn.nextState == "Return" and dReturn.resetHp == true and dReturn.targetId == nil)
	check(dReturn.moveTarget ~= nil and dReturn.moveTarget.x == 0 and dReturn.moveTarget.z == 0)

	-- Return ถึงบ้านแล้ว (<= 3 studs) → Idle + resetHp
	local homeAgain: MonsterAI.MonsterSnapshot = {
		archetype = "Melee",
		state = "Return",
		x = 2,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = nil,
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dIdle = MonsterAI.Step(homeAgain, makeContext("Melee", {}, 10))
	check(dIdle.nextState == "Idle" and dIdle.resetHp == true)

	-- 6) Dead → คงสถานะ Dead
	local dead: MonsterAI.MonsterSnapshot = {
		archetype = "MiniBoss",
		state = "Dead",
		x = 0,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = nil,
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dDead = MonsterAI.Step(dead, makeContext("MiniBoss", { { id = "p1", x = 2, z = 0, alive = true } }, 10))
	check(dDead.nextState == "Dead" and dDead.attackTargetId == nil)

	-- 7) โดนตีขณะ Idle จากนอก AggroRange (55 > 40, <= 80) → ไล่ผู้ตีทันที
	local aggroedFromFar: MonsterAI.MonsterSnapshot = {
		archetype = "Melee",
		state = "Idle",
		x = 0,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = "p1",
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dFarChase =
		MonsterAI.Step(aggroedFromFar, makeContext("Melee", { { id = "p1", x = 55, z = 0, alive = true } }, 10))
	check(dFarChase.nextState == "Chase" and dFarChase.targetId == "p1" and dFarChase.moveTarget ~= nil)

	-- 8) เป้าตายระหว่างไล่ (อยู่นอกบ้าน 20 studs) → เลิก aggro และกลับบ้าน
	local chasingDead: MonsterAI.MonsterSnapshot = {
		archetype = "Melee",
		state = "Chase",
		x = 20,
		z = 0,
		homeX = 0,
		homeZ = 0,
		targetId = "p1",
		nextAttackAt = 0,
		nextBuffAt = 0,
	}
	local dTargetDied =
		MonsterAI.Step(chasingDead, makeContext("Melee", { { id = "p1", x = 22, z = 0, alive = false } }, 10))
	check(dTargetDied.nextState == "Return" and dTargetDied.targetId == nil and dTargetDied.resetHp == true)
end

return suite
