# INTERFACES.md — สัญญาอินเทอร์เฟซกลาง (Interface Contract)

> ไฟล์นี้คือ **สัญญาที่ทุก Agent ต้องถือปฏิบัติ** ตามกฎ *Do Not Break Interfaces* ใน `AGENT.md §11`
> การเปลี่ยนชื่อฟังก์ชัน, พารามิเตอร์, payload หรือ schema ในไฟล์นี้ **ต้องอัปเดตไฟล์นี้ใน commit เดียวกันเสมอ**

**สถานะของเอกสาร:** v0.7 (Core Services + Remote/Controller layer: DataService, StatsService, PlayerService, CombatService, RemoteService, controllers ใน `src/client/Controllers/`)
**อัปเดตล่าสุด:** 2026-12-23

---

## 1. Service Contract (ฝั่ง Server)

ทุก Service อยู่ที่ `src/server/Services/<ชื่อ>Service.luau` และต้องมีรูปร่างตามนี้:

```lua
--!strict
local MyService = {
	Name = "MyService",
}

function MyService:Init(ctx: any)
	-- เรียกครั้งเดียวตอน boot — ยังไม่ควรเริ่มงานที่ต้องรอผู้เล่น
end

function MyService:Start(self: any)
	-- เรียกหลัง Init ทุกตัวเสร็จ — เริ่ม connect event / เริ่ม scheduler
end

function MyService:Stop(self: any)?
	-- (optional) ใช้ตอน shutdown / teardown ในเทสต์
end

return MyService
```

**กฎที่เกี่ยวข้อง**

| ข้อ | กฎ |
|---|---|
| S1 | `Name` ต้องตรงกับชื่อไฟล์ (ไม่มี `.luau`) และไม่ซ้ำกัน |
| S2 | ห้าม Service เรียก `require` Service อื่นตอน top-level — ให้เรียกผ่าน `ServiceRegistry.get("ชื่อ")` ตอน `Init`/`Start` เท่านั้น (กัน circular dependency) |
| S3 | ลำดับ boot: `register` ทั้งหมด → `Init` ทุกตัว (ตามลำดับ register) → `startAll` |
| S4 | Service ห้ามแตะ `DataStore` ตรง ๆ — ต้องผ่าน `DataService` |
| S5 | Service ห้ามเรียก `print`/`warn` ตรง ๆ — ต้องผ่าน `Logger.scope("ชื่อ")` |
| S6 | Service ที่ทำงานเป็นคาบเวลาต้องใช้ `Scheduler.every(interval, callback)` เท่านั้น ห้ามสร้าง `RunService.Heartbeat` ของตัวเอง |

### 1.1 Core API (มีโค้ดอยู่แล้วใน `src/server/Core/`)

```lua
-- ServiceRegistry
ServiceRegistry.register(service: any)   -- ลงทะเบียน (ต้องมี .Name)
ServiceRegistry.get(name: string): any   -- ดึง service (assert ถ้าไม่มี)
ServiceRegistry.initAll()                -- เรียก Init ทุกตัวตามลำดับ register
ServiceRegistry.startAll()               -- เรียก Start ทุกตัวตามลำดับ register
ServiceRegistry.stopAll()                -- เรียก Stop ทุกตัวย้อนลำดับ (teardown)

-- Scheduler (Heartbeat เดียวของทั้ง Server)
local cancel = Scheduler.every(interval: number, callback: (dt: number) -> ()) -- dt = เวลาจริงตั้งแต่รอบก่อน
cancel()                                 -- ยกเลิก task
Scheduler.start()                        -- เริ่ม Heartbeat เดียว (เรียกครั้งเดียวจาก bootstrap)
Scheduler.stop()                         -- หยุดและ disconnect

-- Logger
local log = Logger.scope("DataService")
log.info("message", { playerId = 123 })  -- fields เป็น optional table
log.warn("message", fields?)
log.error("message", fields?)
```

### 1.2 Service — สถานะมีโค้ดแล้ว (ห้ามสร้างชื่ออื่นซ้ำ)

| Service | หน้าที่หลัก | อ้างอิง | สถานะ |
|---|---|---|---|
| `DataService` | Profile persistence, session lock, schema migration | AGENT §6 | ✅ implemented (core v1 — session-locked DataStore, Studio = in-memory) |
| `PlayerService` | join/leave, lifecycle ของตัวละคร | AGENT §6 | ✅ implemented |
| `StatsService` | Primary stats (HP/MP/Stamina base + growth), Secondary stats (Health/Breath/Strength), Stamina regen/cost, การเพิ่ม EXP/เลเวล | AGENT §2.2 · BALANCE §2.1 | ✅ implemented |
| `CombatService` | Base Damage, Crit, Hit Chance, Damage Cap (ZoneCap), Gear Score | Structure §2–§3 · BALANCE §2.2 | ✅ implemented |
| `MonsterService` | Spawn มอนสเตอร์ 4 archetype (Melee/Ranged/Support/MiniBoss) เป็นฝูง, AI state machine, Support buff, BasicAttack handler, ให้ EXP + เรียก `LootService` | Structure §2–§3 · BALANCE §3 | ✅ implemented (foundation v1) |
| `RemoteService` | รับ intent จาก Client (Movement, Combat, Respawn, Inventory, Equipment) + ส่ง `Stats:Snapshot`, `Inventory:Snapshot`, `Loot:Notice` | INTERFACES §3.4 · AGENT §5, §8 | ✅ implemented |
| `EconomyService` | บันทึกธุรกรรมไอเทมแบบ append-only (GUID, type, actorId, itemId, itemUid, amount, ts) — ยังไม่ทำเงิน/ตลาด | AGENT §7 · INTERFACES §5 | ✅ implemented (item ledger v1) |
| `InventoryService` | กระเป๋าส่วนตัว ตีบวก และแฟมิลี่ · รับของ ย้าย ทิ้ง แบ่งกอง จัดเรียง และสวมใส่ | Structure §5 · BALANCE §6 | ✅ implemented |
| `LootService` | สุ่มไอเทมดรอปจากมอนสเตอร์ผ่าน `LootTable` แล้วเพิ่มเข้ากระเป๋าผู้ตีครั้งสุดท้าย + ส่ง `Loot:Notice` | Structure §2 · BALANCE §4 | ✅ implemented (monster loot v1) |
| `RespawnService` | ปิด `CharacterAutoLoads`, เกิดเริ่มต้นที่หมู่บ้าน, เลือกจุดเกิดใหม่ 3 แบบ (จุดที่ตาย/เขตปลอดภัยใกล้สุด/หมู่บ้านใกล้สุด), ช่วงไม่โดนดาเมจหลังเกิด | Structure §1 · BALANCE §1.3 | ✅ implemented (respawn & safe nodes v1) |
| `MarketplaceService` | ตลาดกลาง + escrow | AGENT §7 | planned |
| `GuildService` | กิลด์, ยศ, สิทธิ์, faction | Structure §4 | planned |
| `ChannelService` | 10 channel, safe transition | AGENT §2.3 | planned |
| `StateSyncService` | ซิงก์สถานะข้าม server ผ่าน MessagingService | AGENT §6 | planned |
| `SpawnService` | flock spawn, respawn, mini-boss | Structure §2 | planned |
| `EnchantService` | กระเป๋าตีบวก + อัตราการตีบวก | AGENT §2.4 | planned |
| `PetService` | 3 pets, Tier 1–4, บทบาท 3 แบบ | AGENT §2.5 | planned |
| `FairyService` | 1 fairy, สกิลระดับ 1–5 | AGENT §2.5 | planned |
| `AutoPotionService` | ตั้งค่า % HP/MP กดยาอัตโนมัติ | AGENT §2.5 | planned |
| `EventService` | อีเวนต์รายวัน/รายสัปดาห์ + ตารางบอส | Structure §4 | planned |
| `AntiCheatService` | validation กลาง, rate limit registry | AGENT §8 | planned |
| `AdminService` | admin tools (ทุก action ต้องถูก log) | Structure §4 | planned |

### 1.3 API ของ Core Services ที่มีโค้ดแล้ว

> ทุกเมธอดเรียกผ่าน `ServiceRegistry.get("<ชื่อ>")` — Service อื่นห้าม `require` Service ตรง ๆ ตอน top-level

**DataService** (`src/server/Services/DataService.luau`)

