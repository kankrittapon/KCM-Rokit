--!strict
--[[
	ProfileMigrate — migration + sanitize PlayerData แบบบริสุทธิ์ (docs/INTERFACES.md §4)

	- แยกออกจาก DataService เพื่อ test ด้วย Lune (DataService ยังเป็นเจ้าของ MIGRATIONS + DataStore)
	- รับ Balance/PlayerData/migrations เป็น dependency — ไม่มี Roblox API ในไฟล์นี้
	- กันข้อมูลเสีย: NaN / ±inf / ชนิดผิด / ค่าเกินช่วง → ใช้ค่า default หรือ clamp
	- migration ต้อง idempotent (รันซ้ำได้ไม่พัง) และห้ามเรียก network
]]

export type ProfileMigrate = {
	Migrate: (self: ProfileMigrate, raw: any, now: number) -> any,
}

local ProfileMigrate = {}
ProfileMigrate.__index = ProfileMigrate

local function finiteNumber(value: any): number?
	if type(value) ~= "number" or value ~= value then
		return nil -- NaN
	end
	if value == math.huge or value == -math.huge then
		return nil
	end
	return value
end

local function sanitizeInteger(value: any, fallback: number): number
	local finite = finiteNumber(value)
	if finite == nil then
		return fallback
	end
	return math.floor(finite)
end

local function cloneTable(value: any): any
	if type(value) ~= "table" then
		return value
	end
	return table.clone(value)
end

function ProfileMigrate.new(balance: any, playerData: any, migrations: { [number]: (any) -> any }): ProfileMigrate
	local instance = setmetatable({}, ProfileMigrate)

	function instance.Migrate(_self: ProfileMigrate, raw: any, now: number): any
		assert(type(raw) == "table", "ProfileMigrate: profile is not a table")

		local schemaVersion: number = playerData.SCHEMA_VERSION
		local version = sanitizeInteger(raw.schemaVersion, 1)
		if version < 1 then
			version = 1
		end
		if version > schemaVersion then
			error(string.format("unsupported future schemaVersion %d", version))
		end

		local data = raw
		while version < schemaVersion do
			local migrate = migrations[version]
			if migrate ~= nil then
				data = migrate(data)
				assert(type(data) == "table", "ProfileMigrate: migration must return a table")
			end
			version += 1
			data.schemaVersion = version
		end

		local defaults = playerData.CreateDefault(now)
		for key, default in pairs(defaults) do
			if data[key] == nil then
				data[key] = cloneTable(default)
			end
		end

		-- sanitize ค่าหลักไม่ให้หลุดช่วง (ข้อมูลเก่าหรือข้อมูลเสีย) — NaN/inf ต้องไม่หลุดเข้าไป
		data.level = math.clamp(sanitizeInteger(data.level, 1), 1, balance.MAX_LEVEL)
		data.exp = math.max(0, sanitizeInteger(data.exp, 0))
		data.skillPointsSpent = math.max(0, sanitizeInteger(data.skillPointsSpent, 0))
		data.gold = math.max(0, sanitizeInteger(data.gold, 0))
		data.travelerCoins = math.max(0, sanitizeInteger(data.travelerCoins, 0))
		if type(data.closeOnHit) ~= "boolean" then
			data.closeOnHit = true
		end
		local baseKarma = if type(balance.Character) == "table"
				and type(balance.Character.BASE_KARMA) == "number"
			then balance.Character.BASE_KARMA
			else 0
		data.karma = sanitizeInteger(data.karma, baseKarma)

		if type(data.stats) ~= "table" then
			data.stats = {}
		end
		for _, key in { "health", "breath", "strength" } do
			local finite = finiteNumber(data.stats[key])
			if finite == nil then
				data.stats[key] = defaults.stats[key]
			else
				data.stats[key] = math.clamp(math.floor(finite), 1, balance.Stats.SECONDARY.MAX_LEVEL)
			end
		end

		for _, key in { "inventory", "storage", "family", "enchant", "pets", "fairy" } do
			if type(data[key]) ~= "table" then
				data[key] = {}
			end
		end

		-- เก็บค่าผิดรูปไว้ใต้ key ที่ไม่ใช่ช่องจริง ห้ามให้ stat หรือเขียนทับของเดิม
		if data.equipped ~= nil and type(data.equipped) ~= "table" then
			data.equipped = { _invalid = data.equipped }
		end
		data.schemaVersion = schemaVersion
		return data
	end

	return instance
end

return ProfileMigrate
