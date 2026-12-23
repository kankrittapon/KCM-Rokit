--!strict
--[[
	MonsterAI — State machine และพฤติกรรมต่อ archetype แบบบริสุทธิ์ (pure — test ได้ด้วย Lune)

	State machine: Idle -> Chase -> Attack -> Return (Leash) -> Dead -> Respawn
	พฤติกรรมเฉพาะ archetype แยกอยู่ใน ARCHETYPE_BEHAVIORS — เพิ่มชนิดใหม่ได้โดยไม่แก้ state machine หลัก
]]

export type AIState = "Idle" | "Chase" | "Attack" | "Return" | "Dead"

export type Point2D = {
	x: number,
	z: number,
}

export type TargetCandidate = {
	id: string,
	x: number,
	z: number,
	alive: boolean,
	inSafeZone: boolean?,
}

export type MonsterSnapshot = {
	archetype: string,
	state: AIState,
	x: number,
	z: number,
	homeX: number,
	homeZ: number,
	targetId: string?,
	nextAttackAt: number,
	nextBuffAt: number,
}

export type StepContext = {
	now: number,
	candidates: { TargetCandidate },
	hasAllyInBuffRadius: boolean,
	aggroRange: number,
	leashRange: number,
	returnStopDistance: number,
	archetypeConfig: any,
}

export type StepDecision = {
	nextState: AIState,
	targetId: string?,
	moveTarget: Point2D?,
	attackTargetId: string?,
	castSupportBuff: boolean,
	resetHp: boolean,
}

local function dist2D(ax: number, az: number, bx: number, bz: number): number
	local dx = bx - ax
	local dz = bz - az
	return math.sqrt(dx * dx + dz * dz)
end

local function isTargetable(candidate: TargetCandidate): boolean
	return candidate.alive and candidate.inSafeZone ~= true
end

local function findCandidateById(candidates: { TargetCandidate }, id: string?): TargetCandidate?
	if id == nil then
		return nil
	end
	for _, c in candidates do
		if c.id == id and isTargetable(c) then
			return c
		end
	end
	return nil
end

-- พฤติกรรมเฉพาะ archetype: รับมอนสเตอร์ + เป้าที่ยังมีชีวิต -> คืนการตัดสินใจต่อสู้
type CombatBehavior = (
	monster: MonsterSnapshot,
	target: TargetCandidate,
	ctx: StepContext,
	distToTarget: number
) -> StepDecision

local function meleeCombat(
	monster: MonsterSnapshot,
	target: TargetCandidate,
	ctx: StepContext,
	distToTarget: number
): StepDecision
	local range = ctx.archetypeConfig.attackRange
	if distToTarget <= range then
		return {
			nextState = "Attack",
			targetId = target.id,
			moveTarget = nil,
			attackTargetId = if ctx.now >= monster.nextAttackAt then target.id else nil,
			castSupportBuff = false,
			resetHp = false,
		}
	end

	return {
		nextState = "Chase",
		targetId = target.id,
		moveTarget = { x = target.x, z = target.z },
		attackTargetId = nil,
		castSupportBuff = false,
		resetHp = false,
	}
end

local function rangedCombat(
	monster: MonsterSnapshot,
	target: TargetCandidate,
	ctx: StepContext,
	distToTarget: number
): StepDecision
	local cfg = ctx.archetypeConfig
	local minRange = cfg.preferredMinRange or 15
	local maxRange = cfg.attackRange
	local attackId = if distToTarget <= maxRange and ctx.now >= monster.nextAttackAt then target.id else nil

	-- ใกล้เกิน preferredMinRange → ถอยรักษาระยะห่าง
	if distToTarget < minRange then
		local dx = monster.x - target.x
		local dz = monster.z - target.z
		local mag = math.sqrt(dx * dx + dz * dz)
		local nx = if mag > 1e-4 then dx / mag else 1
		local nz = if mag > 1e-4 then dz / mag else 0
		local stepBack = (minRange - distToTarget) + 3
		return {
			nextState = "Attack",
			targetId = target.id,
			moveTarget = { x = monster.x + nx * stepBack, z = monster.z + nz * stepBack },
			attackTargetId = attackId,
			castSupportBuff = false,
			resetHp = false,
		}
	end

	if distToTarget <= maxRange then
		return {
			nextState = "Attack",
			targetId = target.id,
			moveTarget = nil,
			attackTargetId = attackId,
			castSupportBuff = false,
			resetHp = false,
		}
	end

	return {
		nextState = "Chase",
		targetId = target.id,
		moveTarget = { x = target.x, z = target.z },
		attackTargetId = nil,
		castSupportBuff = false,
		resetHp = false,
	}
