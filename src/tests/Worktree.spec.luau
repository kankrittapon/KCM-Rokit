--!strict
--[[
	Test spec สำหรับ docs/worktree.json — กันผังไม่ตรงกับโค้ดจริง
	รัน: lune run src/tests/run_all.luau
]]

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Balance = require("../shared/Config/Balance")
local Monsters = require("../shared/Config/Monsters")
local Items = require("../shared/Config/Items")
local World = require("../shared/Config/World")

local CONFIG_ROOTS: { [string]: any } = {
	Balance = Balance,
	Monsters = Monsters,
	Items = Items,
	World = World,
}

local function check(condition: boolean, message: string)
	assert(condition, message)
end

local function resolveConfigRef(ref: string): (any, string?)
	local rootName, rest = string.match(ref, "^([^.]+)%.(.+)$")
	if rootName == nil or rest == nil then
		return nil, "invalid ref format"
	end
	local root = CONFIG_ROOTS[rootName]
	if root == nil then
		return nil, "unknown config root " .. rootName
	end
	local current: any = root
	for segment in string.gmatch(rest, "[^.]+") do
		if type(current) ~= "table" then
			return nil, "not a table before segment " .. segment
		end
		local index = tonumber(segment)
		local key: any = if index ~= nil then index else segment
		if current[key] == nil then
			return nil, "missing segment " .. segment
		end
		current = current[key]
	end
	return current, nil
end

local VALID_STATUS: { [string]: boolean } = {
	done = true,
	doing = true,
	planned = true,
}

local VALID_SIZE: { [string]: boolean } = {
	minor = true,
	major = true,
}

local FORBIDDEN_DETAIL_TERMS = {
	"service",
	"intent",
	"payload",
	".luau",
	".md",
	"tbd",
	"placeholder",
	"rate limit",
	"honeypot",
	"hmac",
	"session lock",
}

local function hasCycle(nodesById: { [string]: any }): boolean
	-- 0 = unvisited, 1 = visiting, 2 = visited
	local state: { [string]: number } = {}

	local function visit(id: string): boolean
		local st = state[id] or 0
		if st == 1 then
			return true
		end
		if st == 2 then
			return false
		end
		state[id] = 1
		local node = nodesById[id]
		for _, depId in node.requires do
			if visit(depId) then
				return true
			end
		end
		state[id] = 2
		return false
	end

	for id in nodesById do
		if visit(id) then
			return true
		end
	end
	return false
end

local suite = {}

