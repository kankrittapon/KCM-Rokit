--!strict
--[[
	DataService — โหลด/บันทึก PlayerData พร้อม session lock (docs/INTERFACES.md §4, AGENT §6)

	- ทุก Service อื่นห้ามแตะ DataStore ตรง ๆ — ต้องผ่าน DataService เท่านั้น
	- Session lock ใช้ UpdateAsync แบบ token + TTL กันการโหลดซ้ำซ้อนข้ามเซิร์ฟเวอร์
	- มี backup 1 ชุดใน record เดียวกัน + retry ตอน save
	- Studio ใช้ in-memory profile เป็นค่าเริ่มต้น (ตั้ง USE_DATASTORE_IN_STUDIO = true เพื่อทดสอบ DataStore)
	- Migration: เพิ่มฟังก์ชันใน MIGRATIONS[oldVersion] และ bump PlayerData.SCHEMA_VERSION
]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Core = script.Parent.Parent:WaitForChild("Core")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Logger = require(Core:WaitForChild("Logger") :: ModuleScript)
local Scheduler = require(Core:WaitForChild("Scheduler") :: ModuleScript)
local Balance = require(Shared:WaitForChild("Config"):WaitForChild("Balance") :: ModuleScript)
local PlayerData = require(Shared:WaitForChild("Types"):WaitForChild("PlayerData") :: ModuleScript)
local ProfileMigrateModule = require(Shared:WaitForChild("Util"):WaitForChild("ProfileMigrate") :: ModuleScript)

local log = Logger.scope("DataService")

-- Runtime configuration (ไม่ใช่ค่า balance)
local USE_DATASTORE_IN_STUDIO = false
local DATASTORE_NAME = "PlayerProfiles"
local STORE_KEY_PREFIX = "Player_"
local LOCK_TTL_SECONDS = 90 -- ต้องมากกว่า AUTOSAVE_INTERVAL_SECONDS เพื่อไม่ให้ lock หมดอายุระหว่างเซสชัน
local LOCK_RETRY_INTERVAL_SECONDS = 1.5
local LOCK_ACQUIRE_TIMEOUT_SECONDS = 15
local AUTOSAVE_INTERVAL_SECONDS = 60
local SAVE_RETRIES = 3
local SAVE_RETRY_DELAY_SECONDS = 1
local BIND_TO_CLOSE_TIMEOUT_SECONDS = 25

type Session = {
	userId: number,
	token: string,
	data: PlayerData.PlayerData,
	dirty: boolean,
	releasing: boolean, -- ผู้เล่นออกแล้ว: เขียนครั้งถัดไปต้องปล่อย lock
	writing: boolean, -- กำลังเขียนอยู่ — กันเขียนซ้อนกันสองทาง
}

-- Migration idempotent: key = schemaVersion เดิม -> คืนข้อมูลเวอร์ชันใหม่
local MIGRATIONS: { [number]: (any) -> any } = {
	[1] = function(data: any): any
		if data.skillPointsSpent == nil then
			data.skillPointsSpent = 0
		end
		return data
	end,
	[2] = function(data: any): any
		if data.travelerCoins == nil then
			data.travelerCoins = 0
		end
		return data
	end,
	[3] = function(data: any): any
		if data.equipped == nil then
			data.equipped = {}
		end
		return data
	end,
}
local profileMigrator = ProfileMigrateModule.new(Balance, PlayerData, MIGRATIONS)

local DataService = {
	Name = "DataService",
}

local sessions: { [number]: Session } = {}
local store: any = nil
local useDataStore = false
local cancelAutosave: (() -> ())? = nil
local autosaving = false
local closeBound = false

function DataService:Init()
	useDataStore = (not RunService:IsStudio()) or USE_DATASTORE_IN_STUDIO

	if useDataStore then
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(DATASTORE_NAME)
		end)
		if not ok then
			error("DataService: cannot get DataStore '" .. DATASTORE_NAME .. "': " .. tostring(result))
		end
		store = result
		log.info("DataStore enabled", { store = DATASTORE_NAME })
	else
		log.info("Studio mode: using in-memory profiles (set USE_DATASTORE_IN_STUDIO = true to test DataStore)")
	end
end

