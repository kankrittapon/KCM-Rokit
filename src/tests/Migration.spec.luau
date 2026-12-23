--!strict
local Balance = require("../shared/Config/Balance")
local PlayerData = require("../shared/Types/PlayerData")
local ProfileMigrateModule = require("../shared/Util/ProfileMigrate")

local function check(condition: boolean, message: string?)
	assert(condition, message or "assertion failed")
end

local suite = {}

function suite.run()
	local migrator = ProfileMigrateModule.new(Balance, PlayerData, {})
	local now = 1700000000

	-- profile ใหม่ (raw = {}) → ได้ default ครบ
	local result = migrator:Migrate({}, now)
	check(result.schemaVersion == 4 and result.createdAt == now and result.lastSeenAt == now)
	check(next(result.equipped) == nil)
	check(result.closeOnHit == true)
	check(
		result.level == 1
			and result.exp == 0
			and result.skillPointsSpent == 0
			and result.gold == 0
			and result.travelerCoins == 0
			and result.karma == 0
	)
	check(result.stats.health == 1 and result.stats.breath == 1 and result.stats.strength == 1)
	check(type(result.inventory) == "table" and type(result.storage) == "table")
	check(type(result.family) == "table" and type(result.enchant) == "table")
	check(type(result.pets) == "table" and type(result.fairy) == "table")

	-- closeOnHit: v3/v4 ที่ไม่มี field หรือค่าไม่ใช่ boolean → ได้ true · false/true ที่ถูกต้องคงเดิม
	check(migrator:Migrate({ schemaVersion = 3, level = 5 }, now).closeOnHit == true)
	check(migrator:Migrate({ schemaVersion = 4, level = 5 }, now).closeOnHit == true)
	check(migrator:Migrate({ schemaVersion = 4, closeOnHit = "false" }, now).closeOnHit == true)
	check(migrator:Migrate({ schemaVersion = 4, closeOnHit = 0 }, now).closeOnHit == true)
	check(migrator:Migrate({ schemaVersion = 4, closeOnHit = {} }, now).closeOnHit == true)
	check(migrator:Migrate({ schemaVersion = 4, closeOnHit = false }, now).closeOnHit == false)
	check(migrator:Migrate({ schemaVersion = 4, closeOnHit = true }, now).closeOnHit == true)

	-- NaN / ±inf ต้องไม่หลุดเข้า level/exp/skillPointsSpent/gold/travelerCoins/karma/stats
	local nan = 0 / 0
	result = migrator:Migrate({
		level = nan,
		exp = nan,
		skillPointsSpent = nan,
		gold = nan,
		travelerCoins = nan,
		karma = nan,
		stats = { health = nan, breath = nan, strength = nan },
	}, now)
	check(
		result.level == 1
			and result.exp == 0
			and result.skillPointsSpent == 0
			and result.gold == 0
			and result.travelerCoins == 0
			and result.karma == 0
	)
	check(result.stats.health == 1 and result.stats.breath == 1 and result.stats.strength == 1)

	result = migrator:Migrate({
		level = math.huge,
		exp = math.huge,
		skillPointsSpent = -5,
		gold = -math.huge,
		travelerCoins = -math.huge,
		karma = math.huge,
		stats = { health = math.huge, breath = -math.huge, strength = "bad" },
	}, now)
	-- ±inf ถือเป็นข้อมูลเสีย → ใช้ค่า default (level = 1) ไม่ใช่ clamp เป็นค่าสูงสุด
	check(
		result.level == 1
			and result.exp == 0
			and result.skillPointsSpent == 0
			and result.gold == 0
			and result.travelerCoins == 0
			and result.karma == 0
	)
	check(result.stats.health == 1 and result.stats.breath == 1 and result.stats.strength == 1)

	-- ค่าปกติต้องคงเดิม (ปัดเศษ integer fields ตามเดิม)
	result = migrator:Migrate({
		level = 25,
		exp = 100,
		gold = 500,
		karma = -7,
		stats = { health = 10, breath = 20, strength = 30 },
		inventory = { { uid = "a" } },
	}, now)
	check(result.level == 25 and result.exp == 100 and result.gold == 500 and result.karma == -7)
	check(result.stats.health == 10 and result.stats.breath == 20 and result.stats.strength == 30)
	check(#result.inventory == 1)

	-- นอกช่วง / ทศนิยม → floor + clamp
	result = migrator:Migrate({
		level = 999.9,
		exp = -50,
		gold = -5,
		stats = { health = 999, breath = 0, strength = 12.8 },
	}, now)
	check(result.level == 70 and result.exp == 0 and result.gold == 0)
	check(result.stats.health == 50 and result.stats.breath == 1 and result.stats.strength == 12)

	result = migrator:Migrate({ level = -5, exp = 12.9, gold = 99.7, travelerCoins = 42.9 }, now)
	check(result.level == 1 and result.exp == 12 and result.gold == 99 and result.travelerCoins == 42)
	result = migrator:Migrate({ travelerCoins = -10 }, now)
	check(result.travelerCoins == 0)

	-- ชนิดผิด → ค่า default / {}
	result = migrator:Migrate({
		level = "high",
		exp = {},
		gold = true,
		travelerCoins = "free",
		stats = "broken",
		inventory = "broken",
		equipped = "broken",
		storage = 5,
	}, now)
	check(result.level == 1 and result.exp == 0 and result.gold == 0 and result.travelerCoins == 0)
	check(result.stats.health == 1 and result.stats.breath == 1 and result.stats.strength == 1)
	check(type(result.inventory) == "table" and type(result.storage) == "table")

	check(result.equipped._invalid == "broken")
	-- schemaVersion เก่า/เสีย → migrate ขึ้นมาเป็น schemaVersion ปัจจุบัน
	result = migrator:Migrate({ schemaVersion = 2, level = 8, gold = 250 }, now)
	check(result.schemaVersion == 4 and result.level == 8 and result.gold == 250 and result.travelerCoins == 0)
	result = migrator:Migrate({ schemaVersion = nan, level = 3 }, now)
	check(
		result.schemaVersion == 4 and result.level == 3 and result.skillPointsSpent == 0 and result.travelerCoins == 0
	)
	result = migrator:Migrate({ schemaVersion = 0, level = 3, skillPointsSpent = 4.9 }, now)
	check(
		result.schemaVersion == 4 and result.level == 3 and result.skillPointsSpent == 4 and result.travelerCoins == 0
	)

	-- createdAt เดิมต้องไม่ถูกเขียนทับ
	result = migrator:Migrate({ createdAt = 111 }, now)
	check(result.createdAt == 111 and result.lastSeenAt == now)

	-- future schemaVersion → error
	check(not pcall(function()
		migrator:Migrate({ schemaVersion = 5 }, now)
	end))
	check(not pcall(function()
		migrator:Migrate("not a table", now)
	end))

	-- idempotent: รันซ้ำได้ผลเท่าเดิม
	local once = migrator:Migrate({ level = 30, exp = 50, gold = 75, stats = { health = 5 } }, now)
	local twice = migrator:Migrate(once, now)
	check(twice.level == 30 and twice.exp == 50 and twice.gold == 75 and twice.stats.health == 5)

	-- migration chain: เรียกตามลำดับ version และไม่เรียกซ้ำถ้า schema ปัจจุบันแล้ว
	local calls = { 0, 0 }
	local fakePlayerData = {
		SCHEMA_VERSION = 3,
		CreateDefault = function(t: number)
			return {
				schemaVersion = 3,
				createdAt = t,
				lastSeenAt = t,
				level = 1,
				exp = 0,
				stats = { health = 1, breath = 1, strength = 1 },
				karma = 0,
				gold = 0,
				inventory = {},
				storage = {},
				family = {},
				enchant = {},
				pets = {},
				fairy = {},
			}
		end,
	}
	local chainMigrator = ProfileMigrateModule.new(Balance, fakePlayerData, {
		[1] = function(data: any)
			calls[1] += 1
			data.gold = (data.gold or 0) + 100
			data.legacyField = nil
			return data
		end,
		[2] = function(data: any)
			calls[2] += 1
			data.level = 5
			return data
		end,
	})
	result = chainMigrator:Migrate({ schemaVersion = 1, gold = 0 }, now)
	check(result.schemaVersion == 3 and result.gold == 100 and result.level == 5)
	check(calls[1] == 1 and calls[2] == 1)
	result = chainMigrator:Migrate(result, now)
	check(result.schemaVersion == 3 and result.gold == 100 and calls[1] == 1 and calls[2] == 1)
end

return suite
