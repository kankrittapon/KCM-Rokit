--!strict
--[[
	PlayerData — schema ของข้อมูลผู้เล่น (docs/INTERFACES.md §4)

	แก้ schema ต้อง bump SCHEMA_VERSION + เพิ่ม migration ใน DataService ใน commit เดียวกัน
]]

export type SecondaryStats = {
	health: number,
	breath: number,
	strength: number,
}

export type ItemEntry = { uid: string, itemId: string, count: number }

export type PlayerData = {
	schemaVersion: number,
	createdAt: number,
	lastSeenAt: number,
	level: number,
	exp: number,
	skillPointsSpent: number,
	stats: SecondaryStats,
	karma: number,
	gold: number,
	travelerCoins: number,
	closeOnHit: boolean,
	inventory: { any },
	equipped: { [string]: ItemEntry },
	storage: { any },
	family: { any },
	enchant: { any },
	pets: { any },
	fairy: { any },
}

local PlayerData = {}

PlayerData.SCHEMA_VERSION = 4

function PlayerData.CreateDefault(now: number): PlayerData
	return {
		schemaVersion = PlayerData.SCHEMA_VERSION,
		createdAt = now,
		lastSeenAt = now,
		level = 1,
		exp = 0,
		skillPointsSpent = 0,
		stats = {
			health = 1,
			breath = 1,
			strength = 1,
		},
		karma = 0,
		gold = 0,
		travelerCoins = 0,
		closeOnHit = true,
		inventory = {},
		equipped = {},
		storage = {},
		family = {},
		enchant = {},
		pets = {},
		fairy = {},
	}
end

return PlayerData
