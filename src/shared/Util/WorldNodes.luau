--!strict
--[[
	WorldNodes — ฟังก์ชันคำนวณโหนดเขตปลอดภัย/หมู่บ้านแบบบริสุทธิ์ (pure — test ได้ด้วย Lune)

	- คำนวณระยะทั้งหมดในแนวราบ XZ เท่านั้น
	- ขอบรัศมีนับว่าอยู่ในโหนด (distSq <= radius * radius)
]]

local WorldConfig = require("../Config/World")

export type NodeKind = WorldConfig.NodeKind
export type WorldNode = WorldConfig.WorldNode

local WorldNodes = {}

local function distSqXZ(ax: number, az: number, bx: number, bz: number): number
	local dx = bx - ax
	local dz = bz - az
	return dx * dx + dz * dz
end

function WorldNodes.GetNodeById(nodes: { WorldNode }, id: string): WorldNode?
	for _, node in nodes do
		if node.id == id then
			return node
		end
	end
	return nil
end

function WorldNodes.IsInsideNode(x: number, z: number, node: WorldNode): boolean
	local radius = node.radius
	if radius < 0 then
		return false
	end
	return distSqXZ(x, z, node.center[1], node.center[3]) <= radius * radius
end

function WorldNodes.FindContainingNode(nodes: { WorldNode }, x: number, z: number): WorldNode?
	for _, node in nodes do
		if WorldNodes.IsInsideNode(x, z, node) then
			return node
		end
	end
	return nil
end

function WorldNodes.IsInAnyNode(nodes: { WorldNode }, x: number, z: number): boolean
	return WorldNodes.FindContainingNode(nodes, x, z) ~= nil
end

function WorldNodes.FindNearestByKind(nodes: { WorldNode }, kind: NodeKind, x: number, z: number): WorldNode?
	local best: WorldNode? = nil
	local bestDistSq = math.huge

	for _, node in nodes do
		if node.kind == kind then
			local dSq = distSqXZ(x, z, node.center[1], node.center[3])
			if dSq < bestDistSq then
				bestDistSq = dSq
				best = node
			end
		end
	end

	return best
end

-- ระยะห่างระหว่างขอบโหนดกับขอบโซน (ค่าบวก = ไม่ทับกัน)
function WorldNodes.ZoneClearanceXZ(node: WorldNode, zoneCenter: { number }, zoneRadius: number): number
	local dist = math.sqrt(distSqXZ(node.center[1], node.center[3], zoneCenter[1], zoneCenter[3]))
	return dist - (node.radius + zoneRadius)
end

return WorldNodes