function DataService:Start()
	if not closeBound then
		closeBound = true
		game:BindToClose(function()
			if not useDataStore then
				return
			end

			local finished = false
			task.spawn(function()
				self:SaveAll(true)
				finished = true
			end)

			-- รอทั้ง SaveAll และ ReleaseProfile ที่ PlayerRemoving เรียกค้างอยู่
			local deadline = os.clock() + BIND_TO_CLOSE_TIMEOUT_SECONDS
			while (not finished or next(sessions) ~= nil) and os.clock() < deadline do
				task.wait(0.1)
			end
		end)
	end

	cancelAutosave = Scheduler.every(AUTOSAVE_INTERVAL_SECONDS, function()
		if autosaving or not useDataStore then
			return
		end

		autosaving = true
		task.spawn(function()
			local ok, err = pcall(function()
				self:SaveAll(false)
			end)
			if not ok then
				log.error("autosave failed", { err = tostring(err) })
			end
			autosaving = false
		end)
	end)
end

function DataService:Stop()
	if cancelAutosave ~= nil then
		cancelAutosave()
		cancelAutosave = nil
	end

	if useDataStore then
		self:SaveAll(true)
	end
end

-- ตรรกะ migration/sanitize อยู่ใน Shared/Util/ProfileMigrate (pure — มี unit test ด้วย Lune)
function DataService:_migrate(raw: any): PlayerData.PlayerData
	return profileMigrator:Migrate(raw, os.time())
end

function DataService:_acquireLock(userId: number, token: string): any?
	local key = STORE_KEY_PREFIX .. tostring(userId)
	local deadline = os.time() + LOCK_ACQUIRE_TIMEOUT_SECONDS
	local lastError: string? = nil

	while os.time() < deadline do
		local ok, result = pcall(function()
			return store:UpdateAsync(key, function(old: any)
				local now = os.time()
				if
					type(old) == "table"
					and type(old.lock) == "table"
					and old.lock.token ~= token
					and old.lock.expiresAt > now
				then
					return nil -- มีเซสชันอื่นถือ lock อยู่
				end

				local updated = if type(old) == "table" then old else {}
				updated.lock = {
					token = token,
					expiresAt = now + LOCK_TTL_SECONDS,
				}
				return updated
			end)
		end)

		if ok and type(result) == "table" then
			return result
		end

		if not ok then
			lastError = tostring(result)
			log.warn("acquire lock failed", { userId = userId, err = lastError })
		end
		task.wait(LOCK_RETRY_INTERVAL_SECONDS)
	end

	log.warn("could not acquire session lock", { userId = userId, err = lastError })
	return nil
end

function DataService:_writeSession(session: Session, releaseLock: boolean): boolean
	local key = STORE_KEY_PREFIX .. tostring(session.userId)
	local lastError: string? = nil

	for attempt = 1, SAVE_RETRIES do
		session.data.lastSeenAt = os.time()

		local ok, result = pcall(function()
			return store:UpdateAsync(key, function(old: any)
				local now = os.time()

				-- ไม่มี lock หรือ lock ถูกเซสชันอื่นยึดไปแล้ว → ยกเลิกการเขียน
				if type(old) ~= "table" or type(old.lock) ~= "table" or old.lock.token ~= session.token then
					return nil
				end

				local updated = old
				if old.data ~= nil then
					updated.backup = old.data
				end
				updated.data = session.data
				if releaseLock then
					updated.lock = nil
				else
					updated.lock = {
						token = session.token,
						expiresAt = now + LOCK_TTL_SECONDS,
					}
				end
				return updated
			end)
		end)

		if ok and type(result) == "table" then
			session.dirty = false
			return true
		end

		lastError = if ok then "session lock lost or write cancelled" else tostring(result)
		log.warn("save attempt failed", { userId = session.userId, attempt = attempt, err = lastError })

		if attempt < SAVE_RETRIES then
			task.wait(SAVE_RETRY_DELAY_SECONDS * attempt)
		end
	end

	log.error("save failed after retries", { userId = session.userId, err = lastError })
	return false
end

