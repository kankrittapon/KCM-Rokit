# AGENT.md — Roblox MMORPG: กฎและคู่มือสำหรับ AI Agent

> เอกสารนี้เป็น **สัญญาด้านวิศวกรรม (Engineering Contract)** สำหรับ AI Agent, CLI และ IDE ทุกตัว (OpenCode, Anti-Gravity, Cursor, FreeBuff) ที่ร่วมพัฒนาโปรเจกต์ MMORPG บนแพลตฟอร์ม Roblox
> ใช้คู่กับ **`Structure.md`** ซึ่งเป็น design doc ของโลก โซน มอนสเตอร์ และระบบเกม

**เวอร์ชัน:** v2.2 · **อัปเดต:** 2026-12-21 · **สถานะโค้ด:** Core Services + Remote/Controller layer มีโค้ดแล้ว (`DataService`, `StatsService`, `PlayerService`, `CombatService`, `RemoteService`) + shared Util/Net (`Progression`, `StatsCalc`, `StaminaModel`, `CombatCalc`, `ProfileMigrate`, `Remotes`, `RemoteProtocol`, `RateLimiter`) + Controllers (`StatsController`, `MovementController`) — ระบบอื่นยังเป็น planned

---

## 0. วิธีใช้เอกสารนี้ (อ่านก่อนเริ่มงานทุกครั้ง)

### 0.1 ลำดับการอ่าน (บังคับ)

| ลำดับ | ไฟล์ | อ่านเพื่ออะไร |
|---|---|---|
| 1 | `AGENT.md` (ไฟล์นี้) | กฎวิศวกรรม ความปลอดภัย performance และขอบเขตอำนาจของ Agent |
| 2 | **`Structure.md`** | โลก โซน มอนสเตอร์ และระบบเกม — **ต้องอ่านให้จบก่อนเขียนโค้ด** |
| 3 | `docs/INTERFACES.md` | ชื่อ/รูปแบบ/signature ของ Service, Remote, Data schema, Economy transaction |
| 4 | `docs/BALANCE.md` | ตัวเลขสมดุลเกมทั้งหมด (ค่าที่ยังไม่ตัดสินใจจะ mark ว่า `TBD`) |

**กฎการอ่าน**
- ทุกงานต้องอ้างอิงกลับไปยังหัวข้อใน `Structure.md` ได้ (เช่น "SpawnService ทำตาม Structure.md §2")
- ถ้าไฟล์ใดใน 4 ไฟล์นี้ไม่มีอยู่ในเครื่อง → **หยุดและแจ้งผู้ใช้** ก่อนทำงานต่อ
- `Structure.md` เป็น design doc ของผู้ใช้ — **Agent ห้ามแก้เอง** นอกจากได้รับอนุมัติชัดเจน

### 0.2 ตารางตัดสินความขัดแย้ง (Conflict Resolution)

| เนื้อหาที่ขัดแย้งกัน | เอกสารที่ชนะ |
|---|---|
| โลก/โซน/เลเวล/มอนสเตอร์/กลไกเกม | `Structure.md` |
| วิธีเขียนโค้ด/ความปลอดภัย/performance/ขอบเขตอำนาจ | `AGENT.md` |
| ชื่อ/พารามิเตอร์/payload/schema ของ module และ remote | `docs/INTERFACES.md` |
| ตัวเลข balance | `docs/BALANCE.md` + `src/shared/Config/` |

ถ้าพบความขัดแย้ง ข้อมูลขาด หรือค่าเป็น `TBD` → **หยุด ถามผู้ใช้ ห้ามเดา**

### 0.3 ขอบเขตอำนาจของ Agent

| ทำได้เอง | ต้องถามก่อน | ห้ามเด็ดขาด |
|---|---|---|
| เพิ่ม/แก้โค้ดในขอบเขตงานที่ได้รับมอบหมาย | เติมค่า `TBD` ใน `docs/BALANCE.md` ด้วยตัวเลขที่ Agent คิดเอง | สร้างระบบเทรด P2P หรือช่องทางโอนไอเทมระหว่างผู้เล่น |
| เขียน/แก้ test และคอมเมนต์อธิบาย logic | เปลี่ยนชื่อ/พารามิเตอร์/payload ใน `docs/INTERFACES.md` | ใส่ Passive HP/MP Regen |
| แก้บั๊กภายในโมดูลที่รับผิดชอบ | เพิ่ม dependency ใหม่ (Wally/Rokit) | แก้ตัวเลข balance เองโดยไม่อัปเดต `docs/BALANCE.md` |
| อัปเดต `INTERFACES.md` ใน commit เดียวกันเมื่อเปลี่ยน interface | แก้ `src/server/Core/*` | เชื่อข้อมูลจาก Client หรือให้ Client ตัดสินผลเกม |
| รายงานปัญหา/ข้อเสนอแนะ | ลบไฟล์ หรือรัน `git reset --hard` / force push | ใส่ secret/API key ลงในโค้ดที่ replicate ถึง Client |
| | แก้ `Structure.md` | สร้าง Remote นอก `src/shared/Net/` |

### 0.4 แผนที่ฟีเจอร์ (Structure.md → โค้ด)