end

local function supportCombat(
	monster: MonsterSnapshot,
	target: TargetCandidate,
	ctx: StepContext,
	distToTarget: number
): StepDecision
	local decision = meleeCombat(monster, target, ctx, distToTarget)
	if ctx.hasAllyInBuffRadius and ctx.now >= monster.nextBuffAt then
		decision.castSupportBuff = true
	end
	return decision
end

-- ตารางพฤติกรรมต่อ archetype (เพิ่มชนิดใหม่ได้ที่นี่หรือใช้ meleeCombat เป็นค่าเริ่มต้น)
local ARCHETYPE_BEHAVIORS: { [string]: CombatBehavior } = {
	Melee = meleeCombat,
	Ranged = rangedCombat,
	Support = supportCombat,
	MiniBoss = meleeCombat,
}

local MonsterAI = {}

MonsterAI.ARCHETYPE_BEHAVIORS = ARCHETYPE_BEHAVIORS

function MonsterAI.FindNearestTarget(
	posX: number,
	posZ: number,
	candidates: { TargetCandidate },
	aggroRange: number
): TargetCandidate?
	local best: TargetCandidate? = nil
	local bestDistSq = aggroRange * aggroRange

	for _, candidate in candidates do
		if isTargetable(candidate) then
			local dx = candidate.x - posX
			local dz = candidate.z - posZ
			local distSq = dx * dx + dz * dz
			if distSq <= bestDistSq then
				bestDistSq = distSq
				best = candidate
			end
		end
	end

	return best
end

function MonsterAI.Step(monster: MonsterSnapshot, ctx: StepContext): StepDecision
	if monster.state == "Dead" then
		return {
			nextState = "Dead",
			targetId = nil,
			moveTarget = nil,
			attackTargetId = nil,
			castSupportBuff = false,
			resetHp = false,
		}
	end

	local distHome = dist2D(monster.x, monster.z, monster.homeX, monster.homeZ)

	-- กำลังกลับบ้าน: เมื่อถึงจุดเกิดให้กลับเป็น Idle และฟื้น HP เต็ม
	if monster.state == "Return" then
		if distHome <= ctx.returnStopDistance then
			return {
				nextState = "Idle",
				targetId = nil,
				moveTarget = nil,
				attackTargetId = nil,
				castSupportBuff = false,
				resetHp = true,
			}
		end
		return {
			nextState = "Return",
			targetId = nil,
			moveTarget = { x = monster.homeX, z = monster.homeZ },
			attackTargetId = nil,
			castSupportBuff = false,
			resetHp = true,
		}
	end

	-- หลุด LeashRange (ทั้งตัวมอนหรือเป้าไกลจากบ้านเกิน) → กลับบ้าน + รีเซ็ต HP
	if distHome > ctx.leashRange then
		return {
			nextState = "Return",
			targetId = nil,
			moveTarget = { x = monster.homeX, z = monster.homeZ },
			attackTargetId = nil,
			castSupportBuff = false,
			resetHp = true,
		}
	end

	local target = findCandidateById(ctx.candidates, monster.targetId)
	if target ~= nil then
		local targetDistHome = dist2D(target.x, target.z, monster.homeX, monster.homeZ)
		if targetDistHome > ctx.leashRange then
			target = nil
		end
	end

	if target == nil then
		target = MonsterAI.FindNearestTarget(monster.x, monster.z, ctx.candidates, ctx.aggroRange)
	end

	if target == nil then
		if distHome > ctx.returnStopDistance then
			return {
				nextState = "Return",
				targetId = nil,
				moveTarget = { x = monster.homeX, z = monster.homeZ },
				attackTargetId = nil,
				castSupportBuff = false,
				resetHp = true,
			}
		end
		return {
			nextState = "Idle",
			targetId = nil,
			moveTarget = nil,
			attackTargetId = nil,
			castSupportBuff = false,
			resetHp = false,
		}
	end

	local distToTarget = dist2D(monster.x, monster.z, target.x, target.z)
	local behavior = ARCHETYPE_BEHAVIORS[monster.archetype] or meleeCombat
	return behavior(monster, target, ctx, distToTarget)
end

return MonsterAI
