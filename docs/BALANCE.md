# BALANCE.md — ตัวเลขสมดุลเกม (Single Source of Numbers)

> **วิธีปรับเกม** เปิด [GameConfig.luau](../src/shared/Config/GameConfig.luau) แก้ตัวเลขตามหน่วยและช่วงที่กำกับ แล้วเริ่มรอบทดสอบใหม่
> เช่น `DEATH_EXP_LOSS_PERCENT = 1` เสีย 1% ใส่ 0 เพื่อปิด ส่วนโอกาสดรอปใส่ 0–1 เช่น 0.05 คือ 5%

> **กฎเหล็ก:** ตัวเลขทั้งหมดของเกมต้องอยู่ในไฟล์นี้ (หรือ `src/shared/Config/*.luau` ที่ตรงกับไฟล์นี้) เท่านั้น
> **ห้าม Agent เดาค่าเอง** — ค่าไหนเป็น `TBD` แปลว่ายังไม่ตัดสินใจ ให้ **ถามก่อน** แล้วค่อยเติม
> เมื่อเติมค่าจริงแล้ว: เปลี่ยนสถานะเป็น `LOCKED` และอัปเดต `src/shared/Config/` ใน commit เดียวกัน

**สถานะเอกสาร:** v0.9 · **อัปเดตล่าสุด:** 2026-12-23

---

## 1. ความคืบหน้า (Progression)

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| เลเวลสูงสุด | 70 | LOCKED | เมืองแรก 1–20, เมืองที่ 2–6 เมืองละ 10 เลเวล (21–70) — ดู §1.1 |
| EXP จากมอนสเตอร์เลเวล L: `expFromMonster(L)` | `math.floor(10 × L^1.2 + 0.5)` | LOCKED | สูตรใน §1.2 |
| EXP ที่ต้องใช้เลื่อนเลเวล n → n+1: `expToNext(n)` | `15 × expFromMonster(n)` | LOCKED | = ฆ่ามอนสเตอร์เลเวลเดียวกัน 15 ตัว |
| เพดาน EXP ต่อวัน | ไม่จำกัด | LOCKED | ตามที่ผู้ใช้กำหนด |
| ค่า Stat ต่อเลเวล (HP / MP / Stamina) | Base Lv.1: HP 1,000 / MP 300 / Stamina 1,000 · +65 / +20 / +10 ต่อเลเวล | LOCKED | สูตรและค่าที่ Lv.70 ใน §2.1.1 — **ไม่ได้ให้ค่าดาเมจ** |
| ค่าเสริม (สุขภาพ / ลมหายใจ / กำลัง) | ไม่ได้มาจากการอัปเลเวล — อัปจากกิจกรรม (กินอาหาร / วิ่งเดิน / แบกของเดิน) | LOCKED | Max Lv.50 ต่อ stat (แยกเลเวลของแต่ละ stat) · สูตร conversion ใน §2.1.3 |
| สูตร Conversion (ค่าเสริม + ค่าต่อสู้) และ Stamina | ดู §2.1.3–§2.1.4 | LOCKED | Crit Rate, Hit Chance, Bonus HP/Stamina/Weight, regen/cost/Exhausted |
| แหล่งที่มาของค่าดาเมจ | การอัปสกิล + Gear Score เท่านั้น | LOCKED | ไม่ได้มาจากการอัปเลเวล/stat ต่อเลเวล · สูตรใน §2.2 |
| กติกา EXP เมื่อมอนสเตอร์เลเวลต่ำกว่าผู้เล่น | — | TBD | เช่น ลดหลั่นตามส่วนต่างเลเวล |

### 1.1 โซนและช่วงเลเวล (LOCKED — จาก Structure.md §1)

| โซน | ช่วงเลเวล | ธีม |
|---|---|---|
| **เมืองที่ 1: เมืองหลวงริมทะเล (Coastal Capital)** | เมืองปลอดภัย (จุดเริ่มต้น) | ศูนย์กลางการค้า/ท่าเรือ |
| หมู่บ้านชาวประมงเหนือ | 1–5 | ประมง/ชายฝั่ง |
| หมู่บ้านเกษตรกรรมตะวันออก | 5–10 | แปลงเกษตร/ทุ่งหญ้า |
| หมู่บ้านเหมืองแร่ใต้ | 10–15 | ภูเขา/ถ้ำหิน |
| หมู่บ้านป่าโบราณตะวันตก | 15–20 | ป่าทึบ/ซากโบราณสถาน |
| เมืองที่ 2 (TBD) | 21–30 | TBD |
| เมืองที่ 3 (TBD) | 31–40 | TBD |
| เมืองที่ 4 (TBD) | 41–50 | TBD |
| เมืองที่ 5 (TBD) | 51–60 | TBD |
| เมืองที่ 6 (TBD) | 61–70 | TBD |

> เมืองแรก (เมืองหลวง + 4 หมู่บ้าน) = เลเวล 1–20 · เมืองที่ 2–6 = เมืองละ 10 เลเวล ถึงเลเวลสูงสุด 70

### 1.2 สูตร EXP (LOCKED)

```lua
-- EXP ที่มอนสเตอร์เลเวล L (มอนสเตอร์ปกติ) ให้เมื่อฆ่า 1 ตัว
expFromMonster(L) = math.floor(10 * L^1.2 + 0.5)

-- EXP ที่ต้องใช้เลื่อนจากเลเวล n ไป n+1
expToNext(n) = 15 * expFromMonster(n)   -- = ฆ่ามอนสเตอร์เลเวลเดียวกัน 15 ตัว
```

- EXP รวมที่ต้องใช้ถึงเลเวล 70: **769,185**
- มอนสเตอร์ Archetype อื่น (Ranged / Support / Mini-Boss) และมอนสเตอร์ต่างเลเวล: **TBD** — ยังไม่กำหนดตัวคูณ
- ตารางตัวอย่าง (ค่าเต็มอยู่ใน `src/shared/Config/Balance.luau`):