| ระบบ | อ้างอิง | Service (planned) | โฟลเดอร์ |
|---|---|---|---|
| โลกและโซน 4 หมู่บ้าน | Structure §1 | `SpawnService`, `ChannelService` | `src/server/Services/` |
| มอนสเตอร์ 4 ประเภท + flock spawn | Structure §2 | `SpawnService`, `CombatService`, `LootService` | `src/server/Services/` |
| Shared Rigging & Ragdoll | Structure §3 | `SpawnService`, `CombatService` | `src/server/Services/` + `src/client/` (VFX) |
| Damage Cap (ZoneCap, Diminishing Returns) | Structure §3 · BALANCE §2.2.4 | `CombatService` | `src/server/Services/` |
| Stats: Primary (HP/MP/Stamina) + Secondary (Health/Breath/Strength) + Stamina system | Structure §6 · BALANCE §2.1 | `StatsService` | `src/server/Services/` |
| Gear Score, Base Damage, Crit, Hit Chance (สกิล + อุปกรณ์) | Structure §6 · BALANCE §2.2 | `StatsService`, `CombatService` | `src/server/Services/` |
| Guild / Faction | Structure §4 | `GuildService` | `src/server/Services/` |
| Validation & Anti-Cheat | Structure §4 | `AntiCheatService` | `src/server/Services/` |
| Event & Scheduler | Structure §4 | `EventService` + `Core/Scheduler` | `src/server/Services/` |
| Admin Tools & Economy Logging | Structure §4 | `AdminService`, `EconomyService` | `src/server/Services/` |
| Marketplace (ตลาดกลาง) | Structure §4 | `MarketplaceService` | `src/server/Services/` |
| Character Management | Structure §4 | `DataService`, `PlayerService`, `StateSyncService` | `src/server/Services/` |
| Session / Channel Management | Structure §4 | `ChannelService` | `src/server/Services/` |
| Storage & Inventory 4 ประเภท | Structure §5 | `InventoryService`, `EnchantService` | `src/server/Services/` |
| Auto-Potion / Pets / Fairy | AGENT §2.5 | `AutoPotionService`, `PetService`, `FairyService` | `src/server/Services/` |

> ชื่อ Service ทั้งหมดถูกประกาศไว้ใน `docs/INTERFACES.md §1.2` แล้ว — **ห้ามสร้างชื่ออื่นซ้ำ** · Service ที่มีโค้ดแล้วและ API ดู `docs/INTERFACES.md §1.3`

---

## 1. กฎเหล็กสถาปัตยกรรม (Core Principles)

1. **Server Authority 100%:** การคำนวณดาเมจ, การดรอปไอเทม, เงินตรา, สเตตัส, และการกระทำทั้งหมดต้องถูกตรวจสอบและตัดสินใจฝั่ง Server เท่านั้น ห้ามเชื่อข้อมูลจาก Client
2. **Closed Economy (No P2P Trade):** ห้ามสร้างระบบแลกเปลี่ยนไอเทมโดยตรงระหว่างผู้เล่น (Player-to-Player Trade) การซื้อขายทั้งหมดต้องผ่านระบบ **Marketplace (ตลาดกลาง)** เท่านั้น
3. **Performance First:** ใช้โครงสร้าง Shared Rigging และ Ragdoll สำหรับมอนสเตอร์ เพื่อลดภาระหน่วยความจำและแอนิเมชันฝั่ง Client/Server
4. **No Passive HP/MP Regen:** ห้ามใส่ระบบฟื้นฟูเลือดหรือมานาอัตโนมัติเมื่ออยู่นอกการต่อสู้ ผู้เล่นต้องพึ่งพายาผ่านระบบ **Auto-Potion** เท่านั้น
5. **Source of Truth คือไฟล์ใน repo ไม่ใช่ Studio:** โค้ดทุกบรรทัดต้องอยู่ใน `src/` และ sync ผ่าน Rojo — สิ่งที่แก้ใน Studio โดยไม่ mirror กลับมาจะถือว่าสูญหาย
6. **ห้าม Hardcode ตัวเลข Balance:** ตัวเลขเศรษฐกิจ/การต่อสู้/การดรอป ต้องอยู่ใน `src/shared/Config/` ที่ตรงกับ `docs/BALANCE.md` เท่านั้น
7. **ทุกธุรกรรมต้อง Idempotent:** การเปลี่ยนเงินหรือเจ้าของไอเทมต้องทำผ่าน transaction ที่มี ID ฝั่ง Server และรันซ้ำได้โดยไม่เกิดผลซ้ำ — ต้องยึดหลักนี้แม้ระบบยังไม่รองรับ retry (กัน dupe ตั้งแต่ต้น)
8. **Free-to-Play Viable:** ผู้เล่นที่ไม่จ่ายเงินต้องเข้าถึง stat และค่าดาเมจทั้งหมดได้ผ่านการเล่นปกติ (เลเวล, ค่าเสริม, สกิล, Gear Score) — ห้ามขาย power แบบ exclusive ด้วยเงินจริง; ของใน Dev Shop ต้องมีเส้นทางฟรีหรือเป็นความสะดวกที่ไม่ทำให้เสียสมดุล

---

## 2. ระบบเกมหลัก (Game Systems Spec)

> รายละเอียดเชิงออกแบบอยู่ใน **`Structure.md`** — หัวข้อนี้สรุป "สิ่งที่โค้ดต้องทำได้" และต้องไม่ขัดกับ Structure.md

### 2.1 โลกและโซน (Structure.md §1)

- **เมืองแรก (เมืองที่ 1):** เมืองหลวงริมทะเล (Coastal Capital) — ศูนย์กลางการค้าและการเดินทาง มีท่าเรือและตลาดกลาง — พื้นที่ปลอดภัย (safe zone) — ร่วมกับ **4 หมู่บ้านบริวาร** รวมเป็นเลเวล **1–20**:

| หมู่บ้าน | ช่วงเลเวล | ธีม |
|---|---|---|
| หมู่บ้านชาวประมงเหนือ | 1–5 | โซนประมงและชายฝั่ง |
| หมู่บ้านเกษตรกรรมตะวันออก | 5–10 | แปลงเกษตรและทุ่งหญ้า |
| หมู่บ้านเหมืองแร่ใต้ | 10–15 | ภูเขาและถ้ำหิน |
| หมู่บ้านป่าโบราณตะวันตก | 15–20 | ป่าทึบและซากโบราณสถาน |