```lua
DataService:LoadProfile(player: Player): PlayerData?        -- nil = โหลดไม่ได้ (lock timeout/ข้อมูลเสีย) → PlayerService kick
DataService:GetProfile(player: Player): PlayerData?
DataService:MarkDirty(player: Player)
DataService:ReleaseProfile(player: Player): boolean         -- save รอบสุดท้าย + ปล่อย lock
DataService:SaveAll(releaseLocks: boolean?)                 -- autosave ใช้ false; shutdown/BindToClose ใช้ true
```

- Session lock: `UpdateAsync` + token + TTL 90 วิ · autosave ทุก 60 วิ · retry 3 ครั้ง · เก็บ backup 1 ชุดใน record เดียวกัน
- `_flush` รอ write เดิมจบก่อน (`while session.writing do task.wait() end`) — ผู้เล่นออกระหว่าง autosave จะได้ปล่อย lock ทันที ไม่ค้าง 60 วิ · ถ้า session ถูกลบไปแล้วระหว่างรอ (release สำเร็จ) จะหยุดทันที ไม่เขียนซ้ำ/ไม่ log error ปลอม
- `LoadProfile` ที่เจอ session เดิมจะรอ write ที่ค้างอยู่ให้จบก่อน แล้วอ่าน `sessions[userId]` ใหม่ — ถ้ายังอยู่จะ reset `releasing = false` (rejoin หลังปล่อย lock ล้มเหลว); ถ้าถูกลบไปแล้ว (rejoin ระหว่าง release write) จะโหลดใหม่พร้อมขอ lock ใหม่
- เทสต์ save/lock race (store ปลอม): `src/tests/DataService.spec.luau` (4 กรณี: ออกระหว่าง autosave, rejoin หลัง release ล้มเหลว, rejoin ระหว่าง release write, autosave ที่รอ release ต้องไม่เขียนซ้ำ)
- Studio (`RunService:IsStudio()`) ใช้ in-memory profile โดยค่าเริ่มต้น — ตั้ง `USE_DATASTORE_IN_STUDIO = true` ใน DataService เพื่อทดสอบ DataStore
- ยังไม่เพิ่ม dependency ProfileStore/ProfileService (ต้องขออนุมัติก่อน) — DataService ห่อ DataStore เองไว้เผื่อเปลี่ยน adapter ภายหลัง
- Migration: `MIGRATIONS[oldVersion]` ใน DataService + bump `PlayerData.SCHEMA_VERSION` · ตรรกะ migrate/sanitize อยู่ใน `src/shared/Util/ProfileMigrate.luau` (pure — มี spec ใน `src/tests/Migration.spec.luau`)

**PlayerService** (`src/server/Services/PlayerService.luau`)

```lua
PlayerService:GetProfile(player: Player): PlayerData?                     -- คืน profile ที่โหลดแล้ว (nil ถ้ายังไม่โหลด/ออกแล้ว)
PlayerService:SetCloseOnHit(player: Player, enabled: boolean): (boolean, string?) -- บันทึก closeOnHit, MarkDirty และตั้ง Attribute "CloseOnHit"
```

- `PlayerAdded` → `DataService:LoadProfile` → `StatsService:AttachPlayer` → ตั้ง `player:SetAttribute("CloseOnHit", data.closeOnHit ~= false)`
- `PlayerRemoving` → `StatsService:DetachPlayer` → `DataService:ReleaseProfile`
- โหลดไม่สำเร็จ → kick ผู้เล่นพร้อมข้อความ (ไม่ปล่อยเข้าเกมด้วยข้อมูลว่าง)
- `loadingPlayers` กัน `PlayerAdded` ซ้ำระหว่าง yield และ `leavingPlayers` ถูกล้างทุกเส้นทาง (ไม่ค้างใน memory) — ผู้เล่นออกระหว่างโหลดจะถูก release profile ทันทีที่โหลดเสร็จ

**StatsService** (`src/server/Services/StatsService.luau`)

```lua
StatsService:AttachPlayer(player: Player, data: PlayerData)
StatsService:DetachPlayer(player: Player)
StatsService:GetDerivedStats(player: Player): Derived?      -- ห้ามแก้ตารางที่คืนกลับ
StatsService:GetState(player: Player): RuntimeSnapshot?
StatsService:AddExp(player: Player, amount: number): ExpResult?   -- amount เป็น integer ≥ 0
StatsService:ApplyDeathPenalty(player: Player): number -- หัก EXP ตาม BALANCE §10, MarkDirty เมื่อยอดเปลี่ยน คืนจำนวนที่หักจริง
StatsService:SetSecondaryLevel(player: Player, stat: "health" | "breath" | "strength", level: number): boolean
StatsService:AddSecondaryLevel(player: Player, stat: string, amount: number?): number?  -- คืนเลเวลใหม่ หรือ nil ถ้าตัน
StatsService:CanSprint(player: Player): boolean
StatsService:IsCrouching(player: Player): boolean
StatsService:SetCrouching(player: Player, crouching: boolean): boolean
StatsService:SetSprinting(player: Player, sprinting: boolean): boolean
StatsService:MarkBasicAttack(player: Player) -- เริ่มนับช่วง attacking ใหม่เมื่อ Server รับการตีปกติ รวมตีพลาด (BALANCE §2.1.4)
StatsService:ConsumeStamina(player: Player, action: "Dodge" | "MobilitySkill", mobilityCost: number?): boolean
StatsService:DamagePlayer(player: Player, amount: number): boolean
StatsService:GrantSpawnProtection(player: Player, durationSeconds: number): boolean
StatsService:ClearSpawnProtection(player: Player)
StatsService:IsSpawnProtected(player: Player): boolean
StatsService:AddModifier(player: Player, modifier: StatModifier): boolean
StatsService:RemoveModifier(player: Player, id: string): boolean
StatsService:RefreshEquipment(player: Player) -- รวมโบนัสใหม่จาก equipped แล้วแทนที่ modifier equipment:<stat> เมื่อโหลด เกิดใหม่ และใส่/ถอด
```

`RuntimeSnapshot` (คืนจาก `GetState`):

```lua
{
	level: number, exp: number, skillPoints: number,
	maxHp: number, maxMp: number, maxStamina: number, maxWeight: number,
	currentHp: number, currentMp: number, currentStamina: number,
	exhausted: boolean, sprinting: boolean, crouching: boolean, attacking: boolean,
	moveSpeed: number,
	ap: number, dp: number, accuracy: number, evasion: number, critScore: number, karma: number,
	healthLevel: number, breathLevel: number, strengthLevel: number,
}
```

- `AddExp` เลื่อนหลายเลเวลได้ในครั้งเดียว · เลเวลขึ้นแล้วจะเพิ่ม current ตามส่วนต่าง max (ไม่ฮีลเต็มหลอด) · mark dirty ให้ DataService
- Stamina tick 10 Hz ผ่าน `Scheduler.every` (dt = เวลาที่ผ่านไปจริง) — Sprint หัก 65/s, regen 120/s (idle) / 40/s (attacking), delay 0.8 วิ, Exhausted ต้องฟื้นเกิน 20% ก่อนวิ่ง/แดช
- ความเร็วเดิน/วิ่ง/นั่งย่อฝั่ง Server: ตั้ง `Humanoid.WalkSpeed` = `CROUCH_SPEED` (8) เมื่อนั่งย่อ, `SPRINT_SPEED` (24) เมื่อวิ่ง, หรือ `WALK_SPEED` (16) เมื่อเดิน ผ่าน `StatModifiers` (`moveSpeed`, clamp `8..32`) เฉพาะตอนค่าเปลี่ยน · `SetCrouching(true)` หยุดวิ่งทันที, `SetSprinting(true)` ปฏิเสธเมื่อนั่งย่อ · รองรับ `Died`/`CharacterAdded` (ตาย/เกิดใหม่กลับเป็นยืน)
- Runtime modifiers (`AddModifier` / `RemoveModifier`): เก็บเฉพาะ runtime (ไม่ save ลง `PlayerData`), แทนที่ตาม `id`, หมดอายุด้วย `expiresAt` (`os.clock()`), รองรับ `moveSpeed`, `maxHp`, `maxMp`, `maxStamina`, `maxWeight`, `ap`, `dp`, `accuracy`, `evasion`, `critScore`, `critDamageBonus` (ผ่าน `_recalculate`)
- `StatsService` ไม่มี passive HP/MP regen (ลบสคริปต์ Health พื้นฐานของ Roblox ด้วย) — `DamagePlayer` หัก `currentHp` และซิงก์ `Humanoid.Health`, ตายเมื่อ 0 และฟื้นเต็มตอนเกิดใหม่ (`CharacterAdded`)