| เลเวล L / n | `expFromMonster(L)` | `expToNext(n)` |
|---|---|---|
| 1 | 10 | 150 |
| 2 | 23 | 345 |
| 3 | 37 | 555 |
| 5 | 69 | 1,035 |
| 10 | 158 | 2,370 |
| 15 | 258 | 3,870 |
| 20 | 364 | 5,460 |
| 30 | 592 | 8,880 |
| 40 | 837 | 12,555 |
| 50 | 1,093 | 16,395 |
| 60 | 1,361 | 20,415 |
| 69 | 1,609 | 24,135 |
| 70 | 1,637 | — (เลเวลสูงสุด) |

### 1.3 โหนดเขตปลอดภัยและการเกิดใหม่ (`src/shared/Config/World.luau`) — PLACEHOLDER

> โหนดเขตปลอดภัยอยู่ใน `World.luau` (ไม่ใช่จุดเซฟ ไม่บันทึก ไม่ต้องปลดล็อก) · ปรับเวลาและจำนวนหินใน `GameConfig.luau`

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| โหนดเริ่มต้น (`START_NODE_ID`) | `coastal_capital` (เมืองหลวงริมทะเล) | PLACEHOLDER | เกิดเมื่อเข้าเกมครั้งแรก |
| โหนดทดสอบ (`World.NODES`) | 2 หมู่บ้าน (`coastal_capital`, `north_fishing_village`) + 2 เขตปลอดภัย (`east_outpost`, `west_outpost`) | PLACEHOLDER | ห่างขอบโซนมอน ≥ 10 studs |
| เวลารอเกิดจุดที่ตาย (`RESPAWN_WAIT_DEATH_POINT`) | 10 วินาที | PLACEHOLDER | ใช้ตำแหน่งยืนบนพื้นล่าสุดฝั่ง Server |
| ค่าเกิดจุดที่ตาย (`Items.REVIVE_ITEM_COUNT`) | หินคืนชีพ 1 ก้อน | PLACEHOLDER | ใช้จากกระเป๋าส่วนตัวเท่านั้น คืน EXP เท่าที่หักจริงในรอบนี้ (§10) |
| เวลารอเกิดเขตปลอดภัย / หมู่บ้าน | 3 วินาที | PLACEHOLDER | `RESPAWN_WAIT_SAFE_ZONE` / `RESPAWN_WAIT_VILLAGE` |
| หมดเวลาไม่เลือก (`RESPAWN_AUTO_TIMEOUT`) | 60 วินาที | PLACEHOLDER | เกิดอัตโนมัติที่หมู่บ้านใกล้สุด |
| ช่วงไม่โดนดาเมจหลังเกิด (`SPAWN_INVULNERABLE_SECONDS`) | 3 วินาที | PLACEHOLDER | หลุดทันทีเมื่อโจมตี บังคับใน `StatsService:DamagePlayer` |

---

## 2. การต่อสู้และค่าสถานะ (Stats & Combat)

### 2.1 ทรัพยากรและสถานะ (Stats & Resources) — LOCKED (v0.5)

#### 2.1.1 ค่าหลัก (Primary Stats) — Base Lv.1 + Growth ต่อเลเวล

| Stat | Base (Lv.1) | เพิ่มต่อเลเวล | ค่าที่ Lv.70 (ไม่รวมของ) | หมายเหตุ |
|---|---|---|---|---|
| HP (พลังชีวิต) | 1,000 | +65 | 5,485 | ไม่มี Passive Regen ต้องใช้ Auto-Potion |
| MP (มานา) | 300 | +20 | 1,680 | ไม่มี Passive Regen ต้องใช้ Auto-Potion |
| Stamina (ความอึด) | 1,000 | +10 | 1,690 | ฟื้นฟูอัตโนมัติ (ใช้ตอนวิ่ง/แดช/กลิ้ง) |

```lua
-- ค่าที่เลเวล N (N = 1..70)
HP(N)      = 1000 + 65 * (N - 1)   -- Lv.70 = 5,485
MP(N)      = 300  + 20 * (N - 1)   -- Lv.70 = 1,680
Stamina(N) = 1000 + 10 * (N - 1)   -- Lv.70 = 1,690
```

#### 2.1.2 ค่าเสริม (Secondary Stats) — Health / Breath / Strength — LOCKED (v0.6)

ค่าเสริมแต่ละตัวเป็น **เลเวลของตัวเอง (Secondary Level)** เริ่มที่ Lv.1 และเพิ่มด้วยวิธีที่ต่างกัน · Max Lv.50 ต่อ stat

| Stat | Base | วิธีเพิ่มเลเวล | Max Level | เพิ่มอะไร |
|---|---|---|---|---|
| สุขภาพ (Health) | Lv.1 | กินอาหาร | Lv.50 | Max HP + Max MP |
| ลมหายใจ (Breath) | Lv.1 | วิ่ง/เดิน | Lv.50 | Max Stamina |
| กำลัง (Strength) | Lv.1 | แบกของเดิน | Lv.50 | Max Weight |

> ค่าเสริม **ไม่ได้เพิ่มจากการอัปเลเวล** — อัปจากกิจกรรม (กินอาหาร/วิ่ง/แบกของ) ตามตาราง
> **TBD:** อัตราการเพิ่มความคืบหน้า/เลเวลของค่าเสริมแต่ละวิธี (อาหาร 1 ชิ้นได้กี่หน่วย, ระยะทางกี่เมตรต่อเลเวล, น้ำหนักที่แบกต่อระยะทาง) — รอระบบอาหาร/การเคลื่อนที่/น้ำหนัก

#### 2.1.3 สูตร Conversion (LOCKED — v0.6)

