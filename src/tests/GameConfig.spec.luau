--!strict
local loadConfig = require("./loadConfig")
local Config = table.clone(require("../shared/Config/GameConfig")) :: { [string]: any }
local Fixture = require("./GameConfigFixture") :: { [string]: any }

local function check(path: string, value: any, valid: boolean, expected: string)
	assert(valid, ("GameConfig.%s = %s ต้องเป็น%s"):format(path, tostring(value), expected))
end

local function validateNumbers(group: any, fixture: any, path: string)
	for key, value in group do
		local name = path .. key
		assert(fixture[key] ~= nil, "GameConfigFixture ขาดคีย์ " .. name)
		check(
			name,
			value,
			type(value) == type(fixture[key]),
			if type(fixture[key]) == "table" then "ตาราง" else "ตัวเลข"
		)
		if type(value) == "table" then
			validateNumbers(value, fixture[key], name .. ".")
		else
			check(
				name,
				value,
				type(value) == "number" and math.abs(value) < math.huge,
				"ตัวเลขที่มีค่าจำกัด"
			)
			if key == "BASE_KARMA" then
				check(name, value, value % 1 == 0, "จำนวนเต็ม")
			else
				check(name, value, value >= 0, "เลขตั้งแต่ 0 ขึ้นไป")
			end
		end
	end
	for key in fixture do
		assert(group[key] ~= nil, "GameConfig ขาดคีย์ " .. path .. key)
	end
end

local function positiveInt(name: string, value: number)
	check(name, value, type(value) == "number" and value > 0 and value % 1 == 0, "จำนวนเต็มบวก")
end

local function validate()
	validateNumbers(Config, Fixture, "")
	local movement, stamina = Config.Movement, Config.Stamina
	for _, path in
		{
			"RESPAWN_AUTO_TIMEOUT",
			"EXP_MONSTER_EXPONENT",
			"Combat.CRIT_SCORE_DIVISOR",
			"Movement.DODGE_DURATION",
			"Movement.DODGE_DISTANCE",
			"Movement.WALK_SPEED",
			"Movement.SPRINT_SPEED",
			"Movement.CROUCH_SPEED",
			"Character.BASIC_ATTACK_RANGE",
			"Character.BASIC_ATTACK_COOLDOWN",
			"Monster.MOVE_SPEED",
			"Monster.LEASH_RANGE",
			"Support.buffRadius",
			"Support.buffDuration",
			"Support.buffCooldown",
		}
	do
		local group, key = path:match("^(%w+)%.(.+)$")
		local value = if group and key then Config[group][key] else Config[path]
		check(path, value, type(value) == "number" and value > 0, "เลขมากกว่า 0")
	end
	for key, value in Config.Primary do
		if key:match("_BASE$") then
			check("Primary." .. key, value, value >= 1, "เลขตั้งแต่ 1")
		end
	end
	check(
		"MonsterStats.HP_BASE",
		Config.MonsterStats.HP_BASE,
		Config.MonsterStats.HP_BASE >= 1,
		"เลขตั้งแต่ 1"
	)
	check(
		"MAX_LEVEL",
		Config.MAX_LEVEL,
		Config.MAX_LEVEL >= Config.FIRST_CITY_MAX_LEVEL,
		"ค่าไม่น้อยกว่า FIRST_CITY_MAX_LEVEL"
	)
	check(
		"Secondary.MAX_LEVEL",
		Config.Secondary.MAX_LEVEL,
		Config.Secondary.MAX_LEVEL >= Config.Secondary.BASE,
		"ค่าไม่น้อยกว่า BASE"
	)
	check(
		"Movement.MOVE_SPEED_MAX",
		movement.MOVE_SPEED_MAX,
		movement.MOVE_SPEED_MAX >= movement.MOVE_SPEED_MIN,
		"ค่าไม่น้อยกว่า MOVE_SPEED_MIN"
	)
	check(
		"Stamina.ATTACK_WINDOW_SECONDS",
		stamina.ATTACK_WINDOW_SECONDS,
		stamina.ATTACK_WINDOW_SECONDS > Config.Character.BASIC_ATTACK_COOLDOWN,
		"ค่าที่มากกว่าคูลดาวน์ตีปกติ"
	)
	check(
		"Stamina.COST_MOBILITY_SKILL_MAX",
		stamina.COST_MOBILITY_SKILL_MAX,
		stamina.COST_MOBILITY_SKILL_MAX >= stamina.COST_MOBILITY_SKILL_MIN,
		"ค่าไม่น้อยกว่า COST_MOBILITY_SKILL_MIN"
	)
	for _, key in
		{
			"REVIVE_ITEM_COUNT",
			"CHARACTER_INVENTORY_SLOTS",
			"FAMILY_INVENTORY_SLOTS",
			"MAX_LEVEL",
			"FIRST_CITY_MAX_LEVEL",
			"KILLS_PER_LEVEL",
			"EXP_MONSTER_COEFFICIENT",
		}
	do
		positiveInt(key, Config[key])
	end
	positiveInt("Secondary.BASE", Config.Secondary.BASE)
	positiveInt("Secondary.MAX_LEVEL", Config.Secondary.MAX_LEVEL)
	positiveInt("Monster.MAX_MONSTERS_PER_SERVER", Config.Monster.MAX_MONSTERS_PER_SERVER)
	positiveInt("MiniBoss.maxPerZone", Config.MiniBoss.maxPerZone)
	local points = Config.Character.SKILL_POINTS_PER_LEVEL
	check(
		"Character.SKILL_POINTS_PER_LEVEL",
		points,
		points % 1 == 0,
		"จำนวนเต็มตั้งแต่ 0"
	)
	for _, name in { "Melee", "Ranged", "Support", "MiniBoss" } do
		local monster = Config[name]
		for _, key in { "hpMul", "attackRange", "attackCooldown", "respawnSeconds" } do
			check(name .. "." .. key, monster[key], monster[key] > 0, "เลขมากกว่า 0")
		end
		positiveInt(name .. ".packMin", monster.packMin)
		positiveInt(name .. ".packMax", monster.packMax)
		check(
			name .. ".packMax",
			monster.packMax,
			monster.packMax >= monster.packMin,
			"ค่าไม่น้อยกว่า packMin"
		)
	end
	local combat = Config.Combat
	check(
		"Ranged.preferredMinRange",
		Config.Ranged.preferredMinRange,
		Config.Ranged.preferredMinRange <= Config.Ranged.attackRange,
		"ระยะไม่เกิน attackRange"
	)
	check(
		"Combat.HIT_CHANCE_MAX",
		combat.HIT_CHANCE_MAX,
		combat.HIT_CHANCE_MAX >= combat.HIT_CHANCE_MIN,
		"ค่าไม่น้อยกว่า HIT_CHANCE_MIN"
	)
	for _, key in { "TARGET_DP_MITIGATION", "DAMAGE_CAP_EXCESS_FACTOR" } do
		check("Combat." .. key, combat[key], combat[key] <= 1, "สัดส่วน 0–1")
	end
	for _, key in { "CRIT_RATE_CAP", "HIT_CHANCE_BASE", "HIT_CHANCE_MIN", "HIT_CHANCE_MAX" } do
		check("Combat." .. key, combat[key], combat[key] <= 100, "เปอร์เซ็นต์ 0–100")
	end
	local percent = Config.DEATH_EXP_LOSS_PERCENT
	check("DEATH_EXP_LOSS_PERCENT", percent, percent <= 100, "เปอร์เซ็นต์ 0–100")
	local threshold = Config.Stamina.EXHAUSTED_RECOVERY_THRESHOLD_PCT
	check(
		"Stamina.EXHAUSTED_RECOVERY_THRESHOLD_PCT",
		threshold,
		threshold < 100,
		"เปอร์เซ็นต์ตั้งแต่ 0 ถึงต่ำกว่า 100"
	)
	for _, group in { "NormalDrop", "BossDrop" } do
		for id, chance in Config[group] do
			check(group .. "." .. id, chance, chance <= 1, "โอกาส 0–1")
		end
	end
	local Items = loadConfig("Items", Config)()
	for id, item in Items.DEFINITIONS do
		check(
			"Weight." .. id,
			item.weight,
			item.weight ~= nil and item.weight == Config.Weight[id],
			"น้ำหนักจากไฟล์กลาง"
		)
	end
