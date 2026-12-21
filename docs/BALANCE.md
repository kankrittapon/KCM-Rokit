# BALANCE.md — ตัวเลขสมดุลเกม (Single Source of Numbers)

> **กฎเหล็ก:** ตัวเลขทั้งหมดของเกมต้องอยู่ในไฟล์นี้ (หรือ `src/shared/Config/*.luau` ที่ตรงกับไฟล์นี้) เท่านั้น
> **ห้าม Agent เดาค่าเอง** — ค่าไหนเป็น `TBD` แปลว่ายังไม่ตัดสินใจ ให้ **ถามก่อน** แล้วค่อยเติม
> เมื่อเติมค่าจริงแล้ว: เปลี่ยนสถานะเป็น `LOCKED` และอัปเดต `src/shared/Config/` ใน commit เดียวกัน

**สถานะเอกสาร:** v0.5 · **อัปเดตล่าสุด:** 2026-12-21

---

## 1. ความคืบหน้า (Progression)

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| เลเวลสูงสุด | 70 | LOCKED | เมืองแรก 1–20, เมืองที่ 2–6 เมืองละ 10 เลเวล (21–70) — ดู §1.1 |
| EXP จากมอนสเตอร์เลเวล L: `expFromMonster(L)` | `math.floor(10 × L^1.2 + 0.5)` | LOCKED | สูตรใน §1.2 |
| EXP ที่ต้องใช้เลื่อนเลเวล n → n+1: `expToNext(n)` | `15 × expFromMonster(n)` | LOCKED | = ฆ่ามอนสเตอร์เลเวลเดียวกัน 15 ตัว |
| เพดาน EXP ต่อวัน | ไม่จำกัด | LOCKED | ตามที่ผู้ใช้กำหนด |
| ค่า Stat ต่อเลเวล (HP / MP / Stamina) | Base Lv.1: HP 1,000 / MP 300 / Stamina 1,000 · +65 / +20 / +10 ต่อเลเวล | LOCKED | สูตรและค่าที่ Lv.70 ใน §2.1.1 — **ไม่ได้ให้ค่าดาเมจ** |
| ค่าเสริม (สุขภาพ / ลมหายใจ / กำลัง) | ไม่ได้มาจากการอัปเลเวล — อัปจากกิจกรรม (กินอาหาร / วิ่งเดิน / แบกของเดิน) | LOCKED | Max 30 หรือ 50 ยังไม่สรุป · สูตร conversion ใน §2.1.3 |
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

#### 2.1.2 ค่าเสริม (Secondary Stats) — Health / Breath / Strength

| Stat | Base | วิธีอัป | Max | เพิ่มอะไร |
|---|---|---|---|---|
| สุขภาพ (Health) | 1 | กินอาหาร | 30 หรือ 50 — **TBD (ยังไม่สรุป)** | Max HP |
| ลมหายใจ (Breath) | 1 | วิ่ง/เดิน | 30 หรือ 50 — **TBD (ยังไม่สรุป)** | Max Stamina |
| กำลัง (Strength) | 1 | แบกของเดิน | 30 หรือ 50 — **TBD (ยังไม่สรุป)** | Max Weight |

> ค่าเสริม **ไม่ได้เพิ่มจากการอัปเลเวล** — อัปจากกิจกรรม (กินอาหาร/วิ่ง/แบกของ) ตามตาราง

#### 2.1.3 สูตร Conversion (LOCKED)

```lua
BonusMaxHP      = HealthLv   * 35   -- Health Lv.30 → +1,050 HP
BonusMaxStamina = BreathLv   * 20   -- Breath Lv.30 → +600 Stamina
BonusMaxWeight  = StrengthLv * 15   -- Strength Lv.30 → +450 LT (แยกจากน้ำหนักที่ซื้อจาก Dev Shop)

MaxHP      = HP(level)      + BonusMaxHP
MaxMP      = MP(level)      -- ยังไม่มีโบนัสจากค่าเสริม (ดูหมายเหตุด้านล่าง)
MaxStamina = Stamina(level) + BonusMaxStamina
MaxWeight  = BaseWeight     + BonusMaxWeight   -- BaseWeight = TBD
```

> **รอยืนยัน:** ก่อนหน้านี้ผู้ใช้ระบุ "สุขภาพ → เพิ่ม HP + MP" แต่สูตรล่าสุดมีเฉพาะ `BonusMaxHP` — ตอนนี้ยึด **HP อย่างเดียว** ตามสูตร จนกว่าจะยืนยัน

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
| Delay ก่อนเริ่มฟื้นฟูหลังหยุดวิ่ง / หยุดใช้สกิลเคลื่อนที่ | 0.8 วินาที |
| Exhausted — Stamina เหลือ 0 | วิ่ง/แดชไม่ได้ จนกว่า Stamina จะฟื้นเกิน **20% ของ Max Stamina** |

**ค่าใช้ Stamina**