- **เมืองที่ 2–6 (แผนอนาคต):** เมืองละ 10 เลเวล → 21–30, 31–40, 41–50, 51–60, 61–70 (ชื่อ/ธีม TBD)
- **เลเวลสูงสุดของเกม:** 70 · การอัปเลเวลให้เฉพาะ **HP, MP, Stamina** — ไม่ได้ให้ค่าดาเมจ และไม่ได้ให้ค่าเสริม (ค่าเสริมอัปจากกิจกรรม) · ค่าดาเมจมาจากการอัปสกิล + Gear Score เท่านั้น (ดู §2.2)
- ตัวเลข EXP/เลเวลทั้งหมดดู `docs/BALANCE.md §1–§1.2`

### 2.2 ระบบค่าสถานะ มอนสเตอร์ และการต่อสู้ (Structure.md §2–§3, §6)

- **Primary Stats (จากเลเวลอัปเท่านั้น — ห้ามให้ค่าดาเมจ):** HP, MP, Stamina (base Lv.1 + growth ต่อเลเวล — ตัวเลขใน `docs/BALANCE.md §2.1.1`)
  - HP/MP **ไม่มี passive regen** (กฎข้อ 4) · Stamina ฟื้นอัตโนมัติเมื่อไม่ได้ใช้
- **Secondary Stats (ไม่ได้มาจากเลเวลอัป — อัปจากกิจกรรม):** สุขภาพ (กินอาหาร → +Max HP และ +Max MP), ลมหายใจ (วิ่ง/เดิน → +Max Stamina), กำลัง (แบกของเดิน → +Max Weight) — Max Lv.50 ต่อ stat · สูตร conversion ใน `docs/BALANCE.md §2.1.2–§2.1.3`
- **สายฟรี:** stat และค่าดาเมจทั้งหมดต้องเข้าถึงได้ด้วยการเล่นปกติ — ดู AGENT §1 ข้อ 8
- **ค่าดาเมจ:** ได้จาก **การอัปสกิล** และ **Gear Score (อุปกรณ์)** เท่านั้น
- **Combat formulas (LOCKED — `docs/BALANCE.md §2.2`):**
  - Gear Score = `AP + DP` · Base Damage = `max(1, EffectiveAP - DP × 0.65) × SkillMultiplier`
  - Crit Rate = `min(80, CritScore / (CritScore + 250) × 100)` · Crit Multiplier = `1.50 + BonusCritDamage`
  - Hit Chance = `clamp(85 + (Accuracy - Evasion) × 0.25, 50, 100)`
- **Damage Cap (ZoneCap / Diminishing Returns):** ถ้า `AP > ZoneCap` → `EffectiveAP = ZoneCap + (AP - ZoneCap) × 0.30` แล้วใช้ `EffectiveAP` ในสูตร Base Damage — `ZoneCap` ต่อโซน = TBD (`docs/BALANCE.md §2.2.4`)
- **Stamina (สตามิน่า):** ใช้วิ่ง (Sprint 65/s), Dodge/Dash (150/ครั้ง), Jump (50/ครั้ง), สกิลเคลื่อนที่ (100–250/ครั้งตามระยะทาง) · regen 120/s (ยืน/เดิน), 40/s (ขณะโจมตีปกติ), delay 0.8 วิ หลังหยุดใช้ · Exhausted ถ้าเหลือ 0 → วิ่ง/แดชไม่ได้จนกว่าจะเกิน 20% ของ Max Stamina · **Server ต้องเป็นผู้หัก/ฟื้น Stamina และตรวจสอบ** (ดู §8) — รายละเอียด `docs/BALANCE.md §2.1.4`
- **Monster Archetypes:** Melee, Ranged, Support/Control, Mini-Boss — โซนละ 3–4 ชนิด
- **Spawn Grouping:** มอนสเตอร์ต้องเกิดเป็นกลุ่ม (Flock/Pack) เพื่อรองรับการฟาร์มแบบ AoE
- **Shared Rigging & Ragdoll:** ใช้ Rig ร่วมกันระหว่างมอนสเตอร์ชนิดเดียวกัน + Ragdoll — ห้ามสร้าง Rig/แอนิเมชันซ้ำต่อตัว
- **Asset Strategy:** ใช้การปรับแต่ง Template หรือ Base Rig ฟรีจาก Roblox Marketplace เป็นหลัก
- ตัวเลขค่าสถานะ/การต่อสู้ทั้งหมดดู `docs/BALANCE.md §2.1–§2.2`

### 2.3 ระบบหลักฝั่งเซิร์ฟเวอร์ (Structure.md §4)

- **Channel Handling:** รองรับระบบแบ่ง **10 Channel** (Normal, Free PK, Season) พร้อมระบบ **Safe Transition** ป้องกันอาการ Rollback เมื่อย้าย Channel หรือ Logout
- **Character Management:**
  - **Data Persistence:** บันทึกเลเวล, สเตตัส, ค่า Karma, และไอเทมอย่างปลอดภัย
  - **State Sync:** ซิงค์สถานะข้าม Channel/Server ให้ตรงกันตลอดเวลา (ผ่าน `StateSyncService` — รายละเอียดกลไกใน AGENT §6)
- **Guild & Faction System:** รองรับการสร้างกิลด์, จัดการยศ/สิทธิ์, การร่วมมือระหว่างผู้เล่น และการแบ่งฝ่าย
- **Anti-Cheat & Economy Logging:** มีโมดูล Validation ฝั่งเซิร์ฟเวอร์ และบันทึกประวัติการไหลเวียนของเงินตราและไอเทมทั้งหมด
- **Event & Scheduler Manager:** บริหารกิจกรรมตามช่วงเวลา อีเวนต์รายวัน/รายสัปดาห์ ตารางการเกิดมอนสเตอร์พิเศษ/บอส และการเปิด-ปิดคอนเทนต์อัตโนมัติ
- **Admin Tools & Economy Logging:** เครื่องมือสำหรับทีมงาน — **ทุก action ของ Admin ต้องถูกบันทึกใน ledger และตรวจสอบย้อนหลังได้**
- **Marketplace:** ซื้อขายผ่านตลาดกลางเท่านั้น (ไม่มี P2P Trade)