**CombatService** (`src/server/Services/CombatService.luau`)

```lua
CombatService:GearScore(ap: number, dp: number): number
CombatService:ComputeDamage(ap, targetDp, skillMultiplier, zoneCap?): { effectiveAp: number, damage: number }
CombatService:ResolveAttack(attacker: AttackerStats, target: TargetStats, options: AttackOptions?): AttackResult
CombatService:ResolveBasicAttack(attacker: AttackerStats, target: TargetStats, zoneCap?): AttackResult

type AttackerStats = { ap: number, accuracy: number, critScore: number, bonusCritDamage: number? }
type TargetStats = { dp: number, evasion: number }
type AttackOptions = { skillMultiplier: number?, zoneCap: number?, hitRoll: number?, critRoll: number? }
type AttackResult = {
	hit: boolean, crit: boolean, damage: number,
	effectiveAp: number, hitChance: number, critRate: number,
}
```

- `hitRoll` / `critRoll` เป็น optional สำหรับ test เท่านั้น — production ไม่ส่ง ค่าจะสุ่มฝั่ง Server (`math.random() * 100`)
- `zoneCap` ไม่ส่ง = ไม่หัก Damage Cap · ZoneCap ต่อโซน = TBD (ผู้ใช้กำหนดภายหลัง)
- `AttackResult.damage` เป็นทศนิยมได้ (การปัดเศษ = TBD)

**MonsterService** (`src/server/Services/MonsterService.luau`)

```lua
MonsterService:HandlePlayerBasicAttack(player: Player, targetId: string): (boolean, string?)
MonsterService:ApplyPlayerAttack(player: Player, targetId: string, options?): (boolean, string?)
```

- Spawn มอนสเตอร์เป็นฝูงจาก `Config/Monsters.SPAWN_ZONES` (4 archetype: `Melee`, `Ranged`, `Support`, `MiniBoss`) จำกัดสูงสุด `MAX_MONSTERS_PER_SERVER = 200` · แชร์ template `Model` ต่อ archetype (clone) พร้อม `Humanoid:MoveTo()` + `SetNetworkOwner(nil)` และแถบ HP (`BillboardGui`)
- AI tick เดียวผ่าน `Scheduler.every(0.2, ...)` อ่านตำแหน่งจริงจาก `HumanoidRootPart` · state machine `Idle → Chase → Attack → Return → Dead → Respawn` (`MonsterAI.luau`) · บัฟของ Support ใช้ `StatModifiers` (`support_atk_buff`, ATK +20% 8s)
- ดาเมจทุกทางใช้ค่าต่อสู้จริงจาก `StatsService:GetDerivedStats` + `CombatService` และส่ง `Combat:HitResult` ผ่าน `RemoteService:BroadcastHitResult` · มอนโดนตีขณะ Idle จะ aggro ทันทีแม้นอก AggroRange · ผู้เล่นตายมอนเลิก aggro กลับบ้าน
- ให้ EXP ผ่าน `StatsService:AddExp` แก่ผู้เล่นที่ตีครั้งสุดท้าย (killing blow) · มอนสเตอร์ replicate ผ่าน `workspace.Monsters` + Attributes (`MonsterId`, `Archetype`, `Level`, `Hp`, `MaxHp`, `State`, `Atk`, `AtkBuffed`)

**RespawnService** (`src/server/Services/RespawnService.luau`)

```lua
RespawnService:OnPlayerLoaded(player: Player)
RespawnService:OnPlayerRemoving(player: Player)
RespawnService:HandleRespawnChoice(player: Player, choice: "DeathPoint" | "SafeZone" | "Village"): (boolean, string?)
RespawnService:IsPlayerDead(player: Player): boolean
```

- ตั้ง `Players.CharacterAutoLoads = false` ใน `Init` — ทุกการเกิดผ่าน Service นี้เท่านั้น
- เข้าเกม: เกิดที่ `World.START_NODE_ID` หลัง `PlayerService` โหลดข้อมูลเสร็จ และให้ช่วงไม่โดนดาเมจผ่าน `StatsService:GrantSpawnProtection` (หลุดทันทีเมื่อโจมตี)
- บันทึกตำแหน่งยืนบนพื้นล่าสุด (`FloorMaterial ~= Air`) ฝั่ง Server เป็นคาบผ่าน `Scheduler.every` · ถ้าไม่มีจะปิดตัวเลือก `DeathPoint`
- เมื่อตายเรียก `ApplyDeathPenalty` ครั้งเดียว เก็บ `expLost` ในรอบนั้นแล้วส่ง `Respawn:Options` เฉพาะเจ้าของ ออกเกมระหว่างรอล้าง state/connection โดยคงยอด EXP หลังหัก
- `DeathPoint` ตรวจตายจริง ตำแหน่งพื้นและเวลารอ ตรวจหินซ้ำตอนเลือก หินไม่พอคืน `false, "no_revive_item"` และส่งตัวเลือกพร้อมเวลาที่เหลือ เลือกจุดอื่นต่อได้ ถ้าพอใช้หินและคืนยอดที่หักจริงผ่าน `AddExp` ก่อนเริ่มเกิดโดยไม่มี yield การกดซ้ำและ retry โหลดตัวละครไม่ทำธุรกรรมซ้ำ
- `SafeZone`, `Village` และหมดเวลาไม่ใช้หินและไม่คืน EXP เมื่อครบ 60 วินาทีปฏิเสธคำขอด้วย `timeout` แล้วเกิดอัตโนมัติที่หมู่บ้านใกล้สุด

**InventoryService** (`src/server/Services/InventoryService.luau`)

```lua
InventoryService:SplitItem(player: Player, uid: string, bag: BagName): (boolean, string?)
InventoryService:SortBag(player: Player, bag: BagName): (boolean, string?)
InventoryService:Equip(player: Player, uid: string, slot: string): (boolean, string?)
InventoryService:Unequip(player: Player, slot: string): (boolean, string?)
InventoryService:CountReviveItems(player: Player): number
InventoryService:ConsumeReviveItem(player: Player, payment: { paid: boolean }): boolean
```

- สองเมธอดคืนชีพใช้ภายใน Server เฉพาะกองหินที่ถูกต้องและ UID ไม่ซ้ำใน `personal` เท่านั้น `RespawnService` สร้าง `payment` ต่อการตายหนึ่งครั้ง จ่ายสำเร็จตั้ง `paid` แล้วลง log, MarkDirty และ SyncPlayer คืน false เมื่อจ่ายแล้วหรือหินไม่พอ คำสั่งจัดกระเป๋าจาก Client ยังคงตรวจว่ามีชีวิต

