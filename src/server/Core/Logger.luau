--!strict
--[[
	Logger — structured logger ฝั่ง Server (AGENT.md §11)

	เป็นที่เดียวในโปรเจกต์ที่อนุญาตให้เรียก print/warn
	โค้ดธุรกิจต้องใช้ Logger.scope("<ชื่อ>") เท่านั้น — ห้ามเรียก print/warn ตรง ๆ
]]

export type Scope = {
	info: (message: string, fields: { [string]: any }?) -> (),
	warn: (message: string, fields: { [string]: any }?) -> (),
	error: (message: string, fields: { [string]: any }?) -> (),
}

local Logger = {}

local function formatFields(fields: { [string]: any }?): string
	if fields == nil then
		return ""
	end

	local parts: { string } = {}
	for key, value in pairs(fields) do
		table.insert(parts, tostring(key) .. "=" .. tostring(value))
	end
	table.sort(parts)

	return " " .. table.concat(parts, " ")
end

local function emit(level: string, scopeName: string, message: string, fields: { [string]: any }?)
	local line = string.format("[%s] [%s] %s%s", level, scopeName, message, formatFields(fields))
	if level == "WARN" or level == "ERROR" then
		warn(line)
	else
		print(line)
	end
end

function Logger.scope(name: string): Scope
	assert(type(name) == "string" and name ~= "", "Logger.scope: name is required")

	local scope: Scope = {
		info = function(message: string, fields: { [string]: any }?)
			emit("INFO", name, message, fields)
		end,
		warn = function(message: string, fields: { [string]: any }?)
			emit("WARN", name, message, fields)
		end,
		error = function(message: string, fields: { [string]: any }?)
			emit("ERROR", name, message, fields)
		end,
	}

	return scope
end

return Logger