| การกระทำ | ค่าใช้ |
|---|---|
| วิ่งเร็ว (Sprint) | 65 / วินาที |
| หลบ / กลิ้ง (Dodge / Dash) | 150 / ครั้ง |
| กระโดด (Jump) | 50 / ครั้ง |
| สกิลเคลื่อนที่ / สกิลพุ่งชน | 100–250 / ครั้ง (ตามระยะทาง) |
| สกิลโจมตีทั่วไป | ใช้ MP เป็นหลัก — ไม่หัก Stamina (ยกเว้นสกิลที่ระบุว่า Physical Mobility) |

> Passive HP/MP regen ยังไม่มี (AGENT §1 ข้อ 4) — Stamina เป็นทรัพยากรคนละตัว จึงฟื้นเองได้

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
-- SkillMultiplier = ค่าจากสกิล (150% → 1.5)
-- AP Bracket bonus (โบนัสดาเมจเมื่อ AP สูงกว่า DP มาก) — ยังไม่มีในเวอร์ชันนี้ (TBD)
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
- **ZoneCap ต่อโซน/ต่อมอนสเตอร์ = TBD**
- ✅ Damage Cap ถูก **นำกลับมาใช้** ใน v0.5 (ก่อนหน้านี้เคยสั่งตัดออกชั่วคราว)

#### 2.2.5 TBD คงเหลือของระบบ stat/combat

| รายการ | สถานะ |
|---|---|
| ค่า Max ของ Health / Breath / Strength (30 หรือ 50) | TBD |
| Base Weight (น้ำหนักเริ่มต้น) | TBD |
| สุขภาพเพิ่ม MP ด้วยหรือไม่ | รอยืนยัน |
| ZoneCap ต่อโซน | TBD |
| AP Bracket bonus | TBD |
| SkillMultiplier ของแต่ละสกิล | TBD |
| ระยะเวลาต่อสู้แล้วถือว่า "ออกจากการต่อสู้" | TBD |

---

## 3. มอนสเตอร์ (Monsters)

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| จำนวนชนิดมอนสเตอร์ต่อโซน | 3–4 ชนิด | LOCKED | Structure.md §2 |
| ประเภท (Archetype) | Melee, Ranged, Support/Control, Mini-Boss | LOCKED | Structure.md §2 |
| ขนาดฝูง (Flock/Pack) | — | TBD | ต้องมีค่าต่อ archetype |
| เวลาเกิดใหม่ (Respawn) | — | TBD | ปกติ / มินิบอส |
| จำนวนมินิบอสต่อโซน | — | TBD | |
| HP / ATK / DEF ต่อเลเวล | — | TBD | |
| AggroRange / LeashRange | — | TBD | |
| จำนวนมอนสเตอร์สูงสุดที่เกิดพร้อมกันต่อ server | — | TBD | ต้องสอดคล้อง AGENT §9 |

---

## 4. ไอเทมและการดรอป (Items & Loot)

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| อัตราดรอป Common | — | TBD | |
| อัตราดรอป Rare | — | TBD | |
| อัตราดรอป Mini-Boss (ไอเทมหายาก) | — | TBD | Structure.md §2 |
| โอกาสดรอปซ้ำเมื่อฟาร์มต่อเนื่อง (pity/fail stack) | — | TBD | ถ้ามี ต้องคอมเมนต์ใน LootService |
| ราคาขายให้ NPC | — | TBD | |
| น้ำหนักต่อไอเทม | — | TBD | ต่อ item type |

---

## 5. เศรษฐกิจ (Economy)

| รายการ | ค่า | สถานะ | หมายเหตุ |
|---|---|---|---|
| ชนิดสกุลเงิน | — | TBD | ต้องเป็น integer เท่านั้น (AGENT §7) |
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
| Character Inventory | ไม่ | TBD (ค่าเริ่มต้น) | TBD (ค่าเริ่มต้น) | ใช่ (Dev Shop) | LOCKED (แนวคิด) |
| Family Inventory | ใช่ (ระดับตระกูล) | TBD (ค่าเริ่มต้น) | TBD (ค่าเริ่มต้น) | ใช่ (Dev Shop) | LOCKED (แนวคิด) |
| Enchant Inventory | — | ไม่จำกัด | ไม่จำกัด | — | LOCKED (เฉพาะไอเทม/วัตถุดิบ Enchantment) |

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
| Penalty เมื่อตาย (ดรอป EXP/ไอเทม/เงิน) | — | TBD |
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

## 12. Rate Limit ของ Remote (อ้างอิง INTERFACES §3.4)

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
- [x] Stats: ค่าเสริม Health / Breath / Strength + สูตร conversion (LOCKED — §2.1.2–§2.1.3)
- [x] Combat: Crit Rate, Hit Chance, Gear Score, Base Damage, Crit Multiplier, Damage Cap (LOCKED — §2.1.3, §2.2)
- [x] Stamina: regen, delay, Exhausted, ค่าใช้วิ่ง/dash/jump/สกิลเคลื่อนที่ (LOCKED — §2.1.4)
- [ ] Stats/Combat คงเหลือ: Max ของ Health / Breath / Strength (30 หรือ 50), Base Weight, สุขภาพเพิ่ม MP หรือไม่, ZoneCap ต่อโซน, AP Bracket bonus, SkillMultiplier ต่อสกิล, ระยะเวลาออกจาก combat (§2.2.5)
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