- `Config/Equipment.SLOTS` เรียง 32 ช่องตามลำดับ `{ id, name, group, accepts }` และ `BY_ID[id]` อ้างถึงช่องเดียวกัน หมวด Equipment มี MainWeapon, SubWeapon, AwakeningWeapon, Helmet, Armor, Gloves, Shoes, Necklace, Belt, Ring1/2 (Ring), Earring1/2 (Earring), StatusStone (กลาง) ตามด้วย Artifact1/2 (ซ้าย/ขวา รับ Artifact) และ Gem1..Gem16 (รับ Gem ทุกแบบ)
- `Items.ItemDef` เพิ่มหมวด `Equipment | Artifact | Gem` และฟิลด์เสริม `equipType: string?`, `stats: { ap?, dp?, accuracy?, evasion?, critScore? }?` ตัวเลขอ้างอิง [BALANCE §4](BALANCE.md) เท่านั้น
- ต้องโหลดแล้ว มีชีวิต UID ใน `personal` เพียงแห่งเดียว จำนวน 1 และหมวด/ชนิดตรง `group/accepts` ตรวจ UID ข้าม inventory, storage, family, enchant และ equipped รวมรายการเสีย ของสวมใส่คง UID แม้ย้ายไปกลับแฟมิลี่ การแบ่ง/จัดเรียง/เติมกองข้าม UID ซ้ำ ห้ามย้ายหรือทิ้งชิ้นซ้ำ
- สลับโดยคืนของเดิมลงตำแหน่งต้นทางแม้กระเป๋าเต็ม ถอดเข้าช่องว่างได้แม้น้ำหนักเกิน ของสวมใส่ไม่นับน้ำหนัก เขียนทั้งสองตารางพร้อมกันโดยไม่มี yield แล้ว MarkDirty ลง log คำนวณ stat และ SyncPlayer ครั้งเดียว การปฏิเสธไม่เปลี่ยนข้อมูล เช่น `dead`, `not_found`, `malformed_entry`, `wrong_slot`, `empty_slot`, `inventory_full`
- `BagName` คือ `"personal" | "enchant" | "family"` ใช้ข้อมูลของเจ้าของเท่านั้น ต้องโหลดแล้วและมีชีวิต ทั้งสองคำสั่งเขียนผลครั้งเดียวโดยไม่มี yield แล้วเรียก `MarkDirty` และ `SyncPlayer` เมื่อข้อมูลเปลี่ยน
- `SplitItem` แบ่งได้เฉพาะ `personal` และ `family` โดยปฏิเสธ `enchant` ด้วย `bag_not_allowed` ก่อนแก้ข้อมูล ส่วน `SortBag` ใช้ได้ทั้งสามกระเป๋า
- แบ่ง `floor(count / 2)` ไปช่องใหม่ด้วย UID จาก Server ส่วนที่เหลือคง UID เดิม ถ้าส่ง UID เดิมซ้ำจะตรวจจำนวนปัจจุบันอีกครั้ง ปฏิเสธเมื่อเหลือชิ้นเดียว (`invalid_count`) หรือช่องเต็ม (`inventory_full`) แบ่งได้แม้น้ำหนักเกิน
- จัดเรียงโดยเติมกองชนิดเดียวกันตามลำดับเดิมถึง `maxStack` ข้ามกองเต็ม เรียงตามชื่อหมวด → ความหายาก (MiniBoss, Rare, Common) → itemId → จำนวนมากก่อน → UID ของไม่รู้จักหรือเสีย (รวม UID ซ้ำและจำนวนเกิน `maxStack`) แบ่งไม่ได้และคงไว้ท้ายสุดตามลำดับเดิม
- กระเป๋าว่างหรือจัดเรียงซ้ำแล้วเหมือนเดิมถือว่าสำเร็จโดยไม่เขียนหรือส่ง snapshot ซ้ำ เมื่อปฏิเสธจะไม่แก้ข้อมูลและไม่ลงรายการเศรษฐกิจ

**RemoteService** (`src/server/Services/RemoteService.luau`)

- boot: `Init` เรียก `Remotes.CreateAll()` สร้าง `ReplicatedStorage/Remotes` + RemoteEvent ทุกตัว (จุดเดียวในเกม)
- handler ทุกตัวตรวจตามลำดับ: **validate payload → ผู้เล่น loaded (`StatsService:GetState ~= nil`) → rate limit (token bucket ต่อผู้เล่นต่อ remote) → เรียก Service ที่รับผิดชอบ**
- reject เงียบ ๆ ต่อ Client + log `warn` ผ่าน `Logger.scope("RemoteService")` (`userId`, `remote`, `reason`) — `AntiCheatService` ยังเป็น planned
- `StatsService:SetSprinting` คืน `false` (Stamina ไม่พอ/Exhausted) และ `ConsumeStamina` คืน `false` = ผลปกติของเกม ไม่ log ว่า reject
- `Stats:Snapshot`: `Scheduler.every(Balance.Net.SNAPSHOT_INTERVAL_SECONDS, ...)` → เทียบกับ snapshot ที่ส่งล่าสุดด้วย `RemoteProtocol.SnapshotChanged` → ส่งเฉพาะเมื่อเปลี่ยน (ไม่เกิน 10 ครั้ง/วินาที) ด้วย `FireClient` เฉพาะเจ้าของ
- `Players.PlayerRemoving` → ล้าง snapshot cache + bucket rate limit ของผู้เล่นนั้น
- `InventoryService` เรียก `SendInventorySnapshot(player, data)` และ `SendInventoryActionResult(player, data)` เพื่อแจ้งเฉพาะเจ้าของ

**Shared Config** — `src/shared/Config/GameConfig.luau` เป็นตารางตัวเลขสำหรับปรับเกม โหลดเมื่อเริ่มรอบใหม่

`Balance`, `World`, `Items` และ `Monsters` คง API เดิม รวมถึงลำดับ `Items.LOOT_TABLES` ที่ `worktree.json` อ้างอิง โดย `Balance.DEATH_EXP_LOSS_RATE` เป็นสัดส่วน 0–1 จาก `GameConfig.DEATH_EXP_LOSS_PERCENT` (0–100)

**Shared Util (pure logic — test ได้ด้วย Lune)** — `src/shared/Util/`

| Module | Factory | หน้าที่ |
|---|---|---|
| `Progression.luau` | `Progression.new(Balance)` | `AddExp(level, exp, gain)`, `TotalExpToLevel(targetLevel)` |
| `StatsCalc.luau` | `StatsCalc.new(Balance)` | `Compute(level, { health, breath, strength })` → max HP/MP/Stamina/Weight + bonus |
| `StaminaModel.luau` | `StaminaModel.new(Balance)` | `New`, `CanSprint`, `DrainSprint`, `MarkSprintStop`, `Consume`, `Tick` |
| `StatModifiers.luau` | `StatModifiers.new(boundsByStat?)` | `Add`, `Remove`, `Get`, `PruneExpired`, `Evaluate`, `Clear` — สูตร `(base + sum(add)) * product(mul)` + clamp |
| `DodgeMath.luau` | pure module | `IsDirection`, `ComputeSpeed`, `ComputeVelocity` — ตรวจทิศและคำนวณความเร็ว dodge |
| `DoubleTapDetector.luau` | `DoubleTapDetector.new(windowSeconds)` | `RecordTap(key, now)`, `Reset()` — ตรวจจับการกดปุ่มเดิมเบิ้ลภายในช่วงเวลา (pure) |
| `MonsterStats.luau` | pure module | `Compute(monstersConfig, balance, archetype, level)`, `PickPackSize(monstersConfig, archetype, roll01?)` |
| `MonsterAI.luau` | pure module | `FindNearestTarget`, `Step`, `ARCHETYPE_BEHAVIORS` — state machine 4 archetype แบบบริสุทธิ์ (ข้ามเป้าที่อยู่ในโหนดปลอดภัย) |
| `WorldNodes.luau` | pure module | `GetNodeById`, `IsInsideNode`, `FindContainingNode`, `IsInAnyNode`, `FindNearestByKind`, `ZoneClearanceXZ` — คำนวณโหนดในแนวราบ XZ |
| `InventoryModel.luau` | pure module | `CountUids(profile)`, `IsValidEntry`, `ComputeUsage`, `TryAddItem` (all-or-nothing), `TryMoveStack`, `TryDiscardStack`, `TrySplitStack(entries, itemsConfig, uid, maxSlots, newUid)` → `(entries?, reason?)`, `SortBag(entries, itemsConfig, counts?)` → `(entries, transfers)` สองฟังก์ชันหลังไม่แก้ input, `BuildView` — คงของไม่รู้จักและไม่ลบข้อมูลเสียเงียบ ๆ |
| `LootTable.luau` | pure module | `Roll(itemsConfig, archetype, nextRoll?)` — สุ่มดรอปแต่ละรายการแยกกัน |
| `EquipmentModel.luau` | pure module | `Matches(slot, entry)`, `BuildView(profile)`, `Stats(profile)`, `TryChange(profile, slot, uid?)` คืนเหตุผลถ้าปฏิเสธ หรือ nil เมื่อเขียนสำเร็จ (ไม่ส่ง UID คือถอด) |
| `CombatCalc.luau` | `CombatCalc.new(Balance)` | `GearScore`, `ComputeDamage`, `ResolveAttack` |
| `ProfileMigrate.luau` | `ProfileMigrate.new(Balance, PlayerData, migrations)` | `Migrate(raw, now)` — migration chain + sanitize (กัน NaN/±inf/ชนิดผิด/นอกช่วง); `DataService:_migrate` เรียกตัวนี้ |

**Shared Net (`src/shared/Net/`)** — pure modules (test ได้ด้วย Lune) + `Remotes` ที่แตะ Roblox instance