### 2.4 คลังและกระเป๋า 4 ประเภท (Structure.md §5 + AGENT §1 ข้อ 2)

| ที่เก็บ | แชร์ข้ามตัวละคร | จำกัดช่อง | จำกัดน้ำหนัก | ซื้อเพิ่ม (Dev Shop) | เก็บอะไรได้ |
|---|---|---|---|---|---|
| **Town Storage** | ทุกตัวในบัญชี | ✅ (TBD) | ✅ (TBD) | TBD | ไอเทมทั่วไป |
| **Character Inventory** | ❌ | ✅ (TBD) | ✅ (TBD) | ✅ | ไอเทมทั่วไป |
| **Family Inventory** | ระดับตระกูล | ✅ (TBD) | ✅ (TBD) | ✅ | ไอเทมทั่วไป |
| **Enchant Inventory** | — | **ไม่จำกัด** | **ไม่จำกัด** | — | **เฉพาะไอเทมและวัตถุดิบประเภท Enchantment** |

> ค่าตัวเลขทั้งหมด (ช่อง/น้ำหนัก/ราคา) อยู่ใน `docs/BALANCE.md §6` — ห้ามใส่ค่าจริงในโค้ดโดยไม่อ้าง BALANCE

### 2.5 Auto-Potion, สัตว์เลี้ยง และแฟรี่ (Structure.md §5)

- **Auto-Potion:** ผู้เล่นตั้งค่าเปอร์เซ็นต์ HP/MP เพื่อกดยาอัตโนมัติได้ (ไม่มี Passive Regen — AGENT §1 ข้อ 4)
- **Pets (สัตว์เลี้ยง):**
  - อัญเชิญใช้งานพร้อมกันได้สูงสุด **3 ตัว**
  - แบ่งบทบาทชัดเจน 3 แบบ:
    1. ลากมอนสเตอร์ (Aggro Monster)
    2. เบิ้ลผลผลิตจากการเก็บเกี่ยว (Gathering Double Drop)
    3. ตรวจจับผู้เล่นหัวแดง (Karma ติดลบ) หรือผู้ที่เปิด Free PK
  - มีระบบสุ่ม **Tier 1–4**
- **Fairy (แฟรี่):**
  - ใช้งานได้ **1 ตัว** เท่านั้น
  - ทำหน้าที่หลักคือควบคุมระบบ **Auto-Potion**
  - สกิลเสริมจะปลดล็อกและสุ่มระดับความสามารถตั้งแต่ **ระดับ 1–5**

### 2.6 ตัวเลขทั้งหมด

ค่าใดที่ยังไม่ตัดสินใจจะถูก mark ว่า `TBD` ใน `docs/BALANCE.md` — **ห้าม Agent เดาค่าเอง** ให้ถามก่อนแล้วค่อยเติมพร้อมเปลี่ยนสถานะเป็น `LOCKED`

---

## 3. Source of Truth, Repo Layout & Rojo

### 3.1 โครงสร้าง repository

```
C:\Roblox_Dev\
├── AGENT.md                  # ไฟล์นี้
├── Structure.md              # design doc (ห้าม Agent แก้เอง)
├── docs/
│   ├── INTERFACES.md         # สัญญา interface
│   └── BALANCE.md            # ตัวเลขทั้งหมด
├── default.project.json      # Rojo mapping
├── rokit.toml                # toolchain
├── selene.toml / stylua.toml / .luaurc
├── .gitignore
└── src/
    ├── server/               # → ServerScriptService.Server   (init.server.luau + Core/ + Services/)
    ├── client/               # → StarterPlayer.StarterPlayerScripts.Client (init.client.luau + Controllers/ + UI/)
    ├── shared/               # → ReplicatedStorage.Shared       (Config/ Net/ Types/ Util/)
    └── tests/                # test runner (ไม่ถูก sync เข้าเกม)
```

### 3.2 การ map path → Roblox instance (จาก `default.project.json`)

| ไฟล์ใน repo | Roblox instance |
|---|---|
| `src/server/init.server.luau` | `ServerScriptService.Server` (Script) |
| `src/server/Services/<X>.luau` | `ServerScriptService.Server.Services.<X>` (ModuleScript) |
| `src/server/Core/<X>.luau` | `ServerScriptService.Server.Core.<X>` (ModuleScript) |
| `src/client/init.client.luau` | `StarterPlayer.StarterPlayerScripts.Client` (LocalScript) |
| `src/client/Controllers/<X>.luau` | `StarterPlayer.StarterPlayerScripts.Client.Controllers.<X>` |
| `src/shared/Config/<X>.luau` | `ReplicatedStorage.Shared.Config.<X>` |
| `src/shared/Net/<X>.luau` | `ReplicatedStorage.Shared.Net.<X>` |

### 3.3 กฎ

- **ห้ามสร้าง/แก้ script ถาวรใน Studio** — ถ้าจำเป็นต้องทดลอง ให้ย้ายลง `src/` และ sync ผ่าน Rojo ทันที
- `Place1.rbxl` เป็นเพียง container สำหรับเปิดเล่น — ถูก ignore ใน `.gitignore` ไม่ใช่ source of truth
- ห้าม commit secret (API key, token) — secret ฝั่ง server เก็บใน `ServerStorage` หรือ `src/server/Config/` ที่ไม่ replicate
- ทุก commit ต้องผ่าน `selene` และ `stylua --check` (ถ้ามีเครื่องมือ — ดู §14.2)

### 3.4 คำสั่งที่ใช้บ่อย

| งาน | คำสั่ง |
|---|---|
| sync ไป Studio | `rojo serve` (แล้วกด Connect ใน Studio) |
| build เป็น place | `rojo build -o build.rbxl` |
| lint | `selene src` |
| format | `stylua src` |
| format check | `stylua --check src` |