```lua
BonusMaxHP      = HealthLv   * 35   -- Health Lv.50 → +1,750 HP
BonusMaxMP      = HealthLv   * 10   -- Health Lv.50 → +500 MP  (ยืนยันโดยผู้ใช้: สุขภาพเพิ่มทั้ง HP + MP)
BonusMaxStamina = BreathLv   * 20   -- Breath Lv.50 → +1,000 Stamina
BonusMaxWeight  = StrengthLv * 15   -- Strength Lv.50 → +750 LT (แยกจากน้ำหนักที่ซื้อจาก Dev Shop)

BaseWeight      = 500 LT            -- น้ำหนักเริ่มต้น Lv.1 (คำนวณโดย Agent — ปรับได้)

MaxHP      = HP(level)      + BonusMaxHP
MaxMP      = MP(level)      + BonusMaxMP
MaxStamina = Stamina(level) + BonusMaxStamina
MaxWeight  = BaseWeight     + BonusMaxWeight (+ น้ำหนักที่ซื้อจาก Dev Shop)
```

**ค่าสูงสุดเมื่อ Lv.70 + ค่าเสริม Max Lv.50 (ไม่รวมของ/Dev Shop)**

| ค่า | สูตร | ค่าสูงสุด |
|---|---|---|
| Max HP | 5,485 + 1,750 | **7,235** |
| Max MP | 1,680 + 500 | **2,180** |
| Max Stamina | 1,690 + 1,000 | **2,690** |
| Max Weight | 500 + 750 | **1,250 LT** |

**หลักการสายฟรี (LOCKED — AGENT §1 ข้อ 8):** ค่าเสริมทุกตัวอัปได้จากกิจกรรมในเกมโดยไม่ต้องจ่ายเงิน · ไม่มี stat/ค่าดาเมจที่ขายแบบ exclusive ด้วยเงินจริง · ของใน Dev Shop ต้องมีเส้นทางฟรีหรือเป็นความสะดวกที่ไม่ทำให้เสียสมดุล

**ค่าต่อสู้ (Combat Stat Conversion) — LOCKED**

```lua
CritRate(%)  = math.min(80, CritScore / (CritScore + 250) * 100)    -- cap 80%, diminishing returns
HitChance(%) = math.clamp(85 + (Accuracy - Evasion) * 0.25, 50, 100) -- base 85, clamp 50–100
```

#### 2.1.4 Stamina System (LOCKED)

**อัตราฟื้นฟู Stamina (regen อัตโนมัติเมื่อไม่ได้ใช้)**

| สถานะ | อัตรา |
|---|---|
| ยืนนิ่ง / เดินปกติ | 120 / วินาที |
| ขณะออกท่าโจมตีปกติ (ไม่ใช้ Stamina) | 40 / วินาที |
| ช่วงโจมตีปกติ (`GameConfig.Stamina.ATTACK_WINDOW_SECONDS`) | 1 วินาที (PLACEHOLDER ต้องนานกว่าคูลดาวน์ตีปกติ) นับใหม่เมื่อ Server รับการตี รวมตีพลาด ล้างเมื่อตายหรือเกิดใหม่ |
| Delay ก่อนเริ่มฟื้นฟูหลังหยุดวิ่ง / หยุดใช้สกิลเคลื่อนที่ | 0.8 วินาที |
| Exhausted — Stamina เหลือ 0 | วิ่ง/แดชไม่ได้ จนกว่า Stamina จะฟื้นเกิน **20% ของ Max Stamina** |

**ค่าใช้ Stamina**

| การกระทำ | ค่าใช้ |
|---|---|
| วิ่งเร็ว (Sprint) | 65 / วินาที |
| หลบ / กลิ้ง (Dodge / Dash) | 150 / ครั้ง |
| สกิลเคลื่อนที่ / สกิลพุ่งชน | 100–250 / ครั้ง (ตามระยะทาง) |
| สกิลโจมตีทั่วไป | ใช้ MP เป็นหลัก — ไม่หัก Stamina (ยกเว้นสกิลที่ระบุว่า Physical Mobility) |

> Passive HP/MP regen ยังไม่มี (AGENT §1 ข้อ 4) — Stamina เป็นทรัพยากรคนละตัว จึงฟื้นเองได้

#### 2.1.5 ความเร็วการเคลื่อนที่ (Movement) — LOCKED (ค่าเริ่มต้นที่ผู้ใช้อนุมัติ ปรับได้)

- ความเร็วเดิน/วิ่งคงที่ตลอด ไม่ขึ้นกับเลเวล/น้ำหนัก/Stamina — เปลี่ยนได้เฉพาะจากบัฟ (สกิล อาหาร ยา) ผ่านระบบ Stat Modifier
- ออกแบบไม่ให้ช้าเกินไป แต่ไม่แย่งบทบาทของม้าและ Fast Travel

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| ความเร็วเดิน (`WALK_SPEED`) | 16 | LOCKED | ค่ามาตรฐาน Roblox (ปรับได้) |
| ความเร็ววิ่ง (`SPRINT_SPEED`) | 24 | LOCKED | ×1.5 ของความเร็วเดิน (ปรับได้) |
| ความเร็วนั่งย่อ (`CROUCH_SPEED`) | 8 | LOCKED | นั่งย่อแบบกดสลับ (Q) · วิ่งไม่ได้ขณะนั่งย่อ · ผ่านระบบ modifier/เพดานเดิม (ปรับได้) |
| เพดานความเร็วต่ำสุด (`MOVE_SPEED_MIN`) | 8 | LOCKED | หลังรวมบัฟ/ดีบัฟ |
| เพดานความเร็วสูงสุด (`MOVE_SPEED_MAX`) | 32 | LOCKED | หลังรวมบัฟ — กันบัฟซ้อนจนเร็วกว่าม้า |
| ระยะหลบ/กลิ้ง (`DODGE_DISTANCE`) | 5 studs | LOCKED | ประมาณหนึ่งช่วงลำตัวคน (ปรับได้) |
| ระยะเวลาหลบ/กลิ้ง (`DODGE_DURATION`) | 0.25 วินาที | LOCKED | ใช้ร่วมกับ `COST_DODGE` = 150 และ rate limit เดิม (ปรับได้) |