| Module | หน้าที่ |
|---|---|
| `Remotes.luau` | `Remotes.Names` (`SprintIntent`/`CrouchIntent`/`DodgeIntent`/`DodgeApproved`/`BasicAttackIntent`/`HitResult`/`InventorySnapshot`/`InventoryMoveIntent`/`InventoryDiscardIntent`/`InventorySplitIntent`/`InventorySortIntent`/`EquipIntent`/`UnequipIntent`/`InventoryActionResult`/`LootNotice`/`RespawnOptions`/`RespawnChooseIntent`/`CloseOnHitIntent`/`StatsSnapshot` → ชื่อ instance), `Remotes.CreateAll()` (Server เท่านั้น, idempotent), `Remotes.Get(key)` (WaitForChild ทั้งสองฝั่ง) |
| `RemoteProtocol.luau` | `PAYLOAD_VERSION = 9` · `ValidateSprintIntent`, `ValidateCrouchIntent`, `ValidateDodgeIntent`, `ValidateBasicAttackIntent`, `ValidateRespawnChooseIntent`, `ValidateInventoryMoveIntent`, `ValidateInventoryDiscardIntent`, `ValidateInventorySplitIntent(payload)`, `ValidateInventorySortIntent(payload)`, `ValidateEquipIntent(payload)`, `ValidateUnequipIntent(payload)`, `ValidateCloseOnHitIntent(payload)`, `BuildSprintIntent`, `BuildCrouchIntent`, `BuildDodgeIntent`, `BuildBasicAttackIntent`, `BuildRespawnChooseIntent`, `BuildInventoryMoveIntent`, `BuildInventoryDiscardIntent`, `BuildInventorySplitIntent(uid, bag)`, `BuildInventorySortIntent(bag)`, `BuildEquipIntent(uid, slot)`, `BuildUnequipIntent(slot)`, `BuildCloseOnHitIntent(enabled)`, `EncodeDodgeApproved`, `DecodeDodgeApproved`, `EncodeHitResult`, `DecodeHitResult`, `EncodeInventorySnapshot`, `DecodeInventorySnapshot`, `EncodeInventoryActionResult`, `DecodeInventoryActionResult`, `EncodeLootNotice`, `DecodeLootNotice`, `EncodeRespawnOptions`, `DecodeRespawnOptions`, `EncodeSnapshot`, `DecodeSnapshot`, `SnapshotChanged` |
| `RateLimiter.luau` | `RateLimiter.new()` → `Check(key, limit, now)`, `Remove(key)`, `Clear()` — token bucket ต่อ key |

- Test: `lune run src/tests/run_all.luau` (specs อยู่ `src/tests/*.spec.luau`)

---

## 2. Controller Contract (ฝั่ง Client)

อยู่ที่ `src/client/Controllers/<ชื่อ>Controller.luau` โครงสร้างเดียวกับ Service (`Name`, `Init()`, `Start()`, `Stop()`) แต่ **ห้ามตัดสินใจเรื่องสถานะเกมเอง** — เป็นเพียงตัวแสดงผล/ส่ง intent

- Bootstrap: `src/client/init.client.luau` require controller ทุกตัว → `Init()` ทุกตัว → `Start()` ทุกตัว
- Controller คุยกับ Server ผ่าน Remote ใน `src/shared/Net/Remotes.luau` เท่านั้น — ห้ามสร้าง Remote เอง
- **มีโค้ดแล้ว (core v1):**

| Controller | หน้าที่ | API |
|---|---|---|
| `StatsController` | ฟัง `Stats:Snapshot` → ตรวจด้วย `RemoteProtocol.DecodeSnapshot` → เก็บ snapshot ล่าสุดและแจ้งผู้สมัครผ่าน `OnChanged` (payload เสีย = ignore) | `GetSnapshot(): Snapshot?`, `OnChanged(callback): () -> ()` |
| `MovementController` | ผูกปุ่ม/สถานะตัวละคร (LeftShift = Sprint, Q = นั่งย่อแบบกดสลับ, กดทิศเบิ้ล WW/SS/DD/AA ภายใน 0.3s = ส่ง DodgeIntent พร้อมทิศ enum เมื่ออยู่บนพื้น และเคลื่อนที่ด้วย `LinearVelocity` เฉพาะเมื่อได้รับ `Movement:DodgeApproved` พร้อมชนิดท่า `"Step"\|"Roll"` จาก Server, ไม่รับ dodge ซ้อนระหว่างรออนุมัติ/กำลังหลบ, เก็บ constraint และรีเซ็ตนั่งย่อเมื่อตาย/ลบตัวละคร/Stop) | `SetSprinting(sprinting: boolean)`, `SetCrouching(crouching: boolean)`, `ToggleCrouch()`, `RequestDodge(direction)`, `GetLastDodgeStyle()` |
| `CombatController` | รับคลิกซ้าย (`MouseButton1`) เลือกมอนสเตอร์ที่คลิกหรือใกล้สุดในระยะ `Balance.Character.BASIC_ATTACK_RANGE` ส่ง `Combat:BasicAttackIntent` และฟัง `Combat:HitResult` แสดงตัวเลขดาเมจลอย (`BillboardGui` แยกสี ปกติ/คริ/MISS) | `FindNearestMonsterId()`, `RequestBasicAttack(targetId)` |
| `InventoryController` | กด `I` (ผ่าน `ContextActionService`, ไม่ปิดเมื่อพิมพ์ในช่องค้นหา/แชต) หรือแตะปุ่มบนจอเพื่อเปิด/ปิดหน้าต่างกระเป๋า 3 แท็บ (ส่วนตัว / ตีบวก / แฟมิลี่ — ขีดเส้นใต้แท็บที่เลือก) โทนเทาเข้ม-ทองหม่น ชิดขวาบนจอกว้างเพื่อเปิดคู่หน้าต่างอุปกรณ์หรือหน้าต่างช่องเจ็ม (มีปุ่ม "อุปกรณ์" และ "เจ็ม" ในหัวหน้าต่าง), ช่องค้นหาชื่อไอเทมแบบ plain text, ตาราง 8 คอลัมน์บนจอกว้าง (ลดคอลัมน์บนจอแคบให้ช่อง ≥ 40px) พื้นช่องสีจางตามความหายาก + สัญลักษณ์หมวดมุมซ้ายบน + ชื่อเต็ม 2 บรรทัด (`TextTruncate.AtEnd`), แถบช่องและแถบน้ำหนัก, เงิน Gold, ยอดเหรียญนักเดินทาง, แผงรายละเอียดซ่อนเมื่อไม่ได้เลือก (เลื่อนช่องเข้ากรอบเฉพาะเมื่อเพิ่งเลือกหรือ layout เปลี่ยน) พร้อมปุ่ม "ใส่" สำหรับของสวมใส่ในแท็บส่วนตัว (ส่ง `EquipIntent` ตามช่องที่เลือก/ช่องว่างแรก/สลับช่องแรก), แบ่งครึ่งกองเฉพาะส่วนตัวและแฟมิลี่, จัดเรียงได้ทุกแท็บ, ย้ายทั้งกอง, ยืนยันทิ้งทั้งกอง และแจ้งเตือนจาก `Loot:Notice` / `Inventory:ActionResult` ครบทุก reason อุปกรณ์ | `Toggle()`, `SetOpen(isOpen)`, `IsOpen()`, `OnOpenChanged(cb)`, `SetPanelSuppressed(suppressed)`, `SetEquipmentBridge(bridge)`, `SetPreferredEquipSlot(slotId)`, `GetPreferredEquipSlot()`, `FormatItemStats(stats)`, `ResolveEquipSlot(def, equipped, preferredSlot)`, `SetActiveTab(tab)`, `SetSearchQuery(query)`, `GetSearchQuery()`, `SelectUid(uid)`, `RequestEquipSelected()`, `RequestMoveSelected()`, `RequestSplitSelected()`, `RequestSortActiveBag()`, `RequestDiscardSelected()`, `CancelDiscard()`, `IsRightAligned()`, `IsDetailVisible()`, `GetGridColumns()`, `GetGridCellSize()`, `GetSnapshot()` |
| `EquipmentController` | หน้าต่างแยก 2 หน้าต่างที่ใช้โค้ดร่วมกัน: หน้าต่างอุปกรณ์ (`EquipmentPanel` "อุปกรณ์": 15 ช่องวงรอบรวมอาร์ติแฟกต์ซ้าย/ขวา + หินเสริมสถานะกลาง) และหน้าต่างช่องเจ็ม (`GemPanel` "ช่องเจ็ม": 16 ช่องลายสมมาตร) เปิดจากปุ่มในหัวกระเป๋า (เปิดอันหนึ่งปิดอีกอัน, ปิดกระเป๋า = ปิดทั้งคู่) · จอกว้างเปิดซ้ายคู่กระเป๋าไม่ทับกัน · จอแคบ/เตี้ยแทนที่กระเป๋าพร้อมปุ่มกลับไปกระเป๋าและแตะช่องว่างเพื่อจำช่องกลับไปใส่ · แสดง AP/DP/ความแม่นยำ/หลบหลีกจาก `StatsController` โดยตรง (ห้ามคำนวณเอง), ผลรวมค่าสถานะเจ็มจาก `Items` และปุ่ม "ถอด" ส่ง `UnequipIntent` โดยไม่แก้ state เอง | `SetWindow(kind)`, `ToggleWindow(kind)`, `GetOpenWindow()`, `SetOpen(open)`, `Toggle()`, `IsOpen()`, `GetSelectedSlot()`, `RequestUnequipSelected()`, `UpdateLayoutForViewport(w, h)`, `ComputeLayout(w, h)`, `ComputeGemStats(equipped)` |
| `SettingsController` | ปุ่มและหน้าต่าง "ตั้งค่า" ขนาดเล็ก (มีสวิตช์ "ปิดหน้าต่างเมื่อโดนโจมตี" แสดง "ใช้งาน"/"ไม่ใช้งาน" ส่ง `Settings:CloseOnHitIntent` และอ่านค่าจาก Attribute `"CloseOnHit"` ค่าเริ่มต้น `true`) และฟัง `StatsController:OnChanged` เพื่อปิดทุกหน้าต่าง (กระเป๋า อุปกรณ์ ช่องเจ็ม ตั้งค่า) + ล้างยืนยันทิ้งอัตโนมัติเมื่อตายเสมอ หรือเมื่อโดนโจมตี (`currentHp` ลดโดย `maxHp` เท่าเดิม) ขณะโหมดเปิดอยู่ | `SetOpen(open)`, `Toggle()`, `IsOpen()`, `IsCloseOnHitEnabled()`, `RequestToggleCloseOnHit()`, `ShouldCloseOnStatsUpdate(...)` |
| `RespawnController` | รับ `Respawn:Options` แสดง EXP ที่เสีย จำนวนหินที่ใช้และที่มี ชื่อสถานที่ เวลารอและเหตุผลเมื่อปิดปุ่ม ส่ง `Respawn:ChooseIntent` ปลดล็อกเมื่อได้รับตัวเลือกใหม่หรือครบ 1 วินาทีกรณีปฏิเสธเงียบ ซ่อนเมื่อเกิดใหม่ | — |