---

## 4. Naming & Code Style (Luau)

- **Language:** ใช้ **Luau** พร้อม Type Checking (`--!strict`) ใน ModuleScript สำคัญทั้งหมด
- **Naming**

| ประเภท | รูปแบบ | ตัวอย่าง |
|---|---|---|
| Module / Service / Controller | PascalCase ตรงกับชื่อไฟล์ | `EconomyService.luau`, `InventoryController.luau` |
| ฟังก์ชัน (method/export) | PascalCase | `EconomyService.AddGold(...)` |
| ฟังก์ชัน/local/ฟิลด์ | camelCase | `computeDamage`, `sessionLock` |
| ค่าคงที่ | UPPER_SNAKE | `MAX_PET_SLOTS = 3` |
| Type alias | PascalCase | `PlayerData`, `Transaction` |
| Remote | `<Domain>:<Action>` | `Inventory:MoveItem` |

- **โครงสร้าง service:** `ServerScriptService` → โลจิกหลัก, DataStore, Anti-Cheat, Marketplace, Spawn Manager · `ReplicatedStorage` → Shared Modules, Configs, RemoteEvents/RemoteFunctions · `StarterPlayerScripts` → UI, Input, Camera, VFX
- **1 module 1 หน้าที่** — ไฟล์ยาวเกิน ~300 บรรทัดให้แยกโมดูล; ห้ามมี "God module"
- **ห้าม magic number** — ใช้ `src/shared/Config/` (ดู AGENT §1 ข้อ 6)
- **ห้าม `wait()` / `spawn()` / `delay()`** — ใช้ `task.wait` / `task.spawn` / `Scheduler` (§9)
- **ห้าม Service เก็บ state ข้าม service** — เข้าถึงกันผ่าน `ServiceRegistry.get("ชื่อ")` เท่านั้น
- **ห้าม `require` Service อื่นตอน top-level** — กัน circular dependency (INTERFACES §1 S2)
- **ห้าม `Instance.new` ใน loop** — clone จาก template หรือใช้ pooling (§9)
- **คอมเมนต์:** อธิบาย "ทำไม" ไม่ใช่ "อะไร" — logic ซับซ้อน (สูตรดาเมจ, Gear Score, Pity/Fail Stack, ledger) **ต้อง**มีคอมเมนต์
- **Error handling:** ใช้ `error()` เฉพาะ programmer error; ข้อผิดพลาดจากผู้ใช้ให้ reject เงียบ ๆ + log ผ่าน `AntiCheatService` (§11)
- ต้องผ่าน `selene` และ `stylua` ทุกไฟล์

---

## 5. Networking Contract

> รายละเอียด payload ทั้งหมดอยู่ใน **`docs/INTERFACES.md §3`**

- **ทุก `RemoteEvent` และ `RemoteFunction` ต้องมี Rate Limit (Debounce) และ Sanity Check** (ระยะทาง, คูลดาวน์, สถานะตัวละคร, จำนวนเงิน/ไอเทม)
- **declaration point เดียว:** remote ทุกตัวถูกสร้างจาก `src/shared/Net/Remotes.luau` (**implemented** — `Remotes.CreateAll()` โดย `RemoteService:Init`) — ห้ามสร้าง Remote ใน Service หรือใน Studio
- **Envelope:** ทุก payload ต้องมี `v` (schema version) — ดู INTERFACES §3.2
- **Payload limit:** ≤ 1 KB ต่อ call (ยกเว้นระบุใน INTERFACES); ห้ามส่ง inventory ทั้งก้อนทุกเฟรม — ใช้ delta event
- **State เล็ก ๆ** (HP%, cooldown) ใช้ Attributes หรือ ValueObject; **state ใหญ่** ใช้ RemoteEvent + delta
- **RemoteFunction** ใช้เฉพาะเมื่อ client ต้องรอผลจริง ๆ เท่านั้น — ที่เหลือใช้ RemoteEvent + response event
- **rate limit registry:** ค่าอยู่ใน `docs/BALANCE.md §12` (`Balance.Net.RATE_LIMITS`) · core v1 ใช้ `src/shared/Net/RateLimiter.luau` (token bucket ต่อผู้เล่นต่อ remote) ผ่าน `RemoteService` — เมื่อทำ `AntiCheatService` (planned) ให้ย้าย registry/validation กลางไปที่นั่นโดยไม่เปลี่ยน payload
- **Validation ฝั่ง server ต้องทำก่อนอ่านค่าจาก client เสมอ** — ตรวจชนิดข้อมูล ช่วงค่า และ ownership (INTERFACES §3.3)
- ห้ามยิง event ไปทั้งเซิร์ฟเวอร์ถ้าเป้าหมายคือผู้เล่นคนเดียว (`FireClient` / `FireAllClients` ให้ถูกต้อง)

---

## 6. Data & Persistence

