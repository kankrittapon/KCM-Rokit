--!strict
--[[
	LootTable — สุ่มไอเทมดรอปจากมอนสเตอร์แบบบริสุทธิ์ (pure — test ได้ด้วย Lune)

	- สุ่มแต่ละรายการในตารางของ archetype แยกกัน (ไม่มี pity)
	- รับ nextRoll: () -> number ในช่วง [0, 1] เพื่อเทสต์แบบ deterministic
	- ขอบเขต: chance <= 0 ไม่ดรอปเสมอ · chance >= 1 ดรอปเสมอ · roll <= chance ดรอป
]]

export type RolledDrop = {
	itemId: string,
	count: number,
}

local LootTable = {}

function LootTable.Roll(itemsConfig: any, archetype: string, nextRoll: (() -> number)?): { RolledDrop }
	local tableEntries = itemsConfig.LOOT_TABLES[archetype]
	if tableEntries == nil then
		return {}
	end

	local rollFn = nextRoll or math.random
	local drops: { RolledDrop } = {}

	for _, entry in tableEntries do
		local dropped = false
		if entry.chance <= 0 then
			dropped = false
		elseif entry.chance >= 1 then
			dropped = true
		else
			local r = rollFn()
			if r <= entry.chance then
				dropped = true
			end
		end

		if dropped and entry.count > 0 then
			table.insert(drops, {
				itemId = entry.itemId,
				count = entry.count,
			})
		end
	end

	return drops
end

return LootTable