> `src/client/UiTheme.luau` เก็บสี ชื่อระดับไอเทม ขนาดจอ และตัวช่วย `Create`, `Label`, `Button`, `OnClick` ที่หน้าต่างกระเป๋า อุปกรณ์ เจ็ม และตั้งค่าใช้ร่วมกัน

> `MovementController` เพียงแจ้งความตั้งใจ — ผลจริง (Stamina ถูกหัก/ถูกปฏิเสธ) ให้อ่านจาก `StatsController:GetSnapshot()` · UI แถบ Stamina, WalkSpeed ตอน sprint, แรงผลัก/ท่า Dodge และ MobilitySkill ยังไม่ทำ

---

## 3. Remote Contract

### 3.1 กฎการประกาศ
- Remote ทุกตัวต้องถูกสร้างจาก **ที่เดียว**: `src/shared/Net/Remotes.luau` (**implemented** — `Remotes.CreateAll()` เรียกโดย `RemoteService:Init`) — ห้ามสร้าง `RemoteEvent`/`RemoteFunction` ด้วยมือใน Studio หรือใน Service
- Remote อยู่ใต้ `ReplicatedStorage/Remotes` — Client/Server อ้างถึงด้วย `Remotes.Get(key)` (key: `"SprintIntent" | "CrouchIntent" | "DodgeIntent" | "DodgeApproved" | "BasicAttackIntent" | "HitResult" | "InventorySnapshot" | "InventoryMoveIntent" | "InventoryDiscardIntent" | "InventorySplitIntent" | "InventorySortIntent" | "EquipIntent" | "UnequipIntent" | "InventoryActionResult" | "LootNotice" | "RespawnOptions" | "RespawnChooseIntent" | "CloseOnHitIntent" | "StatsSnapshot"`) ไม่ใช้ชื่อ instance ตรง ๆ
- ชื่อ Remote ใช้รูปแบบ `<Domain>:<Action>` เช่น `Movement:SprintIntent`, `Equipment:EquipIntent`, `Marketplace:CreateListing`
- Payload ต้องเป็น **flat table ที่ระบุ field ชัดเจน** ห้ามส่ง Object/Instance ข้าม remote

### 3.2 Envelope มาตรฐาน

```lua
-- ทุก payload ต้องห่อด้วย envelope นี้
{
	v = 9,          -- schema version (integer) — bump เมื่อแก้ payload
	-- field ตาม docs นี้
}
```

### 3.3 กฎที่บังคับทุก Remote (AGENT §5, §8)

Client และ Server ใช้โค้ดชุดเดียวกัน รับเฉพาะ v9 รวมถึง snapshot และตัวเลือกเกิดใหม่ ปฏิเสธ v8 ทุกกรณี ตัวตรวจ intent ตรวจตาราง → ฟิลด์ที่อนุญาต → รุ่น ถ้ารุ่นไม่ตรงคืน `unsupported_version` ส่วน Decode คืน `nil`

1. ต้องมี **rate limit** ต่อผู้เล่นต่อ remote (ค่าอยู่ใน `docs/BALANCE.md §12`)
2. ต้องมี **server-side validation**: ชนิดข้อมูล, ช่วงค่า, ระยะทาง, สถานะตัวละคร, จำนวนเงิน/ไอเทม
3. ต้อง reject เงียบ ๆ + log ผ่าน `AntiCheatService` — ห้าม error หลุดถึง client
4. payload ≤ **1 KB** ต่อ call (ยกเว้นระบุไว้เป็นข้อยกเว้น)
5. `RemoteFunction` ใช้เฉพาะเมื่อ client ต้องรอผลลัพธ์จริง ๆ เท่านั้น — ที่เหลือใช้ `RemoteEvent` + response event

### 3.4 Remote ที่มีโค้ดแล้ว (core v1 — RemoteService)