end

local function testPenalty()
	-- โหลด Balance ใหม่ด้วยสำเนา GameConfig เพื่อทดสอบเหมือนเริ่มเกมหลังแก้ไฟล์
	local Balance = require("../shared/Config/Balance")
	local PlayerData = require("../shared/Types/PlayerData")
	local Stats = require("./StatsService.spec")
	local config = table.clone(Fixture)
	local chunk = loadConfig("Balance", config)

	local service = Stats.loadHarness().service
	local player = { UserId = 1, CharacterAdded = Stats.makeSignal() }
	local profile = PlayerData.CreateDefault(0)
	service:AttachPlayer(player, profile)
	local original = Balance.DEATH_EXP_LOSS_RATE
	for percent = 0, 100 do
		config.DEATH_EXP_LOSS_PERCENT = percent
		Balance.DEATH_EXP_LOSS_RATE = chunk().DEATH_EXP_LOSS_RATE
		for level = 1, Balance.MAX_LEVEL - 1 do
			local needed = Balance.expToNext(level)
			profile.level, profile.exp = level, needed - 1
			local expected = math.min(profile.exp, math.floor(needed * percent / 100))
			local lost = service:ApplyDeathPenalty(player)
			assert(
				lost == expected and profile.exp == needed - 1 - expected,
				("DEATH_EXP_LOSS_PERCENT = %d เลเวล %d ควรเสีย %d แต่เสีย %d"):format(
					percent,
					level,
					expected,
					lost
				)
			)
		end
	end
	Balance.DEATH_EXP_LOSS_RATE = original
	service:Stop()
end

return { validate = validate, run = testPenalty, real = Config }
