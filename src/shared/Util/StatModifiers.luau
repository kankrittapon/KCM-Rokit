--!strict
--[[
	StatModifiers — ระบบรวมบัฟ/ดีบัฟแบบบริสุทธิ์ (docs/INTERFACES.md §1.3)

	- ไม่พึ่ง Roblox API — ผู้เรียกส่ง `now` เข้ามาเอง (pure — test ได้ด้วย Lune)
	- สูตรคำนวณ: (base + sum(add)) * product(mul) แล้ว clamp ตามเพดานของ stat นั้น (ถ้ามี)
	- เพิ่มซ้ำด้วย id เดิม = แทนที่ของเดิม (ไม่ซ้อน)
	- รองรับทุก stat (moveSpeed, maxHp, maxMp, maxStamina, maxWeight ฯลฯ)
]]

export type ModifierKind = "add" | "mul"

export type Modifier = {
	id: string,
	stat: string,
	kind: ModifierKind,
	value: number,
	expiresAt: number?,
}

export type Bounds = {
	min: number?,
	max: number?,
}

export type StatModifiers = {
	Add: (self: StatModifiers, modifier: Modifier) -> string?,
	Remove: (self: StatModifiers, id: string) -> (boolean, string?),
	Get: (self: StatModifiers, id: string) -> Modifier?,
	PruneExpired: (self: StatModifiers, now: number) -> { string },
	Evaluate: (self: StatModifiers, stat: string, base: number, now: number) -> number,
	Clear: (self: StatModifiers) -> (),
}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function cloneModifier(modifier: Modifier): Modifier
	return {
		id = modifier.id,
		stat = modifier.stat,
		kind = modifier.kind,
		value = modifier.value,
		expiresAt = modifier.expiresAt,
	}
end

local StatModifiers = {}
StatModifiers.__index = StatModifiers

function StatModifiers.new(boundsByStat: { [string]: Bounds }?): StatModifiers
	local instance = setmetatable({}, StatModifiers)
	local byId: { [string]: Modifier } = {}
	local boundsMap: { [string]: Bounds } = {}

	if boundsByStat ~= nil then
		for stat, bounds in pairs(boundsByStat) do
			assert(type(stat) == "string" and stat ~= "", "StatModifiers.new: stat key must be a non-empty string")
			if bounds.min ~= nil then
				assert(isFiniteNumber(bounds.min), "StatModifiers.new: min must be a finite number")
			end
			if bounds.max ~= nil then
				assert(isFiniteNumber(bounds.max), "StatModifiers.new: max must be a finite number")
			end
			if bounds.min ~= nil and bounds.max ~= nil then
				assert(bounds.min <= bounds.max, "StatModifiers.new: min must be <= max")
			end
			boundsMap[stat] = { min = bounds.min, max = bounds.max }
		end
	end

	-- เพิ่มหรือแทนที่ modifier ด้วย id เดิม — คืน stat เดิมถ้ามีการแทนที่
	function instance:Add(modifier: Modifier): string?
		assert(type(modifier) == "table", "StatModifiers.Add: modifier must be a table")
		assert(type(modifier.id) == "string" and modifier.id ~= "", "StatModifiers.Add: id must be a non-empty string")
		assert(
			type(modifier.stat) == "string" and modifier.stat ~= "",
			"StatModifiers.Add: stat must be a non-empty string"
		)
		assert(modifier.kind == "add" or modifier.kind == "mul", "StatModifiers.Add: kind must be 'add' or 'mul'")
		assert(isFiniteNumber(modifier.value), "StatModifiers.Add: value must be a finite number")
		if modifier.expiresAt ~= nil then
			assert(isFiniteNumber(modifier.expiresAt), "StatModifiers.Add: expiresAt must be a finite number")
		end

		local previous = byId[modifier.id]
		local previousStat = if previous ~= nil then previous.stat else nil
		byId[modifier.id] = cloneModifier(modifier)
		return previousStat
	end

	-- ลบ modifier ตาม id — คืน (ลบสำเร็จไหม, stat ของตัวที่ลบ)
	function instance:Remove(id: string): (boolean, string?)
		assert(type(id) == "string" and id ~= "", "StatModifiers.Remove: id must be a non-empty string")
		local existing = byId[id]
		if existing == nil then
			return false, nil
		end
		byId[id] = nil
		return true, existing.stat
	end

	function instance:Get(id: string): Modifier?
		local existing = byId[id]
		if existing == nil then
			return nil
		end
		return cloneModifier(existing)
	end

	-- ลบ modifier ที่หมดอายุแล้ว (expiresAt <= now) — คืนรายการ stat ที่ได้รับผลกระทบ
	function instance:PruneExpired(now: number): { string }
		assert(isFiniteNumber(now), "StatModifiers.PruneExpired: now must be a finite number")

		local expiredIds: { string } = {}
		local affectedSet: { [string]: boolean } = {}
		for id, modifier in pairs(byId) do
			if modifier.expiresAt ~= nil and modifier.expiresAt <= now then
				table.insert(expiredIds, id)
				affectedSet[modifier.stat] = true
			end
		end

		for _, id in expiredIds do
			byId[id] = nil
		end

		local affectedStats: { string } = {}
		for stat in pairs(affectedSet) do
			table.insert(affectedStats, stat)
		end
		table.sort(affectedStats)
		return affectedStats
	end

	-- คำนวณ (base + sum(add)) * product(mul) โดยข้ามตัวที่หมดอายุ แล้ว clamp ตามเพดานของ stat
	function instance:Evaluate(stat: string, base: number, now: number): number
		assert(type(stat) == "string" and stat ~= "", "StatModifiers.Evaluate: stat must be a non-empty string")
		assert(isFiniteNumber(base), "StatModifiers.Evaluate: base must be a finite number")
		assert(isFiniteNumber(now), "StatModifiers.Evaluate: now must be a finite number")

		local sumAdd = 0
		local prodMul = 1

		for _, modifier in pairs(byId) do
			if modifier.stat == stat and (modifier.expiresAt == nil or modifier.expiresAt > now) then
				if modifier.kind == "add" then
					sumAdd += modifier.value
				else
					prodMul *= modifier.value
				end
			end
		end

		local result = (base + sumAdd) * prodMul
		local bounds = boundsMap[stat]
		if bounds ~= nil then
			if bounds.min ~= nil and result < bounds.min then
				result = bounds.min
			end
			if bounds.max ~= nil and result > bounds.max then
				result = bounds.max
			end
		end

		return result
	end

	function instance:Clear()
		table.clear(byId)
	end

	return instance
end

return StatModifiers