| Remote | instance (`Remotes.Names`) | ชนิด | ทิศทาง | Payload (envelope) | Rate limit (BALANCE §12) | Validation ฝั่ง Server |
|---|---|---|---|---|---|---|
| `SprintIntent` | `Movement:SprintIntent` | RE | C→S | `{ v = 9, sprinting = boolean }` | capacity 10, refill 5/s | ตารางต้องมีแค่ `v`, `sprinting` — `v == 9`, `sprinting` เป็น boolean · loaded · rate limit (ข้ามเมื่อ `sprinting == false`) → `StatsService:SetSprinting(player, sprinting)` |
| `CrouchIntent` | `Movement:CrouchIntent` | RE | C→S | `{ v = 9, crouching = boolean }` | capacity 10, refill 5/s | ตารางต้องมีแค่ `v`, `crouching` — `v == 9`, `crouching` เป็น boolean · loaded · rate limit (ข้ามเมื่อ `crouching == false`) → `StatsService:SetCrouching(player, crouching)` |
| `DodgeIntent` | `Movement:DodgeIntent` | RE | C→S | `{ v = 9, direction = "Forward" \| "Back" \| "Left" \| "Right" }` | capacity 2, refill 1/s | ตารางต้องมีแค่ `v`, `direction` — `v == 9`, `direction` เป็น enum 4 ทิศ · loaded · rate limit → `StatsService:ConsumeStamina(player, "Dodge")` (สำเร็จ → Server เลือก `style` เองแล้วส่ง `DodgeApproved`) |
| `DodgeApproved` | `Movement:DodgeApproved` | RE | S→C | `{ v = 9, direction = "Forward" \| "Back" \| "Left" \| "Right", style = "Step" \| "Roll" }` | ส่งเฉพาะเมื่อ `ConsumeStamina("Dodge")` สำเร็จ · `FireClient` เฉพาะเจ้าของ | Client ตรวจด้วย `RemoteProtocol.DecodeDodgeApproved` ก่อนเคลื่อนที่ด้วย `LinearVelocity` (`"Roll"` เมื่อนั่งย่อ, `"Step"` เมื่อยืน — payload เสีย = ignore) |
| `BasicAttackIntent` | `Combat:BasicAttackIntent` | RE | C→S | `{ v = 9, targetId = string }` | capacity 4, refill 2/s | ตารางต้องมีแค่ `v`, `targetId` — `v == 9`, `targetId` เป็น string 1..64 ตัวอักษร · loaded · rate limit → `MonsterService:HandlePlayerBasicAttack` (ตรวจเป้ามีจริง, ยังไม่ตาย, ระยะ, คูลดาวน์) |
| `HitResult` | `Combat:HitResult` | RE | S→C | `{ v = 9, attackerId, targetId, damage, crit, miss }` | broadcast เมื่อเกิดการโจมตี (`FireAllClients` ใน core v1) | Client ตรวจด้วย `RemoteProtocol.DecodeHitResult` ก่อนแสดงตัวเลขดาเมจลอย (payload เสีย = ignore) |
| `InventorySnapshot` | `Inventory:Snapshot` | RE | S→C | `{ v = 9, personal, enchant, family, equipped, gold, travelerCoins }` (แต่ละกระเป๋า `{ items, usedSlots, maxSlots?, usedWeight, maxWeight? }`) | ส่งเมื่อโหลดเสร็จและเมื่อกระเป๋า/maxWeight เปลี่ยน · `FireClient` เฉพาะเจ้าของ | Client ตรวจด้วย `RemoteProtocol.DecodeInventorySnapshot` (payload เสีย = ignore) |
| `InventoryMoveIntent` | `Inventory:MoveIntent` | RE | C→S | `{ v = 9, uid, from, to }` (ทั้งกองเท่านั้น) | capacity 6, refill 3/s | ตารางต้องมีแค่ `v`, `uid`, `from`, `to` · loaded · alive · rate limit → `InventoryService:MoveItem` (ย้ายได้เฉพาะ `personal ↔ family`, all-or-nothing, มี economy log) |
| `InventoryDiscardIntent` | `Inventory:DiscardIntent` | RE | C→S | `{ v = 9, uid, from }` (ทั้งกองเท่านั้น) | capacity 4, refill 2/s | ตารางต้องมีแค่ `v`, `uid`, `from` · loaded · alive · rate limit → `InventoryService:DiscardItem` (ห้ามทิ้งของไม่รู้จัก/เสีย, มี economy log) |
| `InventorySplitIntent` | `Inventory:SplitIntent` | RE | C→S | `{ v = 9, uid, bag }` | capacity 6, refill 3/s | เฉพาะ 3 field นี้ · uid เป็น string ยาว 1..64 ไบต์ · BagName ถูกต้อง · loaded · rate limit → `InventoryService:SplitItem` ตรวจ alive, ปฏิเสธ `enchant` แล้วตรวจ UID, จำนวนและช่องว่าง |
| `InventorySortIntent` | `Inventory:SortIntent` | RE | C→S | `{ v = 9, bag }` | capacity 4, refill 2/s | เฉพาะ 2 field นี้ · BagName ถูกต้อง · loaded · rate limit → `InventoryService:SortBag` ตรวจ alive และรวมกองในกระเป๋าที่ระบุ |
| `EquipIntent` | `Equipment:EquipIntent` | RE | C→S | `{ v = 9, uid, slot }` | capacity 6, refill 3/s | เฉพาะ 3 field นี้ · uid เป็น string 1..64 ไบต์ · slot เป็น key ของ `Equipment.BY_ID` · loaded · rate limit → `InventoryService:Equip` |
| `UnequipIntent` | `Equipment:UnequipIntent` | RE | C→S | `{ v = 9, slot }` | capacity 6, refill 3/s | เฉพาะ 2 field นี้ · slot เป็น key ของ `Equipment.BY_ID` · loaded · rate limit แยกจาก Equip → `InventoryService:Unequip` |
| `InventoryActionResult` | `Inventory:ActionResult` | RE | S→C | `{ v = 9, ok, action: "move" \| "discard" \| "split" \| "sort" \| "equip" \| "unequip", reason? }` | ส่งเฉพาะ `ok = false` เมื่อย้าย/ทิ้ง/แบ่ง/จัดเรียง/ใส่/ถอดล้มเหลว · ดูผลสำเร็จจาก snapshot · `FireClient` เฉพาะเจ้าของ | Client ตรวจด้วย `RemoteProtocol.DecodeInventoryActionResult` เพื่อแสดงเหตุผล (เช่น ช่องเต็ม / น้ำหนักเกิน / ตาย) |
| `LootNotice` | `Loot:Notice` | RE | S→C | `{ v = 9, granted: { { itemId, count } }, rejected: { { itemId, count, reason } } }` | ส่งเมื่อฆ่ามอนแล้วมีของดรอป · `FireClient` เฉพาะเจ้าของ | Client ตรวจด้วย `RemoteProtocol.DecodeLootNotice` ก่อนแสดงข้อความสั้น ๆ (payload เสีย = ignore) |
| `RespawnOptions` | `Respawn:Options` | RE | S→C | `{ v = 9, deathPointAvailable, deathPointReason, deathPointWait, reviveItemName, reviveItemRequired, reviveItemOwned, expLost, safeZoneName, safeZoneWait, villageName, villageWait, autoTimeout }` | ส่งเจ้าของเมื่อตายและเมื่อหินไม่พอตอนเลือก เวลาทั้งหมดเป็นวินาทีที่เหลือ | `DecodeRespawnOptions` ตรวจชื่อ 1–64 ไบต์ จำนวนที่ใช้เป็นจำนวนเต็มบวก จำนวนที่มีและ EXP ที่เสียเป็นจำนวนเต็ม ≥ 0 ถ้าไม่มีตำแหน่งหรือหินไม่พอปิดปุ่มด้วย `no_ground_position` หรือ `no_revive_item` ตามลำดับ |
| `RespawnChooseIntent` | `Respawn:ChooseIntent` | RE | C→S | `{ v = 9, choice = "DeathPoint" \| "SafeZone" \| "Village" }` | capacity 4, refill 1/s | ตารางต้องมีแค่ `v`, `choice` (ห้ามส่งพิกัด) · loaded · rate limit → `RespawnService:HandleRespawnChoice` (ตรวจว่าตายอยู่จริง, ครบเวลารอ, ใช้ได้ครั้งเดียว) |
| `CloseOnHitIntent` | `Settings:CloseOnHitIntent` | RE | C→S | `{ v = 9, enabled = boolean }` | capacity 6, refill 3/s | ตารางต้องมีแค่ `v`, `enabled` — `v == 9`, `enabled` เป็น boolean · loaded · rate limit → `PlayerService:SetCloseOnHit` (บันทึก `profile.closeOnHit`, MarkDirty และตั้ง `player:SetAttribute("CloseOnHit", enabled)`) |
| `StatsSnapshot` | `Stats:Snapshot` | RE | S→C | `{ v = 9, level, exp, skillPoints, maxHp, maxMp, maxStamina, maxWeight, currentHp, currentMp, currentStamina, exhausted, sprinting, crouching, attacking, moveSpeed, ap, dp, accuracy, evasion, critScore, karma, healthLevel, breathLevel, strengthLevel }` | ส่งทุก 0.1 วิ (10 Hz) เฉพาะเมื่อค่าเปลี่ยน | Client ตรวจด้วย `RemoteProtocol.DecodeSnapshot` ก่อนเก็บ (payload เสีย = ignore) — `v`, ชนิดครบทุก field, ห้ามมี field เกิน |

> client ส่งได้เฉพาะ intent — ไม่มีตัวเลขใด ๆ จาก client ใน payload เหล่านี้ · payload ผิดรูป, ยังไม่โหลด หรือเกิน rate limit จะบันทึก log ฝั่ง Server โดยไม่ตอบกลับ
> ตรวจตามลำดับ: validate payload → loaded (`GetState ~= nil`) → rate limit → เรียก Service ที่รับผิดชอบ

ข้อยกเว้นขนาด payload สำหรับ `Inventory:Snapshot` ส่งข้อมูลซ้อนทั้งสามกระเป๋าและ `equipped: { [slotId]: ItemEntry }` เฉพาะเจ้าของเมื่อโหลดหรือมีการเปลี่ยนแปลง จึงอาจเกิน 1 KB ได้ ช่องว่างละ key ออก ตัวถอดรหัส v9 ต้องพบตารางนี้ ตรวจชื่อช่อง ชนิดไอเทม จำนวน 1 ฟิลด์ครบไม่มีส่วนเกิน และ UID ไม่ซ้ำกันหรือซ้ำกับกระเป๋า

### 3.5 Remote ที่วางแผนไว้ (planned — ยังไม่มีโค้ด)

