# INTERFACES.md — สัญญาอินเทอร์เฟซกลาง (Interface Contract)

> ไฟล์นี้คือ **สัญญาที่ทุก Agent ต้องถือปฏิบัติ** ตามกฎ *Do Not Break Interfaces* ใน `AGENT.md §11`
> การเปลี่ยนชื่อฟังก์ชัน, พารามิเตอร์, payload หรือ schema ในไฟล์นี้ **ต้องอัปเดตไฟล์นี้ใน commit เดียวกันเสมอ**

**สถานะของเอกสาร:** v0.1 (ฉบับร่าง — ยังไม่มีโค้ดธุรกิจ)
**อัปเดตล่าสุด:** 2026-12-21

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
local cancel = Scheduler.every(interval: number, callback: (dt: number) -> ())
cancel()                                 -- ยกเลิก task
Scheduler.start()                        -- เริ่ม Heartbeat เดียว (เรียกครั้งเดียวจาก bootstrap)
Scheduler.stop()                         -- หยุดและ disconnect

-- Logger
local log = Logger.scope("DataService")
log.info("message", { playerId = 123 })  -- fields เป็น optional table
log.warn("message", fields?)
log.error("message", fields?)
```

### 1.2 Service ที่วางแผนไว้ (ยังไม่มีโค้ด — ห้ามสร้างชื่ออื่นซ้ำ)

| Service | หน้าที่หลัก | อ้างอิง | สถานะ |
|---|---|---|---|
| `DataService` | Profile persistence, session lock, schema migration | AGENT §6 | planned |
| `PlayerService` | join/leave, lifecycle ของตัวละคร | AGENT §6 | planned |
| `StatsService` | Primary stats (HP/MP/Stamina base + growth), Secondary stats (Health/Breath/Strength), Stamina regen/cost, Gear Score, สกิลอัปเกรด | AGENT §2.2 · BALANCE §2.1 | planned |
| `EconomyService` | เงินตรา, ledger, transaction | AGENT §7 | planned |
| `InventoryService` | 4 ประเภทที่เก็บของ + น้ำหนัก/ช่อง (น้ำหนักสูงสุดมาจาก Max Weight = BaseWeight + StrengthLv × 15) | AGENT §2.4 · BALANCE §2.1.3 | planned |
| `MarketplaceService` | ตลาดกลาง + escrow | AGENT §7 | planned |
| `GuildService` | กิลด์, ยศ, สิทธิ์, faction | Structure §4 | planned |
| `ChannelService` | 10 channel, safe transition | AGENT §2.3 | planned |
| `StateSyncService` | ซิงก์สถานะข้าม server ผ่าน MessagingService | AGENT §6 | planned |
| `SpawnService` | flock spawn, respawn, mini-boss | Structure §2 | planned |
| `CombatService` | Base Damage, Crit, Hit Chance, Damage Cap (ZoneCap) | Structure §2–§3 · BALANCE §2.2 | planned |
| `LootService` | drop table, Tier rate | Structure §2, §5 | planned |
| `EnchantService` | กระเป๋าตีบวก + อัตราการตีบวก | AGENT §2.4 | planned |
| `PetService` | 3 pets, Tier 1–4, บทบาท 3 แบบ | AGENT §2.5 | planned |
| `FairyService` | 1 fairy, สกิลระดับ 1–5 | AGENT §2.5 | planned |
| `AutoPotionService` | ตั้งค่า % HP/MP กดยาอัตโนมัติ | AGENT §2.5 | planned |
| `EventService` | อีเวนต์รายวัน/รายสัปดาห์ + ตารางบอส | Structure §4 | planned |
| `AntiCheatService` | validation กลาง, rate limit registry | AGENT §8 | planned |
| `AdminService` | admin tools (ทุก action ต้องถูก log) | Structure §4 | planned |

---

## 2. Controller Contract (ฝั่ง Client)

อยู่ที่ `src/client/Controllers/<ชื่อ>Controller.luau` โครงสร้างเดียวกับ Service แต่ **ห้ามตัดสินใจเรื่องสถานะเกมเอง** — เป็นเพียงตัวแสดงผล/ส่ง input

> รายละเอียดจะถูกกำหนดเมื่อเริ่มงานฝั่ง Client (ยังไม่ใช่ขอบเขตของ v0.1)

---

## 3. Remote Contract

### 3.1 กฎการประกาศ
- Remote ทุกตัวต้องถูกสร้างจาก **ที่เดียว**: `src/shared/Net/Remotes.luau` (planned) — ห้ามสร้าง `RemoteEvent`/`RemoteFunction` ด้วยมือใน Studio หรือใน Service
- ชื่อ Remote ใช้รูปแบบ `<Domain>:<Action>` เช่น `Inventory:EquipItem`, `Marketplace:CreateListing`
- Payload ต้องเป็น **flat table ที่ระบุ field ชัดเจน** ห้ามส่ง Object/Instance ข้าม remote

### 3.2 Envelope มาตรฐาน

```lua
-- ทุก payload ต้องห่อด้วย envelope นี้
{
	v = 1,          -- schema version (integer) — bump เมื่อแก้ payload
	-- field ตาม docs นี้
}
```

### 3.3 กฎที่บังคับทุก Remote (AGENT §5, §8)
1. ต้องมี **rate limit** ต่อผู้เล่นต่อ remote (ค่าอยู่ใน `docs/BALANCE.md §12`)
2. ต้องมี **server-side validation**: ชนิดข้อมูล, ช่วงค่า, ระยะทาง, สถานะตัวละคร, จำนวนเงิน/ไอเทม
3. ต้อง reject เงียบ ๆ + log ผ่าน `AntiCheatService` — ห้าม error หลุดถึง client
4. payload ≤ **1 KB** ต่อ call (ยกเว้นระบุไว้เป็นข้อยกเว้น)
5. `RemoteFunction` ใช้เฉพาะเมื่อ client ต้องรอผลลัพธ์จริง ๆ เท่านั้น — ที่เหลือใช้ `RemoteEvent` + response event

### 3.4 Remote ที่วางแผนไว้ (planned — ยังไม่มีโค้ด)

| Remote | ชนิด | ทิศทาง | Payload (envelope) | Rate limit | Validation ที่ต้องมี |
|---|---|---|---|---|---|
| `Inventory:MoveItem` | RE | C→S | `{ v, from, to, itemUid, count }` | TBD | item มีจริง, อยู่ในกระเป๋าที่ระบุ, count ≤ ที่มี, ปลายทางมีที่พอ, weight ไม่เกิน |
| `Inventory:UseItem` | RE | C→S | `{ v, itemUid }` | TBD | item มีจริง, ใช้ได้ในสถานะปัจจุบัน, cooldown |
| `Marketplace:CreateListing` | RF | C→S | `{ v, itemUid, price, qty }` | TBD | item มีจริงและไม่ติด escrow, price เป็น integer > 0, ช่วงราคาตาม BALANCE |
| `Marketplace:Buy` | RF | C→S | `{ v, listingId, qty }` | TBD | listing ยังมี, เงินพอ, ไม่ซื้อของตัวเอง (ตาม BALANCE) |
| `AutoPotion:SetThreshold` | RE | C→S | `{ v, hpPct, mpPct }` | TBD | 0–100, เป็น integer |
| `Channel:Switch` | RF | C→S | `{ v, channelId }` | TBD | channel ปลายทางมี, cooldown, ไม่อยู่ใน combat (ตาม BALANCE) |
| `Movement:SetSprinting` | RE | C→S | `{ v, sprinting }` | TBD | Stamina เพียงพอ, สถานะตัวละคร, server เป็นผู้หัก Stamina (client แจ้ง intent เท่านั้น) |

---

## 4. Data Schema (PlayerData profile)

> Schema ทั้งหมดของ `DataService` ต้องประกาศ type ที่นี่ก่อนใช้งานจริง (planned — ยังไม่มีโค้ด)

```lua
export type PlayerData = {
	schemaVersion: number,     -- เริ่มที่ 1 — ต้อง bump ทุกครั้งที่แก้ schema
	createdAt: number,
	lastSeenAt: number,
	level: number,
	exp: number,
	stats: { [string]: number }, -- primary (HP/MP/Stamina) + secondary (Health/Breath/Strength) — ดู BALANCE §2.1
	karma: number,
	gold: number,              -- integer เท่านั้น (AGENT §7)
	inventory: { any },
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
- ห้ามลบ field เดิมทันที — ให้ mark deprecated ไว้อย่างน้อย 1 release

---

## 5. Economy Transaction Contract

```lua
export type Transaction = {
	id: string,          -- server-generated GUID (ห้าม client สร้าง)
	type: string,        -- เช่น "MarketSell", "QuestReward", "NpcBuy"
	actorId: number,     -- ผู้เล่นที่ทำรายการ
	counterpartyId: number?, -- ถ้ามี (เช่น ผู้ขายใน marketplace)
	currency: "gold" | string,
	amount: number,      -- integer, บวก = เข้า, ลบ = ออก
	itemUid: string?,
	ts: number,
}
```

**กฎ**
- ทุกการเปลี่ยน `gold` หรือ ownership ของ item ต้องสร้าง Transaction record ผ่าน `EconomyService` — ห้ามแก้ `playerData.gold` ตรง ๆ
- Transaction record ต้อง **append-only** (ห้ามแก้/ลบ)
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
3. ถ้าเป็น breaking change ต่อ remote: bump `v` ใน envelope และรองรับทั้งสอง version อย่างน้อย 1 release