#### 2.1.6 ค่าพื้นฐานตัวละคร (`Balance.Character`) — PLACEHOLDER (รวมศูนย์สำหรับ Core Combat)

- ค่าหลัก (`BASE_HP = 1000`, `BASE_MP = 300`, `BASE_STAMINA = 1000`, `BASE_WEIGHT = 500`, `BASE_MOVE_SPEED = 16`) อ้างอิงจาก §2.1.1–§2.1.5 เดิม
- ค่าต่อสู้พื้นฐานด้านล่างเป็นค่าชั่วคราว (`PLACEHOLDER`) ผ่านระบบ `StatModifiers` ใน `StatsService` เพื่อให้บัฟ/อุปกรณ์ต่อยอดได้โดยไม่แก้โค้ด:

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| `BASE_AP` / `BASE_DP` | 25 / 10 | PLACEHOLDER | พลังโจมตี/ป้องกันพื้นฐานก่อนสวมใส่อุปกรณ์ |
| `BASE_ACCURACY` / `BASE_EVASION` | 60 / 0 | PLACEHOLDER | ใช้ในสูตร Hit Chance (§2.1.3) — ACC 60 ทำให้ EVA ต่ำเริ่มมีผล (EVA 0 = 100%, EVA 20 = 95%) · `Monsters.GLOBAL.DEFAULT_ACCURACY = 60` |
| `BASE_CRIT_SCORE` / `BASE_CRIT_DAMAGE_BONUS` | 25 / 0 | PLACEHOLDER | ใช้ในสูตร Crit Rate / Crit Multiplier (§2.1.3, §2.2.3) |
| `BASIC_ATTACK_RANGE` / `BASIC_ATTACK_COOLDOWN` | 10 studs / 0.6s | PLACEHOLDER | ระยะและคูลดาวน์การโจมตีพื้นฐานของผู้เล่น |
| `BASE_KARMA` | 0 | PLACEHOLDER | เก็บใน `PlayerData.karma` (ยังไม่ทำระบบ PK — ดู `docs/BACKLOG.md`) |
| `SKILL_POINTS_PER_LEVEL` | 0 | PLACEHOLDER | โครง Skill Point: แต้มคงเหลือคำนวณจาก `max(0, (level - 1) * SKILL_POINTS_PER_LEVEL - skillPointsSpent)` — ผู้ใช้จะกำหนดเลขเองภายหลัง |

### 2.2 ดาเมจ, Gear Score และ Critical — LOCKED (v0.5)

#### 2.2.1 Gear Score (GS)

```lua
GearScore = AP + DP
-- ทางเลือกสำรอง (ถ้าแยกอาวุธหลัก/อาวุธเสริม): GearScore = (MainAP + AwakenAP) / 2 + DP — ยังไม่เลือกใช้
```

- ใช้วัดความเก่งรวม ใช้กำหนดเงื่อนไขเข้าโซน/ดันเจี้ยน (GS ที่ต้องใช้ต่อโซน = TBD)

#### 2.2.2 Base Damage (Raw Damage)

```lua
BaseDamage = math.max(1, EffectiveAP - (DP * 0.65)) * SkillMultiplier
-- DP = ค่าป้องกันของเป้าหมาย
-- SkillMultiplier = ค่าจากสกิล (150% → 1.5) · ค่าเริ่มต้นของ Basic Attack = 1.0 (100%)
-- AP Bracket bonus (โบนัสดาเมจเมื่อ AP สูงกว่า DP มาก) — ยังไม่ใช้ใน core v1 (TBD)
-- ดาเมจที่ได้เป็นทศนิยมได้ — การปัดเศษเพื่อแสดงผล = TBD
```

#### 2.2.3 Critical Hit

```lua
CritMultiplier = 1.50 + BonusCritDamage            -- ค่าเริ่มต้น 150%
isCrit         = math.random(0, 100) <= CritRate   -- RNG(0, 100) ≤ Crit Rate (%)
```

#### 2.2.4 Damage Cap — ZoneCap (Diminishing Returns)

ใช้เมื่อตีมอนสเตอร์ที่มี Soft Cap ของโซน (`ZoneCap`) ต่ำกว่า AP:

```lua
if AP <= ZoneCap then
	EffectiveAP = AP
else
	EffectiveAP = ZoneCap + (AP - ZoneCap) * 0.30
end
```

- ตัวอย่าง: `ZoneCap = 200`, `AP = 300` → ส่วนเกิน 100 คิดจริง 30% → **EffectiveAP = 230**
- ใช้ `EffectiveAP` แทน `AP` ในสูตร §2.2.2
- **ZoneCap ต่อโซน = TBD (ผู้ใช้จะกำหนดเองภายหลัง)** — ผู้ใช้จะใส่ AP ขั้นต่ำในการสู้กับมอนของแต่ละพื้นที่เอง; core รับ `zoneCap` เป็นพารามิเตอร์ (ถ้าไม่ส่ง = ไม่หัก cap)
- ✅ Damage Cap ถูก **นำกลับมาใช้** ใน v0.5 (ก่อนหน้านี้เคยสั่งตัดออกชั่วคราว)

#### 2.2.5 ค่าคงที่กลางของ Core (v0.6 — คำนวณโดย Agent)

| รายการ | ค่า | หมายเหตุ |
|---|---|---|
| SkillMultiplier ของ Basic Attack | 1.0 (100%) | สกิลอื่น = TBD (ต่อสกิล) |
| ระยะเวลาออกจาก combat | 8 วินาที | ใช้กับ Safe Transition / สลับ Channel (INTERFACES §3.4) |
| รางวัล/threshold อื่น ๆ | — | ดูตาราง TBD ด้านล่าง |

#### 2.2.6 TBD คงเหลือของระบบ stat/combat