- **ใช้ Session Locking เสมอ** เมื่อโหลด/บันทึกข้อมูลผู้เล่น เพื่อป้องกันการ Dupe ไอเทมจากการสลับ Channel เร็ว ๆ
- **Persistence (core v1):** ใช้ **`DataService`** เป็นที่เดียวที่แตะ `DataStore` — ห่อ DataStore ด้วย session lock (`UpdateAsync` + token + TTL), backup 1 ชุด, retry, autosave รายคาบ และ `BindToClose` · Service อื่นห้ามแตะ `DataStore` ตรง ๆ · Studio ใช้ in-memory profile เป็นค่าเริ่มต้น (ตั้ง `USE_DATASTORE_IN_STUDIO = true` เพื่อทดสอบ DataStore)
- **การเปลี่ยนไปใช้ ProfileStore/ProfileService:** ต้องขออนุมัติ dependency ก่อน (AGENT §0.3) แล้วเปลี่ยนเฉพาะภายใน `DataService` โดยไม่ให้ Service อื่นรู้
- **Schema versioning:** ทุกการแก้ `PlayerData` ต้อง bump `schemaVersion` + เพิ่ม `migrations[oldVersion]` (ดู `docs/INTERFACES.md §4`)
- **Autosave** ตามรอบเวลา (ไม่บันทึกทุกครั้งที่ action) + บันทึกตอนผู้เล่นออก และ `game:BindToClose` โดยมี timeout
- **Retry + backup:** save ล้มเหลวต้อง retry และเก็บ backup ไว้ 1 ชุดก่อนเขียนทับ
- **ห้าม yield ข้ามขอบเขต lock** — งานที่ใช้เวลานาน (เช่น HTTP) ห้ามทำขณะถือ session lock
- **State Sync ข้าม Channel:** ต้องซิงก์สถานะผ่าน `StateSyncService` (planned) โดยใช้ **MessagingService** เป็นช่องทางหลัก และ **MemoryStore/DataStore เป็นแหล่งความจริงเดียว** — ห้ามให้แต่ละ server ถือ state ที่ขัดกันเอง
- ห้ามใช้ Value instance เป็นแหล่งความจริงของข้อมูลผู้เล่น — เป็นเพียง view
- **Safe Transition (Channel/Logout):** บันทึกข้อมูล + ปล่อย lock ให้เสร็จก่อนย้ายผู้เล่น — ห้ามย้ายระหว่างที่ยังมี transaction ค้าง

---

## 7. Economy Integrity

> รูปแบบ record ทั้งหมดอยู่ใน **`docs/INTERFACES.md §5`**

- **เงินตราเป็น integer เท่านั้น** — ห้ามใช้ float; ปฏิเสธค่าติดลบ/NaN/ไม่ใช่จำนวนเต็มที่ boundary
- **ทุกการเปลี่ยน `gold` หรือเจ้าของไอเทมต้องผ่าน `EconomyService`** — ห้ามแก้ `playerData.gold` ตรง ๆ
- **Ledger แบบ append-only:** ห้ามแก้/ลบ record; ทุก record มี `id` (Server GUID), `type`, `actorId`, `amount`, `ts`
- **Idempotency:** ทุก transaction รับ idempotency key (เช่น `requestId` จาก client หรือ server สร้าง) — ประมวลผลซ้ำต้องไม่เพิ่มเงิน/ไอเทมซ้ำ
- **Item UID:** ทุกไอเทมที่ผู้เล่นถืออยู่มี UID ที่ Server สร้าง — Client ส่งได้แค่ UID ไม่ใช่ข้อมูลไอเทม
- **Marketplace ต้องใช้ escrow:** ไอเทมต้องถูกถอดออกจากเจ้าของเดิมเข้ากองกลางก่อน listing; การซื้อต้องเป็น atomic (ตัดเงินผู้ซื้อ → ปล่อยไอเทม → โอนเงินผู้ขาย − ค่าธรรมเนียม) หรือย้อนกลับทั้งหมด
- **ห้ามยอดติดลบ:** ตรวจยอดคงเหลือก่อนตัดทุกครั้ง; `assert` ถ้าไม่พอ
- **Faucet/Sink:** ทุกแหล่งเงินเข้า-ออกต้องถูกจดใน `docs/BALANCE.md §5` ก่อน implement
- **Admin action:** ทุกการให้/ถอดเงินหรือไอเทมต้องเป็น transaction ประเภท `Admin*` พร้อมระบุตัวผู้ทำ

---

## 8. Anti-Cheat & Trust Boundary

**Client ไม่น่าเชื่อถือเลย** — ทุกค่าที่มาจาก Client ต้องถูกตรวจสอบใหม่ฝั่ง Server

| ข้อมูล | เชื่อ Client ได้ไหม | Server ต้องตรวจอะไร |
|---|---|---|
| ตำแหน่ง/ความเร็วตัวละคร | ❌ | ระยะทางจากตำแหน่งล่าสุดที่ยอมรับ, ความเร็วสูงสุด, teleport ผิดปกติ |
| ดาเมจ/ผลการโจมตี | ❌ | คำนวณใหม่ฝั่ง server: คูลดาวน์, ระยะ, สถานะ, ค่า stat |
| คูลดาวน์/ค่ายา | ❌ | นับเวลาเองฝั่ง server |
| จำนวน/UID ไอเทม | ❌ | ตรวจ ownership ใน inventory ของผู้เล่น |
| เงิน/ราคา | ❌ | ตรวจยอดคงเหลือและราคาอ้างอิงฝั่ง server |
| การตั้งค่า Auto-Potion | ⚠️ รับได้เฉพาะตัวเลข 0–100 | ตรวจ range + บังคับคูลดาวน์/สต็อกยาฝั่ง server |
| สถานะ pet/fairy | ❌ | ตรวจจำนวนที่อัญเชิญ, tier, บทบาท |
| ข้อความแชท/ชื่อ | ❌ | filter ก่อนแสดง (ดู §13) |

**กฎ**
- ทุก remote ผ่าน `AntiCheatService` — validation ล้มเหลว → reject เงียบ ๆ + log (ห้าม auto-ban เด็ดขาดเดี่ยว ๆ ต้องมีหลักฐาน/log)
- ห้าม `loadstring`, ห้าม `require(HttpService...)`, ห้ามใช้โค้ดจากภายนอกที่ไม่ได้ review
- Secret/โค้ด server-only ห้ามถูกส่งไป Client และห้ามอยู่ใน `ReplicatedStorage`
- ข้อผิดพลาดฝั่ง server ห้ามหลุดไปถึง client เป็น stack trace
- ตรวจ `Rate Limit` ทุก remote ต่อผู้เล่น (ค่าใน `docs/BALANCE.md §12`)
- Client-side anti-cheat/obfuscation เป็นเพียงสิ่งเสริม — ห้ามพึ่งพาเป็นการตัดสินใจ