| Remote | ชนิด | ทิศทาง | Payload (envelope) | Rate limit | Validation ที่ต้องมี |
|---|---|---|---|---|---|
| `Inventory:MoveItem` | RE | C→S | `{ v, from, to, itemUid, count }` | TBD | item มีจริง, อยู่ในกระเป๋าที่ระบุ, count ≤ ที่มี, ปลายทางมีที่พอ, weight ไม่เกิน |
| `Inventory:UseItem` | RE | C→S | `{ v, itemUid }` | TBD | item มีจริง, ใช้ได้ในสถานะปัจจุบัน, cooldown |
| `Marketplace:CreateListing` | RF | C→S | `{ v, itemUid, price, qty }` | TBD | item มีจริงและไม่ติด escrow, price เป็น integer > 0, ช่วงราคาตาม BALANCE |
| `Marketplace:Buy` | RF | C→S | `{ v, listingId, qty }` | TBD | listing ยังมี, เงินพอ, ไม่ซื้อของตัวเอง (ตาม BALANCE) |
| `AutoPotion:SetThreshold` | RE | C→S | `{ v, hpPct, mpPct }` | TBD | 0–100, เป็น integer |
| `Channel:Switch` | RF | C→S | `{ v, channelId }` | TBD | channel ปลายทางมี, cooldown, ไม่อยู่ใน combat (ตาม BALANCE) |

---

## 4. Data Schema (PlayerData profile)

> Schema ของ `DataService` — **มีโค้ดแล้วใน `src/shared/Types/PlayerData.luau`** (`SCHEMA_VERSION = 4`)
> ค่า HP / MP / Stamina ปัจจุบัน, ค่า max และ `skillPoints` คงเหลือ **ไม่เก็บใน profile** — คำนวณจาก `level` + `stats` + `skillPointsSpent` ผ่าน `StatsService`/`StatsCalc`

```lua
export type SecondaryStats = {
	health: number,   -- Secondary Level 1..50 (กินอาหาร)
	breath: number,   -- Secondary Level 1..50 (วิ่ง/เดิน)
	strength: number, -- Secondary Level 1..50 (แบกของเดิน)
}

export type ItemEntry = { uid: string, itemId: string, count: number }

export type PlayerData = {
	schemaVersion: number,     -- ปัจจุบัน = 4 (v1→v2 เพิ่ม skillPointsSpent, v2→v3 เพิ่ม travelerCoins, v3→v4 เพิ่ม equipped) — ต้อง bump ทุกครั้งที่แก้ schema
	createdAt: number,
	lastSeenAt: number,
	level: number,             -- 1..70 (BALANCE §1)
	exp: number,               -- 0..expToNext(level)-1 (Lv.70 = 0)
	skillPointsSpent: number,  -- integer >= 0 (แต้มที่ใช้ไป; คงเหลือคำนวณจาก level และ SKILL_POINTS_PER_LEVEL)
	stats: SecondaryStats,     -- ค่าเสริมเท่านั้น (BALANCE §2.1.2)
	karma: number,
	gold: number,              -- integer >= 0 (AGENT §7)
	travelerCoins: number,     -- integer >= 0 ("เหรียญนักเดินทาง" — สกุลเงินพิเศษซื้อด้วย Robux, ค่าเริ่มต้น 0)
	closeOnHit: boolean,       -- ปิดหน้าต่างอัตโนมัติเมื่อโดนโจมตี (ค่าเริ่มต้น true; ค่าที่ไม่มี/ไม่ใช่ boolean จะ sanitize เป็น true)
	inventory: { any },
	equipped: { [string]: ItemEntry },
	storage: { any },
	family: { any },
	enchant: { any },
	pets: { any },
	fairy: { any },
}
```

**กฎ**
- ทุกครั้งที่แก้ schema ต้องเพิ่มฟังก์ชัน `migrations[oldVersion]` ใน `DataService` และเพิ่ม `schemaVersion`
- migration ต้อง **idempotent** (รันซ้ำได้ไม่พัง) และห้ามเรียก network
- v3 → v4 เพิ่ม `equipped = {}` เมื่อยังไม่มีเท่านั้น สำรองทั้งโปรไฟล์รวม equipped ตามเดิม รายการเสีย ไม่รู้จัก ผิดช่อง หรือ UID ซ้ำยังเก็บอยู่ ไม่ให้ stat ไม่ส่งใน equipped และไม่ยอมให้สลับทับ ถ้าทั้งฟิลด์ไม่ใช่ตารางจะเก็บค่าเดิมไว้ที่ `equipped._invalid`
- ห้ามลบ field เดิมทันที — ให้ mark deprecated ไว้อย่างน้อย 1 release

---

## 5. Economy Transaction Contract

```lua
export type Transaction = {
	id: string,          -- server-generated GUID (ห้าม client สร้าง)
	type: string,        -- เช่น "MonsterLoot", "InventoryMove", "InventoryDiscard", "MarketSell"
	actorId: number,     -- ผู้เล่นที่ทำรายการ
	counterpartyId: number?, -- ถ้ามี (เช่น ผู้ขายใน marketplace)
	currency: "gold" | string,
	-- สำหรับธุรกรรมไอเทม (`EconomyService` core v1):
	-- itemId: string, itemUid: string (uid ต้นทาง), amount: number,
	-- fromBag?: string, toBag?: string,
	-- slot?: string (Equip / Unequip)
	-- destUid?: string (InventorySplit / InventorySort ภายในกระเป๋าเดียวกัน)
	-- destGrants?: { { uid: string, count: number } } (เฉพาะ InventoryMove — บันทึกกองปลายทางจริงทุกกอง ผลรวม count == amount)
	amount: number,      -- integer, บวก = เข้า, ลบ = ออก
	itemUid: string?,
	ts: number,
}
```

**กฎ**
- `EconomyService:RecordStackTransfer(actorId, txType, itemId, itemUid, destUid, amount, bag)` บันทึก `InventorySplit` หรือ `InventorySort` ต่อการย้ายจริงระหว่างกอง โดย `itemUid` คือต้นทาง `destUid` คือปลายทาง `amount` คือจำนวนที่ย้าย และ `fromBag = toBag = bag` การเรียงลำดับอย่างเดียวไม่ลง log
- ทุกการเปลี่ยน `gold` หรือ ownership ของ item ต้องสร้าง Transaction record ผ่าน `EconomyService` — ห้ามแก้ `playerData.gold` ตรง ๆ
- Transaction record ต้อง **append-only** (ห้ามแก้/ลบ)
- `EconomyService:RecordReviveItem(actorId, itemId, itemUid, amount)` รับจำนวนที่ใช้เป็นจำนวนเต็มบวก บันทึก `DeathPointRevive` ต่อกองด้วย GUID ฝั่ง Server, `fromBag = "personal"` และ `amount` ติดลบ
- `EconomyService:RecordEquipment(actorId, txType, itemId, itemUid, slot)` บันทึก `Equip` หรือ `Unequip` จำนวน 1 สลับลงสองรายการในช่องเดียวกัน ถอดชิ้นเก่าก่อนใส่ชิ้นใหม่
- การโอนของ (marketplace) ต้องทำแบบ **atomic**: ตัดจากผู้ขาย → escrow → เพิ่มให้ผู้ซื้อ พร้อมกันหรือย้อนกลับทั้งหมด

---

## 6. Ownership Map

| โมดูล/โฟลเดอร์ | หน้าที่ | ห้ามแก้ถ้าไม่ใช่เจ้าของงาน |
|---|---|---|
| `src/server/Core/*` | Bootstrap, ServiceRegistry, Scheduler, Logger | ต้องแจ้งทุก agent ก่อนแก้ |
| `src/server/Services/*` | โลจิกเกมฝั่ง server | แก้ได้ตามงานที่ได้รับมอบหมาย |
| `src/client/**` | UI, input, VFX | — |
| `src/shared/Config/*` | ตัวเลข/ข้อมูลคงที่ — ต้องตรงกับ docs/BALANCE.md | ต้องอัปเดต BALANCE.md ด้วย |
| `src/shared/Net/*` | Remote definition + rate limit + validator | ต้องอัปเดตไฟล์นี้ด้วย |

---

## 7. Change Protocol

เมื่อต้องเปลี่ยน interface ใด ๆ ในไฟล์นี้:
1. อัปเดต `INTERFACES.md` **ใน commit เดียวกัน** กับโค้ด
2. bump version ของเอกสาร (ด้านบน) + ระบุใน commit message ว่า `interface:`
3. ถ้าเป็น breaking change ต่อ remote: bump `v` ใน envelope และรองรับทั้งสอง version อย่างน้อย 1 release (ก่อนเปิดเกมจริงรับเฉพาะรุ่นปัจจุบัน)
