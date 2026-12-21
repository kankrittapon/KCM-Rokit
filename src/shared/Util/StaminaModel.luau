--!strict
--[[
	StaminaModel — สถานะ Stamina แบบบริสุทธิ์ (docs/BALANCE.md §2.1.4)

	รับ Balance เป็น dependency เพื่อ test ด้วย Lune
	Server เท่านั้นที่เป็นผู้เรียกใช้/หัก/ฟื้น Stamina — Client แจ้ง intent ได้เท่านั้น
]]

export type State = {
	current: number,
	max: number,
	exhausted: boolean,
	regenDelay: number,
}

export type StaminaAction = "Dodge" | "Jump" | "MobilitySkill"

export type StaminaModel = {
	New: (self: StaminaModel, maxStamina: number) -> State,
	CanSprint: (self: StaminaModel, state: State) -> boolean,
	CanJump: (self: StaminaModel, state: State) -> boolean,
	MarkSprintStop: (self: StaminaModel, state: State) -> (),
	DrainSprint: (self: StaminaModel, state: State, dt: number) -> number,
	Consume: (self: StaminaModel, state: State, action: StaminaAction, mobilityCost: number?) -> boolean,
	Tick: (self: StaminaModel, state: State, dt: number, isAttacking: boolean) -> (),
}

local StaminaModel = {}
StaminaModel.__index = StaminaModel

function StaminaModel.new(balance: any): StaminaModel
	local instance = setmetatable({}, StaminaModel)
	local config = balance.Stamina

	function instance:New(maxStamina: number): State
		assert(type(maxStamina) == "number" and maxStamina > 0, "StaminaModel.New: maxStamina must be > 0")

		return {
			current = maxStamina,
			max = maxStamina,
			exhausted = false,
			regenDelay = 0,
		}
	end

	function instance:CanSprint(state: State): boolean
		return not state.exhausted and state.current > 0
	end

	-- กระโดดได้เมื่อ Stamina ปัจจุบัน >= COST_JUMP (สอดคล้องกับ Consume("Jump"))
	function instance:CanJump(state: State): boolean
		return state.current >= config.COST_JUMP
	end

	function instance:MarkSprintStop(state: State)
		state.regenDelay = config.REGEN_DELAY_SECONDS
	end

	-- หัก Stamina ระหว่างวิ่ง (ต่อ tick) — คืนค่าที่หักจริง
	function instance:DrainSprint(state: State, dt: number): number
		if dt <= 0 then
			return 0
		end

		local cost = config.COST_SPRINT_PER_SECOND * dt
		local spent = math.min(state.current, cost)
		state.current -= spent

		if state.current <= 0 then
			state.current = 0
			state.exhausted = true
			state.regenDelay = config.REGEN_DELAY_SECONDS
		end

		return spent
	end

	-- ใช้ Stamina กับการกระทำที่ต้องจ่ายครั้งเดียว (Dodge / Jump / Mobility skill)
	function instance:Consume(state: State, action: StaminaAction, mobilityCost: number?): boolean
		local cost: number
		if action == "Dodge" then
			cost = config.COST_DODGE
		elseif action == "Jump" then
			cost = config.COST_JUMP
		elseif action == "MobilitySkill" then
			assert(
				type(mobilityCost) == "number"
					and mobilityCost >= config.COST_MOBILITY_SKILL_MIN
					and mobilityCost <= config.COST_MOBILITY_SKILL_MAX,
				"StaminaModel.Consume: mobilityCost must be within BALANCE range"
			)
			cost = mobilityCost :: number
		else
			error("StaminaModel.Consume: unknown stamina action")
		end

		-- Exhausted: ห้ามวิ่ง/แดช/สกิลเคลื่อนที่ จนกว่าจะฟื้นเกิน 20% ของ Max
		if (action == "Dodge" or action == "MobilitySkill") and state.exhausted then
			return false
		end

		if state.current < cost then
			return false
		end

		state.current -= cost
		state.regenDelay = config.REGEN_DELAY_SECONDS

		if state.current <= 0 then
			state.current = 0
			state.exhausted = true
		end

		return true
	end

	-- ฟื้น Stamina ตามเวลา (เรียกเมื่อไม่ได้วิ่งอยู่)
	function instance:Tick(state: State, dt: number, isAttacking: boolean)
		if dt <= 0 then
			return
		end

		local activeDt = dt

		if state.regenDelay > 0 then
			local consumed = math.min(state.regenDelay, activeDt)
			state.regenDelay -= consumed
			activeDt -= consumed
		end

		if activeDt <= 0 or state.current >= state.max then
			return
		end

		local rate = if isAttacking then config.REGEN_ATTACKING_PER_SECOND else config.REGEN_IDLE_PER_SECOND
		state.current = math.min(state.max, state.current + rate * activeDt)

		local threshold = state.max * (config.EXHAUSTED_RECOVERY_THRESHOLD_PCT / 100)
		if state.exhausted and state.current > threshold then
			state.exhausted = false
		end
	end

	return instance
end

return StaminaModel