---

## 9. Performance Budget

**เป้าหมาย:** server tick ต้องไม่เกิน 50% ของจังหวะ Heartbeat และผู้เล่นต้องได้ 60 FPS โดยรวม

| ตัวชี้วัด | งบประมาณ | วัดด้วย |
|---|---|---|
| Server Heartbeat processing (p95) | ≤ 8 ms | MicroProfiler / `stats()` |
| Client frame time | ≤ 16.6 ms (60 FPS) | MicroProfiler |
| Network ต่อผู้เล่น | เฉลี่ย ≤ 15 KB/s, peak ≤ 50 KB/s | `stats().Network` |
| Remote calls | ≤ 10 ครั้ง/วินาที/ผู้เล่น | AntiCheat metrics |
| Server memory | ≤ 3 GB | `stats().Memory` |
| Part ใน Streaming radius | ≤ 20,000 | Streaming / MicroProfiler |
| Animation instances | ใช้ Rig ร่วมกัน (แชร์ชุดเดียว) | นับใน Explorer/MicroProfiler |

*(ตัวเลขในตารางนี้เป็น engineering budget ที่ปรับได้เมื่อมีข้อมูลจริง — แต่การเพิ่มงบต้องระบุเหตุผลใน commit)*

**กฎ**
- **Scheduler เดียว:** ทุกงานเป็นคาบเวลาต้องใช้ `Scheduler.every(interval, callback)` — **ห้าม**สร้าง `RunService.Heartbeat`/`while true do task.wait() end` ต่อ entity หรือต่อมอนสเตอร์
- **Object pooling** สำหรับ projectile/VFX/ส่วนที่เกิดบ่อย; หลีกเลี่ยง `Debris`
- **StreamingEnabled:** เปิดใช้กับโลก — โหลดเฉพาะพื้นที่ใกล้ผู้เล่น
- **Distance-based activation:** มอนสเตอร์ไกลผู้เล่นไม่ควร tick AI เต็มอัตรา (LOD)
- **ห้าม `Instance.new` ใน loop** หรือในฟังก์ชันที่ถูกเรียกบ่อย
- **Shared Rigging & Ragdoll:** ใช้ Rig และ animation track ชุดเดียวกันระหว่างมอนสเตอร์ชนิดเดียวกัน — ห้ามโหลดซ้ำต่อตัว
- **Measure before optimize** — profile ก่อนแก้; เก็บหลักฐานก่อน/หลังเมื่ออ้างว่าดีขึ้น

---

## 10. Testing & Definition of Done

### 10.1 Test

- test อยู่ที่ `src/tests/` (ไม่ถูก sync เข้าเกม — ถูก ignore ใน `default.project.json`)
- **Test runner ปัจจุบัน:** Lune runner `lune run src/tests/run_all.luau` + ไฟล์ `<ชื่อ>.spec.luau` (ไม่ต้องเพิ่ม dependency) — ถ้าจะเปลี่ยนไปใช้ TestEZ/Jest-Lua ต้องขออนุมัติ dependency ก่อน (AGENT §0.3)
- **ต้องมี unit test** สำหรับ logic บริสุทธิ์: สูตรดาเมจ, Gear Score, Stamina, Progression, Stats conversion, Rate Limiter, Migration, Economy transaction, Loot table
- test ต้องรันได้โดยไม่ต้องเปิด Studio (ถ้าเป็นไปได้) หรือใช้ `run-in-roblox` ใน CI

### 10.2 Definition of Done (ทุกงานต้องผ่านทุกข้อ)

- [ ] โค้ดอยู่ใต้ `src/` ตาม mapping ใน §3.2 และไม่ขัดกับ `Structure.md`
- [ ] `--!strict` ผ่าน ไม่มี type error
- [ ] `selene` และ `stylua --check` ผ่าน
- [ ] ผ่าน test ที่เกี่ยวข้อง + มี test ใหม่สำหรับ logic ที่เพิ่ม
- [ ] Validation ฝั่ง server + rate limit ครบสำหรับ remote ที่เพิ่ม/แก้
- [ ] Economy log / ledger ถูกเรียกถ้างานเกี่ยวกับเงินหรือไอเทม (§7)
- [ ] ตัวเลข balance อ้างอิง `docs/BALANCE.md` — ไม่มี magic number
- [ ] Interface เปลี่ยน → อัปเดต `docs/INTERFACES.md` ใน commit เดียวกันแล้ว
- [ ] คอมเมนต์อธิบาย logic ซับซ้อน
- [ ] รายงานสรุปท้ายงาน: ไฟล์ที่แก้, สิ่งที่ทดสอบ, สิ่งที่ยัง `TBD`

---

## 11. Logging & Observability

- **ห้ามเรียก `print`/`warn` ตรง ๆ ในโค้ดธุรกิจ** — ใช้ `Logger.scope("<ชื่อ>")` จาก `src/server/Core/Logger.luau` เท่านั้น (Logger เป็นที่เดียวที่เรียก print ได้)
- ระดับ log: `info` (เหตุการณ์ปกติ), `warn` (ผิดปกติแต่กู้ได้), `error` (ผิดพลาดจริง)
- fields ต้องเป็นข้อมูลสั้น ๆ: `{ playerId = 123, itemUid = "..." }` — **ห้าม log secret, token, ข้อมูลส่วนตัวเกินจำเป็น**
- **Economy log บังคับ:** ทุกการเคลื่อนไหวของเงิน/ไอเทมต้องถูกบันทึกใน ledger (§7)
- **Admin log บังคับ:** ทุก action ของ AdminService
- Client log ไม่ใช่หลักฐานด้านความปลอดภัย — ใช้เพื่อ debug เท่านั้น
- `error()` ใช้เฉพาะ programmer error; ข้อผิดพลาดจากผู้ใช้ใช้ warn/return แทน

---

