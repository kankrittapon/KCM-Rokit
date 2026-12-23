--!strict
-- ลำดับช่องตามหน้าสวมใส่ (BALANCE §6)
export type Slot = { id: string, name: string, group: "Equipment" | "Artifact" | "Gem", accepts: string }

local slots: { Slot } = {}
local byId: { [string]: Slot } = {}

local function add(id: string, name: string, accepts: string?, group: ("Artifact" | "Gem")?)
	local slot: Slot = { id = id, name = name, group = group or "Equipment", accepts = accepts or id }
	table.insert(slots, slot)
	byId[id] = slot
end

add("MainWeapon", "อาวุธหลัก")
add("SubWeapon", "อาวุธรอง")
add("AwakeningWeapon", "อาวุธปลุกพลัง")
add("Helmet", "หมวก")
add("Armor", "เกราะ")
add("Gloves", "ถุงมือ")
add("Shoes", "รองเท้า")
add("Necklace", "สร้อยคอ")
add("Belt", "เข็มขัด")
add("Ring1", "แหวน 1", "Ring")
add("Ring2", "แหวน 2", "Ring")
add("Earring1", "ต่างหู 1", "Earring")
add("Earring2", "ต่างหู 2", "Earring")
add("StatusStone", "หินเสริมสถานะ")
add("Artifact1", "อาร์ติแฟกต์ซ้าย", "Artifact", "Artifact")
add("Artifact2", "อาร์ติแฟกต์ขวา", "Artifact", "Artifact")
for i = 1, 16 do
	add("Gem" .. i, "เจ็ม " .. i, "Gem", "Gem")
end

return { SLOTS = slots, BY_ID = byId }