| รายการ | สถานะ |
|---|---|
| อัตราเพิ่มเลเวลของค่าเสริม (อาหาร/ระยะทาง/น้ำหนักต่อเลเวล) | TBD |
| ZoneCap / AP ขั้นต่ำต่อโซน | TBD — ผู้ใช้จะกำหนดภายหลัง |
| AP Bracket bonus | TBD — ยังไม่ใช้ใน core v1 |
| SkillMultiplier ของแต่ละสกิล | TBD |
| ค่าใช้ Stamina ของสกิลเคลื่อนที่แบบเจาะจงต่อสกิล | TBD — ใช้ช่วง 100–250 ตามระยะทาง |
| การปัดเศษดาเมจเพื่อแสดงผล | TBD |

---

## 3. มอนสเตอร์ (Monsters) — PLACEHOLDER (ค่าชั่วคราวใน `src/shared/Config/Monsters.luau`)

> ปรับค่าชั่วคราวของมอนสเตอร์ทั้ง 4 ชนิดใน `GameConfig.luau` ส่วนโซนเกิดและรูปลักษณ์อยู่ใน `Monsters.luau`

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| จำนวนชนิดมอนสเตอร์ต่อโซน | 3–4 ชนิด | LOCKED | Structure.md §2 |
| ประเภท (Archetype) | Melee, Ranged, Support/Control, Mini-Boss | LOCKED | Structure.md §2 |
| ขนาดฝูง (Flock/Pack) | Melee 3–5 · Ranged 2–3 · Support 1–2 · Mini-Boss 1 | PLACEHOLDER | `Monsters.ARCHETYPES[type].packMin/packMax` |
| เวลาเกิดใหม่ (Respawn) | ปกติ 15s · Mini-Boss 300s | PLACEHOLDER | `respawnSeconds` |
| จำนวนมินิบอสต่อโซน | 1 | PLACEHOLDER | `maxPerZone = 1` |
| HP / ATK / DEF ต่อเลเวล L (ก่อนคูณ archetype) | `HP = 120 + 30*(L-1)` · `ATK = 12 + 3*(L-1)` · `DEF = 5 + 2*(L-1)` | PLACEHOLDER | `Monsters.STAT_CURVE` |
| ตัวคูณ archetype (HP / ATK / DEF) | Melee 1.0/1.0/1.0 · Ranged 0.7/1.1/0.6 · Support 0.8/0.6/0.8 · Mini-Boss 8.0/2.0/1.5 | PLACEHOLDER | `Monsters.ARCHETYPES` |
| ระยะตี / คูลดาวน์ / พฤติกรรม | Melee 6 (1.5s) · Ranged 30 / รักษาระยะ ≥ 15 (1.5s) · Support บัฟ ATK +20% 8s รัศมี 25 ทุก 10s (1.5s) · Mini-Boss 8 (2.0s) | PLACEHOLDER | `Monsters.ARCHETYPES` |
| ตัวคูณ EXP ต่อ archetype | Melee/Ranged/Support ×1.0 · Mini-Boss ×5.0 (คูณ `expFromMonster(L)`) | PLACEHOLDER | `expMultiplier` |
| AggroRange / LeashRange | Aggro 40 studs · Leash 80 studs (กลับบ้าน + ฟื้น HP เต็ม) | PLACEHOLDER | `Monsters.GLOBAL` |
| จำนวนมอนสเตอร์สูงสุดที่เกิดพร้อมกันต่อ server | 200 | PLACEHOLDER | `MAX_MONSTERS_PER_SERVER` (สอดคล้อง AGENT §9) |

---

## 4. ไอเทมและการดรอป (Items & Loot) — PLACEHOLDER (`src/shared/Config/Items.luau`)

> ปรับน้ำหนัก โบนัส และโอกาสดรอปใน `GameConfig.luau` ส่วนรหัสและลำดับดรอปอยู่ใน `Items.luau`

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| ไอเทมวัตถุดิบ (`category = "Material"`, ซ้อน 100/ช่อง) | `monster_hide` ("หนังมอนสเตอร์", Common, 1 LT) · `sharp_fang` ("เขี้ยวคม", Rare, 2 LT) · `guardian_core` ("แกนผู้พิทักษ์", Mini-Boss, 10 LT) | PLACEHOLDER | `Items.DEFINITIONS` |
| ไอเทมตีบวก (`category = "Enchant"`, ซ้อน 100/ช่อง) | `enchant_stone` ("หินตีบวก", Rare, 1 LT) — เข้ากระเป๋าตีบวกอัตโนมัติ (ไม่นับน้ำหนักตัวละคร) | PLACEHOLDER | `Items.DEFINITIONS` |
| หินคืนชีพ (`revive_stone`) | Rare, Material, 1 LT, ซ้อน 100/ช่อง | PLACEHOLDER | ใช้เกิดที่จุดตาย (§1.3) |
| ดรอปมอนปกติ (Melee/Ranged/Support) | `monster_hide` 60% (1) · `sharp_fang` 5% (1) · `enchant_stone` 3% (1) · `revive_stone` 2% (1) | PLACEHOLDER | สุ่มแต่ละรายการแยกกัน (ต่อท้ายเท่านั้น) |
| ดรอป Mini-Boss | `monster_hide` 100% (5) · `sharp_fang` 50% (1) · `guardian_core` 30% (1) · `enchant_stone` 50% (2) | PLACEHOLDER | สุ่มแต่ละรายการแยกกัน (ต่อท้ายเท่านั้น) |
| โอกาสดรอปซ้ำเมื่อฟาร์มต่อเนื่อง (pity/fail stack) | ยังไม่ทำ | TBD | ดู `docs/BACKLOG.md` |
| ราคาขายให้ NPC | — | TBD | ยังไม่ทำระบบขาย/เงิน |

### ของสวมใส่ตัวอย่าง 17 แบบ (PLACEHOLDER)