function suite.run()
	local raw = fs.readFile("docs/worktree.json")
	local data = serde.decode("json", raw) :: any
	check(type(data) == "table", "worktree.json must decode to an object")
	check(type(data.categories) == "table" and #data.categories > 0, "categories must be a non-empty array")
	check(type(data.nodes) == "table" and #data.nodes > 0, "nodes must be a non-empty array")

	-- ตรวจ categories และกัน id ซ้ำ
	local categoryIds: { [string]: boolean } = {}
	for i, cat in data.categories do
		check(type(cat.id) == "string" and #cat.id > 0, string.format("category[%d] missing id", i))
		check(not categoryIds[cat.id], string.format("duplicate category id: %s", cat.id))
		check(type(cat.name) == "string" and #cat.name > 0, string.format("category %s missing name", cat.id))
		check(
			type(cat.color) == "string" and string.match(cat.color, "^#%x%x%x%x%x%x$") ~= nil,
			string.format("category %s has invalid color: %s", cat.id, tostring(cat.color))
		)
		categoryIds[cat.id] = true
	end

	-- ตรวจ nodes พื้นฐาน, id ไม่ซ้ำ, category/status/size และ source มีไฟล์จริง
	local nodesById: { [string]: any } = {}
	local referencedSources: { [string]: boolean } = {}
	local labelOwners: { [string]: string } = {}

	for i, node in data.nodes do
		check(type(node.id) == "string" and #node.id > 0, string.format("node[%d] missing id", i))
		check(nodesById[node.id] == nil, string.format("duplicate node id: %s", node.id))
		check(
			type(node.category) == "string" and categoryIds[node.category] == true,
			string.format("node %s has unknown category: %s", node.id, tostring(node.category))
		)
		check(type(node.name) == "string" and #node.name > 0, string.format("node %s missing name", node.id))
		check(type(node.summary) == "string" and #node.summary > 0, string.format("node %s missing summary", node.id))
		check(
			type(node.status) == "string" and VALID_STATUS[node.status] == true,
			string.format("node %s has invalid status: %s", node.id, tostring(node.status))
		)
		check(
			type(node.size) == "string" and VALID_SIZE[node.size] == true,
			string.format("node %s has invalid size: %s", node.id, tostring(node.size))
		)
		check(type(node.requires) == "table", string.format("node %s requires must be an array", node.id))

		if node.source ~= nil then
			check(
				type(node.source) == "table" and #node.source > 0,
				string.format("node %s source must be a non-empty array when present", node.id)
			)
			for _, srcPath in node.source do
				check(
					type(srcPath) == "string" and #srcPath > 0,
					string.format("node %s has invalid source entry", node.id)
				)
				check(fs.isFile(srcPath), string.format("node %s references missing file: %s", node.id, srcPath))
				referencedSources[srcPath] = true
			end
		end

		check(
			node.details ~= nil and type(node.details) == "table",
			string.format("node %s details must be an array", node.id)
		)
		check(
			#node.details >= 3 and #node.details <= 7,
			string.format("node %s details must contain 3-7 items (got %d)", node.id, #node.details)
		)
		for j, detail in node.details do
			check(
				type(detail) == "string" and string.match(detail, "%S") ~= nil,
				string.format("node %s details[%d] must be a non-empty string", node.id, j)
			)
			local lowered = string.lower(detail)
			for _, term in FORBIDDEN_DETAIL_TERMS do
				check(
					not string.find(lowered, term, 1, true),
					string.format("node %s details[%d] contains forbidden term '%s': %s", node.id, j, term, detail)
				)
			end
			check(
				string.match(detail, "%a_%a") == nil,
				string.format("node %s details[%d] contains an item id-like token: %s", node.id, j, detail)
			)
		end

		if node.values ~= nil then
			check(type(node.values) == "table", string.format("node %s values must be an array", node.id))
			local seenRefs: { [string]: boolean } = {}
			for j, entry in node.values do
				check(type(entry) == "table", string.format("node %s values[%d] must be an object", node.id, j))
				check(
					type(entry.label) == "string" and string.match(entry.label, "%S") ~= nil,
					string.format("node %s values[%d] missing label", node.id, j)
				)
				local existingLabelOwner = labelOwners[entry.label]
				check(
					existingLabelOwner == nil,
					string.format(
						"node %s values[%d] has duplicate value label '%s' (already used by node %s)",
						node.id,
						j,
						entry.label,
						existingLabelOwner or ""
					)
				)
				labelOwners[entry.label] = node.id
				check(
					not string.find(entry.label, " (ตอนนี้ ", 1, true),
					string.format(
						"node %s values[%d] label must not contain ' (ตอนนี้ ': %s",
						node.id,
						j,
						entry.label
					)
				)
				check(
					type(entry.ref) == "string" and #entry.ref > 0,
					string.format("node %s values[%d] missing ref", node.id, j)
				)
				check(not seenRefs[entry.ref], string.format("node %s has duplicate value ref: %s", node.id, entry.ref))
				seenRefs[entry.ref] = true
				check(
					type(entry.value) == "number",
					string.format(
						"node %s value ref %s: JSON value=%s must be a number (Config value=%s)",
						node.id,
						entry.ref,
						tostring(entry.value),
						tostring((resolveConfigRef(entry.ref)))
					)
				)
				if entry.unit ~= nil then
					check(
						type(entry.unit) == "string" and string.match(entry.unit, "%S") ~= nil,
						string.format("node %s value ref %s has invalid unit", node.id, entry.ref)
					)
				end
				if entry.format ~= nil then
					check(
						entry.format == "percent",
						string.format(
							"node %s value ref %s has unsupported format: %s",
							node.id,
							entry.ref,
							tostring(entry.format)
						)
					)
				end

				local actual, resolveErr = resolveConfigRef(entry.ref)
				check(
					actual ~= nil and type(actual) == "number",
					string.format(
						"node %s value ref %s not found as number: JSON value=%s, Config value=%s (%s)",
						node.id,
						entry.ref,
						tostring(entry.value),
						tostring(actual),
						resolveErr or ("type " .. type(actual))
					)
				)
				check(
					actual == entry.value,
					string.format(
						"node %s value ref %s mismatch: JSON value=%s, Config value=%s",
						node.id,
						entry.ref,
						tostring(entry.value),
						tostring(actual)
					)
				)
			end
		end

		nodesById[node.id] = node
	end

	-- ตรวจ requires มีจริง และถ้า node เป็น done ทุก requires ต้องเป็น done
	for _, node in data.nodes do
		local seenDep: { [string]: boolean } = {}
		for _, depId in node.requires do
			check(
				type(depId) == "string" and nodesById[depId] ~= nil,
				string.format("node %s requires unknown node: %s", node.id, tostring(depId))
			)
			check(depId ~= node.id, string.format("node %s cannot require itself", node.id))
			check(not seenDep[depId], string.format("node %s has duplicate require: %s", node.id, depId))
			seenDep[depId] = true

			if node.status == "done" then
				local dep = nodesById[depId]
				check(
					dep.status == "done",
					string.format(
						"done node %s requires non-done node %s (status=%s)",
						node.id,
						depId,
						tostring(dep.status)
					)
				)
			end
		end
	end

	-- ตรวจว่าไม่มีวงวน (cycle)
	check(not hasCycle(nodesById), "worktree.json contains a dependency cycle")

	-- ทุกไฟล์ใน src/server/Services/*.luau ต้องถูกอ้างใน source ของอย่างน้อยหนึ่งโหนด
	local serviceEntries = fs.readDir("src/server/Services")
	local serviceCount = 0
	for _, entry in serviceEntries do
		if string.sub(entry, -5) == ".luau" then
			serviceCount += 1
			local relPath = "src/server/Services/" .. entry
			check(
				referencedSources[relPath] == true,
				string.format("service %s is not referenced in any node source in docs/worktree.json", relPath)
			)
		end
	end
	check(serviceCount > 0, "expected at least one service file in src/server/Services")
end

return suite