## 12. Git & Multi-Agent Workflow

เมื่อทำงานผ่าน Shared Volume ใน Docker Pipeline ให้แต่ละ Agent ยึดขอบเขตหน้าที่ดังนี้:

- **Do Not Break Interfaces:** ห้ามเปลี่ยนชื่อฟังก์ชัน, พารามิเตอร์ หรือโครงสร้างข้อมูลใน `ReplicatedStorage` โดยไม่แจ้งหรืออัปเดตใน ไฟล์เอกสารกลาง (`docs/INTERFACES.md`)
- **Atomic Changes:** แก้ไขโค้ดทีละโมดูลตามขอบเขตที่ได้รับมอบหมาย และเขียนคอมเมนต์อธิบาย Logic ที่ซับซ้อน (เช่น สูตรดาเมจ / Gear Score หรือเงื่อนไข Pity/Fail Stack)
- **Validation First:** ทุกครั้งที่สร้างฟีเจอร์ใหม่เกี่ยวกับไอเทมหรือเงินตรา ต้องเขียนส่วนตรวจสอบฝั่ง Server และ Economy Log ควบคู่ไปด้วยเสมอ
- **Commit message:** `<type>(<scope>): <สรุป>` เช่น `feat(EconomyService): add ledger transaction`, `fix(SpawnService): ...`, `docs: update INTERFACES`, `interface: add Marketplace remote`
- **1 งาน = 1 branch:** `agent/<ชื่อ>/<งาน>` — ห้าม push ตรงเข้า `main`
- **Branch protection:** `main` คือ deployable — merge ผ่าน PR/review เท่านั้น
- **ห้ามย้อนงานของ Agent อื่น** — เช็ก `git status` / `git diff` ก่อนแก้เสมอ; ถ้าไฟล์นั้นมีงานคนอื่นค้างอยู่ให้แจ้ง ไม่ทับ
- **Destructive commands** (`git reset --hard`, force push, ลบไฟล์) ต้องขออนุญาตก่อน
- **Handoff:** จบงานต้องรายงาน สิ่งที่ทำ / ไฟล์ที่แก้ / สิ่งที่ยังค้าง + อัปเดตเอกสารกลางถ้า interface เปลี่ยน

---

## 13. Roblox Policy Compliance

- **Dev Shop / การเงิน:** ต้องใช้ API ของ Roblox (`MarketplaceService`, `ProcessReceipt` แบบ idempotent) เท่านั้น — ห้ามรับชำระเงินนอกแพลตฟอร์ม
- **ไอเทมสุ่มที่มีค่าใช้จ่ายจริง** (Pet Tier, Fairy skill, loot box): ต้องเปิดเผยอัตราโอกาสตามนโยบาย Roblox และอัตราต้องตรงกับ `docs/BALANCE.md`
- **Closed Economy:** โครงการไม่มี P2P trade อยู่แล้ว — ห้ามเพิ่มช่องทางโอน/แลกไอเทมระหว่างผู้เล่น
- **ข้อความจากผู้ใช้** (แชท, ชื่อ, ประกาศ) ต้องผ่านการ filter ของ Roblox ก่อนแสดง
- **โฆษณา/ลิงก์นอกเกม** ต้องเป็นไปตามนโยบาย Roblox
- **Age rating & content:** เนื้อหาและการแสดงผลต้องสอดคล้องกับเรตติ้งที่ตั้งไว้
- **ความเป็นส่วนตัว:** เก็บข้อมูลผู้เล่นเท่าที่จำเป็น; ห้าม log ข้อมูลส่วนตัวเกินจำเป็น
- นโยบาย Roblox เปลี่ยนแปลงได้ — ถ้าไม่แน่ใจให้ตรวจสอบก่อน implement

---

## 14. แผนที่ฟีเจอร์ & Quick Reference

### 14.1 สรุปการอ้างอิงข้ามเอกสาร

| เรื่อง | ดูที่ |
|---|---|
| โลก/โซน/มอนสเตอร์/ระบบเกม | `Structure.md` |
| กฎวิศวกรรมทั้งหมด | `AGENT.md` (ไฟล์นี้) |
| Service, Remote, Schema, Transaction | `docs/INTERFACES.md` |
| ตัวเลข balance ทั้งหมด | `docs/BALANCE.md` |
| Core API ที่มีโค้ดแล้ว | `docs/INTERFACES.md §1.1` + `src/server/Core/` |

### 14.2 คำสั่งที่ใช้บ่อย

| งาน | คำสั่ง (ต้องมี Rokit อยู่ใน PATH: `%USERPROFILE%\.rokit\bin`) |
|---|---|
| sync ไป Studio | `rojo serve` |
| build เป็น place | `rojo build -o build.rbxl` |
| lint | `selene src` |
| format | `stylua src` |
| format check | `stylua --check src` |
| รัน unit test (pure logic) | `lune run src/tests/run_all.luau` |
| ตรวจ type (luau-lsp) | `luau-lsp analyze --sourcemap=sourcemap.json src` (ต้องมี Roblox definitions + `rojo sourcemap` ก่อน) |
| สร้าง sourcemap | `rojo sourcemap default.project.json -o sourcemap.json` |

### 14.3 Checklist ก่อนส่งงาน (ย่อ)

ดูฉบับเต็มที่ §10.2 — สรุปสั้น: อยู่ใต้ `src/` → strict ผ่าน → selene/stylua ผ่าน → test ผ่าน → validation+rate limit ครบ → ledger ถูกเรียกถ้าเกี่ยวกับเงิน/ไอเทม → ไม่มี magic number → อัปเดต INTERFACES/BALANCE ถ้าเปลี่ยน → รายงานสรุปท้ายงาน

---

*เอกสารนี้เป็นฉบับ v2.2 — ปรับปรุงสถานะโค้ด (Core Services + Remote/Controller layer) และกฎ networking/persistence/testing ให้ตรงกับ repo