ทุกชิ้นเป็น Common น้ำหนัก 1 LT ต่อชิ้นในกระเป๋า ซ้อนไม่ได้ (`maxStack = 1`) ไม่มีใน `LOOT_TABLES` ค่าด้านล่างเป็นโบนัสต่อชิ้น

| หมวด | ชนิด | โบนัส |
|---|---|---|
| Equipment | MainWeapon, AwakeningWeapon | AP +2 |
| Equipment | SubWeapon, Necklace, Ring | AP +1 |
| Equipment | Armor | DP +2 |
| Equipment | Helmet, Gloves, Shoes, Belt, Earring, StatusStone | DP +1 |
| Artifact | เข็มทิศฝ่าหมอก | Accuracy +1 และ Evasion +1 |
| Gem | เจ็มสะเก็ดเพลิง / เจ็มแก่นผา / เจ็มตาเหยี่ยว / เจ็มพลิ้วลม | AP +1 / DP +1 / Accuracy +2 / Evasion +2 ตามลำดับ |

อุปกรณ์ให้เฉพาะ AP/DP ค่าความแม่นยำและหลบหลีกจากของสวมใส่มาจากเจ็มและอาร์ติแฟกต์เท่านั้น เมื่อใส่เต็มแต่ละค่าต้องต่ำกว่า 60 โดยไม่นับค่าพื้นฐานใน §2.1.6 ชุดตัวอย่างทำได้สูงสุดอย่างละ 34 (16 × 2 + 2 × 1) เมื่อเน้นค่านั้น

### โครงน้ำหนักไอเทมตามหมวด (สำหรับผู้ใช้กำหนดค่าจริง)

| หมวด (`category`) | น้ำหนักต่อชิ้น (LT) | สถานะ | หมายเหตุ |
|---|---|---|---|
| วัตถุดิบ (`Material`) | 1 / 2 / 10 LT (ตามไอเทมใน `Items.luau`) | PLACEHOLDER | หนังมอน 1, เขี้ยวคม 2, แกนผู้พิทักษ์ 10, หินคืนชีพ 1 |
| ตีบวก (`Enchant`) | 1 LT (เก็บในกระเป๋าตีบวก ไม่นับน้ำหนักตัวละคร) | PLACEHOLDER | หินตีบวก 1 LT (อ้างอิงเฉพาะข้อมูลไอเทม) |
| อุปกรณ์ เจ็ม และอาร์ติแฟกต์ | 1 LT | PLACEHOLDER | ค่าจริงยังไม่กำหนด |
| ยา / อาหาร (Consumable) | — | TBD | ยังไม่มีไอเทมจริง |
| เควส (Quest) | — | TBD | ยังไม่มีไอเทมจริง |

> **ตัวอย่างคำนวณน้ำหนักเริ่มต้น (ตัวละคร Lv.1, Strength Lv.1):** `maxWeight = 500 + 15 = 515 LT`
> - ถือ `monster_hide` (1 LT) ได้สูงสุด **515 ชิ้น** (ใช้ 6 ช่อง)
> - ถือ `sharp_fang` (2 LT) ได้สูงสุด **257 ชิ้น** (ใช้ 3 ช่อง, 514 LT)
> - ถือ `guardian_core` (10 LT) ได้สูงสุด **51 ชิ้น** (ใช้ 1 ช่อง, 510 LT)
> - `enchant_stone` เข้ากระเป๋าตีบวกโดยอัตโนมัติ (ไม่จำกัดช่อง/น้ำหนัก และไม่กินโควตา 515 LT)
> - กระเป๋าแฟมิลี่ (500 LT, `PLACEHOLDER`) แยกน้ำหนักจากตัวละคร ถือ `guardian_core` ได้เพิ่มอีก 50 ชิ้น

---

## 5. เศรษฐกิจ (Economy)

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| สกุลเงินในเกม | `gold` (integer ≥ 0) | TBD (รายละเอียด) | ต้องเป็น integer เท่านั้น (AGENT §7) |
| สกุลเงินพิเศษ (ซื้อด้วย Robux) | **"เหรียญนักเดินทาง"** (`travelerCoins`, integer ≥ 0, ค่าเริ่มต้น 0) | **LOCKED (ชื่อ)** | แสดงยอดในกระเป๋าอย่างเดียว · ห้ามขาย stat/ดาเมจ (AGENT §1 ข้อ 8) |
| ราคา / แพ็ก / ของที่ซื้อด้วยเหรียญนักเดินทาง | — | TBD | ยังไม่มีปุ่มซื้อ / `MarketplaceService` / `ProcessReceipt` |
| เงินเริ่มต้นของผู้เล่นใหม่ | — | TBD | |
| เพดานเงินสูงสุด | — | TBD | |
| ค่าธรรมเนียม Marketplace (%) | — | TBD | ช่องทาง sink หลัก |
| ค่าธรรมเนียมขั้นต่ำ | — | TBD | |
| อนุญาตให้ซื้อของตัวเองหรือไม่ | — | TBD | |
| ระยะเวลา listing ก่อนหมดอายุ | — | TBD | |
| สินค้าคงคลัง Marketplace สูงสุดต่อผู้เล่น | — | TBD | |
| แหล่งเงินเข้า (faucet) ทั้งหมด | — | TBD | ต้องมีรายการครบก่อน implement EconomyService |
| แหล่งเงินออก (sink) ทั้งหมด | — | TBD | |

---

## 6. กระเป๋าและคลัง (Storage & Inventory) — อ้างอิง AGENT §4

กลไกที่ LOCKED จาก AGENT.md §2.4 / Structure.md §5:

| ที่เก็บ | แชร์ข้ามตัวละคร | จำกัดช่อง | จำกัดน้ำหนัก | ซื้อเพิ่มได้ | สถานะกลไก |
|---|---|---|---|---|---|
| Town Storage | ใช่ (ทุกตัวในบัญชี) | TBD | TBD | TBD | LOCKED (แนวคิด) |
| Character Inventory | ไม่ | 50 ช่อง (`PLACEHOLDER`) | ใช้ `maxWeight` จาก `StatsService` | ใช่ (Dev Shop — TBD) | LOCKED (แนวคิด) · `Items.CHARACTER_INVENTORY_SLOTS` |
| Family Inventory | ใช่ (ระดับตระกูล — ปัจจุบันเก็บใน profile เดิม) | 50 ช่อง (`PLACEHOLDER`) | 500 LT (`PLACEHOLDER`) | ใช่ (Dev Shop — TBD) | LOCKED (แนวคิด) · `Items.FAMILY_INVENTORY_SLOTS` / `FAMILY_INVENTORY_MAX_WEIGHT` |
| Enchant Inventory | — | ไม่จำกัด | ไม่จำกัด (ไม่นับรวมตัวละคร) | — | LOCKED (เฉพาะไอเทม/วัตถุดิบ `category = "Enchant"`) |
| สวมใส่ (`equipped`) | ไม่ | 32 ช่อง (อุปกรณ์ 14 อาร์ติแฟกต์ 2 เจ็ม 16) | ไม่นับน้ำหนัก | — | LOCKED · ใส่จากส่วนตัว สลับได้แม้เต็ม ถอดต้องมีช่องว่างแต่เกินน้ำหนักได้ |

| รายการ | ค่า | สถานะ |
|---|---|---|
| ราคาซื้อช่องเพิ่ม (Character) ต่อขั้น | — | TBD |
| ราคาซื้อน้ำหนักเพิ่ม (Character) ต่อขั้น | — | TBD |
| จำนวนขั้นสูงสุดที่ซื้อได้ | — | TBD |
| ราคาซื้อช่อง/น้ำหนักเพิ่ม (Family) | — | TBD |
| ราคาขายคืน / ค่าธรรมเนียม Dev Shop | — | TBD |

---

## 7. สัตว์เลี้ยง (Pets) — อ้างอิง AGENT §2.5

| รายการ | ค่า | สถานะ |
|---|---|---|
| จำนวนที่อัญเชิญพร้อมกันสูงสุด | 3 ตัว | LOCKED |
| บทบาท | Aggro / Gathering Double Drop / ตรวจจับหัวแดง | LOCKED |
| Tier | 1–4 | LOCKED |
| อัตราสุ่ม Tier 1 / 2 / 3 / 4 | — | TBD (ต้องครบและรวม = 100%) |
| โอกาสสำเร็จบทบาท Aggro | — | TBD |
| % เบิ้ลผลผลิต Gathering | — | TBD ต่อ Tier |
| ระยะตรวจจับหัวแดง / Free PK | — | TBD |
| วิธีได้มา (ไข่/ร้าน/อีเวนต์) | — | TBD |

---

## 8. แฟรี่ (Fairy) — อ้างอิง AGENT §2.5

| รายการ | ค่า | สถานะ |
|---|---|---|
| จำนวนที่ใช้งานพร้อมกัน | 1 ตัว | LOCKED |
| บทบาทหลัก | ควบคุม Auto-Potion | LOCKED |
| ระดับสกิลเสริม | 1–5 | LOCKED |
| อัตราการปลดล็อก/สุ่มระดับ 1–5 | — | TBD |
| รายชื่อสกิลเสริมแต่ละระดับ | — | TBD |

---

## 9. Auto-Potion — อ้างอิง AGENT §2.5

| รายการ | ค่า | สถานะ |
|---|---|---|
| Passive HP/MP regen | **ไม่มี** | LOCKED (AGENT §1 ข้อ 4) |
| ช่วงเปอร์เซ็นต์ที่ตั้งได้ | 0–100 (integer) | LOCKED (INTERFACES §3.4) |
| คูลดาวน์ขั้นต่ำระหว่างการกดยา | — | TBD |
| จำนวนยา/คูลดาวน์ต่อชนิดยา | — | TBD |

---

## 10. Karma / PK (ยังไม่ระบุใน Structure.md — ต้องตัดสินใจ)

| รายการ | ค่า | สถานะ |
|---|---|---|
| ช่วงค่า Karma | — | TBD |
| เกณฑ์ "หัวแดง" (Karma ติดลบเท่าไร) | — | TBD |
| ผลของการเป็นหัวแดง (เช่น มองเห็นจาก pet, guard โจมตี) | — | TBD |
| Penalty เมื่อตายทุกแบบ (`Balance.DEATH_EXP_LOSS_RATE`) | หักทันทีครั้งเดียว `min(exp, floor(expToNext(level) × 0.01))` (1%) เลเวลไม่ลด เลเวลสูงสุดไม่เสีย คืนเฉพาะเมื่อใช้หิน (§1.3) เกิดเขตปลอดภัย/หมู่บ้าน หมดเวลา หรือออกเกมระหว่างรอไม่ใช้หินและไม่คืน EXP | PLACEHOLDER |
| กติกา Free PK Channel | — | TBD |

---

## 11. Channel & Session — อ้างอิง AGENT §2.3

| รายการ | ค่า | สถานะ |
|---|---|---|
| จำนวน Channel ทั้งหมด | 10 | LOCKED |
| ประเภท Channel | Normal, Free PK, Season | LOCKED |
| สัดส่วนจำนวน Channel ต่อประเภท | — | TBD |
| ความจุผู้เล่นต่อ Channel | — | TBD |
| คูลดาวน์สลับ Channel | — | TBD |
| ระยะเวลา Safe Transition / hold lock | — | TBD |

---

## 12. Rate Limit ของ Remote & Snapshot (อ้างอิง INTERFACES §3.4) — LOCKED (core v1)

**Remote ที่มีโค้ดแล้ว (ค่า operational — คำนวณโดย Agent · ปรับได้)**