function DataService:LoadProfile(player: Player): PlayerData.PlayerData?
	local userId = player.UserId
	local existing = sessions[userId]
	if existing ~= nil then
		-- รอ write ที่ค้างอยู่ (เช่น กำลังปล่อย lock) ให้จบก่อน ไม่งั้น write นั้นอาจลบ session ทิ้งหลังผู้เล่นกลับมาแล้ว
		while existing.writing do
			task.wait()
		end
		existing = sessions[userId]
		if existing ~= nil then
			-- ผู้เล่น rejoin เซิร์ฟเวอร์เดิมหลังปล่อย lock ล้มเหลว: ต้องยกเลิกสถานะ releasing ไม่ให้ autosave ลบ session ทิ้ง
			existing.releasing = false
			return existing.data
		end
		-- session ถูกลบไปแล้ว (ปล่อย lock สำเร็จระหว่างรอ) → โหลดใหม่ตามปกติพร้อมขอ lock ใหม่
	end

	local now = os.time()

	if not useDataStore then
		local data = PlayerData.CreateDefault(now)
		sessions[userId] = {
			userId = userId,
			token = "",
			data = data,
			dirty = false,
			releasing = false,
			writing = false,
		}
		return data
	end

	local token = HttpService:GenerateGUID(false)
	local record = self:_acquireLock(userId, token)
	if record == nil then
		return nil
	end

	local data: PlayerData.PlayerData
	if type(record.data) == "table" then
		local ok, migrated = pcall(function()
			return self:_migrate(record.data)
		end)
		if not ok then
			log.error("migrate profile failed", { userId = userId, err = tostring(migrated) })
			return nil
		end
		data = migrated
	else
		data = PlayerData.CreateDefault(now)
	end

	sessions[userId] = {
		userId = userId,
		token = token,
		data = data,
		dirty = type(record.data) ~= "table",
		releasing = false,
		writing = false,
	}

	return data
end

function DataService:GetProfile(player: Player): PlayerData.PlayerData?
	local session = sessions[player.UserId]
	if session == nil then
		return nil
	end
	return session.data
end

function DataService:MarkDirty(player: Player)
	local session = sessions[player.UserId]
	if session ~= nil then
		session.dirty = true
	end
end

-- เขียน session หนึ่งครั้ง (กันเขียนซ้อน) — ถ้าปล่อย lock สำเร็จจะลบ session ออก
function DataService:_flush(session: Session): boolean
	-- รอ autosave/การเขียนเดิมจบก่อน ไม่คืน false ทันที ไม่งั้นผู้เล่นออกระหว่าง autosave จะไม่ได้ปล่อย lock
	while session.writing do
		task.wait()
	end

	-- session อาจถูกลบไปแล้วระหว่างรอ (เช่น release สำเร็จ) — ไม่ต้องเขียนซ้ำ
	if sessions[session.userId] ~= session then
		return true
	end

	session.writing = true
	local release = session.releasing
	local ok = self:_writeSession(session, release)
	session.writing = false

	if ok and release and sessions[session.userId] == session then
		sessions[session.userId] = nil
	end
	return ok
end

function DataService:ReleaseProfile(player: Player): boolean
	local userId = player.UserId
	local session = sessions[userId]
	if session == nil then
		return false
	end

	if not useDataStore then
		sessions[userId] = nil
		return true
	end

	-- ถ้าเขียนไม่สำเร็จ session ยังอยู่ และ autosave จะลองปล่อย lock ใหม่ (ไม่ต่ออายุ lock)
	session.releasing = true
	local ok = self:_flush(session)
	if not ok then
		log.warn("release save failed; autosave will retry release", { userId = userId })
	end
	return ok
end

-- เขียนทุก session พร้อมกัน — autosave เขียนทุกตัวเพื่อต่ออายุ lock แม้ข้อมูลไม่เปลี่ยน
function DataService:SaveAll(releaseLocks: boolean?)
	if not useDataStore then
		if releaseLocks == true then
			sessions = {}
		end
		return
	end

	local snapshot: { Session } = {}
	for _, session in pairs(sessions) do
		if releaseLocks == true then
			session.releasing = true
		end
		table.insert(snapshot, session)
	end

	local pending = #snapshot
	for _, session in snapshot do
		task.spawn(function()
			local ok, err = pcall(function()
				self:_flush(session)
			end)
			if not ok then
				log.error("save crashed", { userId = session.userId, err = tostring(err) })
			end
			pending -= 1
		end)
	end

	while pending > 0 do
		task.wait()
	end
end

return DataService