| Remote | ชนิด / ทิศทาง | Rate limit / ค่า |
|---|---|---|
| `Movement:SprintIntent` | RE · C→S | token bucket capacity 10, refill 5 token/วินาที |
| `Movement:CrouchIntent` | RE · C→S | token bucket capacity 10, refill 5 token/วินาที |
| `Movement:DodgeIntent` | RE · C→S | token bucket capacity 2, refill 1 token/วินาที |
| `Combat:BasicAttackIntent` | RE · C→S | token bucket capacity 4, refill 2 token/วินาที |
| `Respawn:ChooseIntent` | RE · C→S | token bucket capacity 4, refill 1 token/วินาที |
| `Inventory:MoveIntent` | RE · C→S | token bucket capacity 6, refill 3 token/วินาที |
| `Inventory:DiscardIntent` | RE · C→S | token bucket capacity 4, refill 2 token/วินาที |
| `Inventory:SplitIntent` | RE · C→S | token bucket capacity 6, refill 3 token/วินาที |
| `Inventory:SortIntent` | RE · C→S | token bucket capacity 4, refill 2 token/วินาที |
| `Equipment:EquipIntent` | RE · C→S | token bucket capacity 6, refill 3 token/วินาที |
| `Equipment:UnequipIntent` | RE · C→S | token bucket capacity 6, refill 3 token/วินาที แยกจาก EquipIntent |
| `Settings:CloseOnHitIntent` | RE · C→S | token bucket capacity 6, refill 3 token/วินาที |
| `Stats:Snapshot` | RE · S→C | ส่งทุก **0.1 วินาที (10 Hz)** เฉพาะเมื่อค่าเปลี่ยน · `FireClient` เฉพาะเจ้าของ |

> token bucket: เริ่มเต็ม capacity, คำขอที่ถูกปฏิเสธไม่หัก token · ค่าทั้งหมดอยู่ใน `src/shared/Config/Balance.luau` (`Balance.Net`) · Rate limit เป็นเพียงด่านกัน spam — การตัดสินผลเกม (Stamina พอ/ไม่พอ, Exhausted) ยังเป็นของ `StatsService`

**Remote ที่ยังเป็น planned**

| Remote | ค่า |
|---|---|
| `Inventory:MoveItem` | TBD |
| `Inventory:UseItem` | TBD |
| `Marketplace:CreateListing` | TBD |
| `Marketplace:Buy` | TBD |
| `AutoPotion:SetThreshold` | TBD |
| `Channel:Switch` | TBD |

---

## 13. รายการ TBD ที่ต้องตัดสินใจก่อน implement แต่ละระบบ

- [x] Progression: EXP curve, EXP ต่อมอนสเตอร์ (LOCKED — §1.2)
- [ ] Progression: กติกา EXP เมื่อมอนสเตอร์ต่างเลเวล
- [x] Stats: Base + growth ต่อเลเวลของ HP / MP / Stamina (LOCKED — §2.1.1)
- [x] Stats: ค่าเสริม Health / Breath / Strength + Max Lv.50 + สูตร conversion (LOCKED — §2.1.2–§2.1.3)
- [x] Stats: สุขภาพเพิ่ม Max HP + Max MP (LOCKED — §2.1.3)
- [x] Balance: หลักการสายฟรีเล่นได้ (LOCKED — AGENT §1 ข้อ 8)
- [x] Combat: Crit Rate, Hit Chance, Gear Score, Base Damage, Crit Multiplier, Damage Cap (LOCKED — §2.1.3, §2.2)
- [x] Stamina: regen, delay, Exhausted, ค่าใช้วิ่ง/dash/สกิลเคลื่อนที่ (LOCKED — §2.1.4)
- [x] Movement: ความเร็วเดิน/วิ่งคงที่และเพดานหลังบัฟ (LOCKED — §2.1.5)
- [x] Remote: `Movement:SprintIntent` / `Movement:CrouchIntent` / `Movement:DodgeIntent` / `Movement:DodgeApproved` + `Stats:Snapshot` — validation, rate limit, snapshot interval (LOCKED core v1 — §12)
- [ ] Stats/Combat คงเหลือ: อัตราเพิ่มเลเวลค่าเสริม, ZoneCap/AP ขั้นต่ำต่อโซน (ผู้ใช้กำหนดภายหลัง), AP Bracket bonus, SkillMultiplier ต่อสกิล, การปัดเศษดาเมจ (§2.2.6)
- [ ] Stamina: ค่าใช้สกิลเคลื่อนที่แบบเจาะจงต่อสกิล (ช่วง 100–250 ตามระยะทาง)
- [ ] Monsters: pack size, respawn, สถานะต่อเลเวล
- [ ] Loot: อัตราดรอปทุก rarity
- [ ] Economy: เงินเริ่มต้น, ค่าธรรมเนียม Marketplace, faucet/sink ทั้งหมด
- [ ] Inventory: ช่อง/น้ำหนักเริ่มต้น, ราคาซื้อเพิ่ม, ขั้นสูงสุด
- [ ] Pets: อัตราสุ่ม Tier 1–4
- [ ] Fairy: อัตราสุ่มสกิล 1–5
- [ ] Karma/PK: ค่าทั้งหมด (ยังไม่มีใน Structure.md)
- [ ] Channels: ความจุ, สัดส่วน, คูลดาวน์
- [ ] Rate limit ของทุก remote

---

## 14. ฟีเจอร์ที่ตัดออก/พักไว้ (Deferred)

| ฟีเจอร์ | สถานะ | วันที่ | เหตุผล |
|---|---|---|---|
| Damage Cap (Diminishing Returns) | ✅ นำกลับมาใช้แล้ว (v0.5) | 2026-12-21 | ผู้ใช้กำหนดสูตร ZoneCap ใน §2.2.4 (เคยสั่งตัดออกชั่วคราวก่อนหน้า — ยกเลิกแล้ว) |

> ไม่มีรายการที่พักไว้ขณะนี้
