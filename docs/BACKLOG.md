# BACKLOG.md — รายการฟีเจอร์และค่าสมดุลที่พักไว้หลัง Core Combat

> รวมสิ่งที่ยังไม่ลงมือทำในเฟสวางโครง Core และค่า `TBD` ที่กระจายอยู่ในเอกสาร เพื่อไม่ให้หลุดขอบเขตงานปัจจุบัน

## Combat

- กำหนดค่า `ZoneCap` / AP ขั้นต่ำต่อโซนสำหรับ Damage Cap ([BALANCE.md §2.2.4](BALANCE.md))
- กำหนด `AP Bracket bonus` เมื่อ AP สูงกว่า DP มาก ([BALANCE.md §2.2.6](BALANCE.md))
- ระบบสกิลผู้เล่น, `SkillMultiplier` ต่อสกิล และค่าใช้ Stamina ของสกิลเคลื่อนที่แบบเจาะจง ([BALANCE.md §2.1.4, §2.2.6](BALANCE.md))
- กติกาการปัดเศษดาเมจเพื่อแสดงผล ([BALANCE.md §2.2.6](BALANCE.md))
- i-frame / สถานะอมตะระหว่าง Dodge และ Roll (รอระบบ Combat เต็มรูปแบบ)
- `Combat:HitResult` ตอนนี้ broadcast ให้ทุกคนใน server — เปลี่ยนเป็นส่งเฉพาะผู้เล่นในรัศมี เมื่อทดสอบหลายคน
- ทดสอบ AI มอน 200 ตัว (วัด tick ms) — ตอนนี้วัดแค่ 8 ตัว (0.13 ms)
- ระบบแบ่ง EXP แบบ Party / Contribution แทนการให้ผู้ตีครั้งสุดท้าย (killing blow)
- บาลานซ์ Accuracy / Evasion ก่อนใส่ค่าให้เจ็มและ artifact: สูตรจำกัดโอกาสโดนที่ 50–100% ([BALANCE.md §2.1.3](BALANCE.md)) — Accuracy ที่มากกว่า Evasion ตั้งแต่ 60 จะลบผลสายหลบทั้งหมด จึงต้องคุมส่วนต่างระหว่างอุปกรณ์/เจ็ม/artifact ระดับเดียวกัน
- ปรับจูนตัวเลข `PLACEHOLDER` ของมอนสเตอร์และ `Balance.Character` หลังมีอุปกรณ์และสกิลจริง ([BALANCE.md §2.1.6, §3](BALANCE.md))

## Monster

- เปลี่ยนโมเดลมอนสเตอร์จาก placeholder เป็น Shared Rigging + Ragdoll + Animation จริง (Structure.md §3)
- เพิ่ม Projectile จริงและระบบหลบกระสุนสำหรับมอนสเตอร์ Ranged (ปัจจุบันเป็น instant hit)
- ขยายโซนเกิดมอนสเตอร์จริงครบเมืองหลวงและ 4 หมู่บ้านบริวาร เลเวล 1–20 ([BALANCE.md §1.1](BALANCE.md))
- กติกา EXP Falloff เมื่อมอนสเตอร์เลเวลต่ำกว่าผู้เล่น ([BALANCE.md §1](BALANCE.md))

## Character

- อัตราการเพิ่มเลเวลค่าเสริม (Health จากอาหาร / Breath จากระยะทาง / Strength จากน้ำหนัก×ระยะทาง) ([BALANCE.md §2.1.2, §2.2.6](BALANCE.md))
- Skill Point: โครงพร้อมแล้ว (`skillPointsSpent` ใน profile + `SKILL_POINTS_PER_LEVEL = 0` PLACEHOLDER ใน [BALANCE.md §2.1.6](BALANCE.md)) — รอผู้ใช้กำหนดจำนวนแต้มต่อเลเวล, ลำดับสกิลของแต่ละคลาส, และเพิ่มระบบใช้แต้ม/ใช้ MP พร้อมระบบสกิล
- ระบบอุปกรณ์สวมใส่ (Equipment), เจ็ม และ artifact: อุปกรณ์ทั้งหมดเป็นสาย DR ตัวตัดสินสายคือเจ็มและ artifact (รายละเอียดเจ็ม/artifact = TBD) — ต่อค่า AP / DP / Accuracy / Evasion / CritScore ผ่าน `StatModifiers`
- โทษการตาย (Death Penalty — เช่น เสีย EXP หรือดรอปของ) ([BALANCE.md §10](BALANCE.md))
- ค่าใช้จ่าย/ไอเทมสำหรับการเกิดตรงจุดที่ตาย (DeathPoint) — **ข้อควรตัดสินใจก่อนเปิดเกม:** ปัจจุบันเกิดที่จุดที่ตายยังไม่มีค่าใช้จ่ายหรือไอเทม จึงสามารถใช้ยื้อบอสได้
- จุดเซฟ (Save Point) และระบบวาร์ป (Fast Travel) ระหว่างหมู่บ้าน/เมือง
- แผนที่จริงสำหรับเมืองหลวงและ 4 หมู่บ้าน (ปัจจุบันใช้พื้นและแผ่นสีทดสอบใน `test.project.json` เท่านั้น)
- ระบบม้า (Mount) และ Fast Travel สำหรับเดินทางข้ามโซน
- ระบบ Anti-Cheat ตรวจจับความเร็ว ตำแหน่ง และระยะโจมตีผิดปกติกลางใน `AntiCheatService` (AGENT.md §8)
- ระบบ Auto-Potion, สัตว์เลี้ยง (3 ตัว Tier 1–4) และแฟรี่ (1 ตัว สกิล 1–5) ([BALANCE.md §7–§9](BALANCE.md))
- ระบบ Channel 10 ช่อง, Safe Transition และ State Sync ข้ามเซิร์ฟเวอร์ ([BALANCE.md §11](BALANCE.md))

## Karma / PK

- ช่วงค่า Karma, เกณฑ์ผู้เล่นหัวแดง และผลกระทบจากการเป็นหัวแดง ([BALANCE.md §10](BALANCE.md))
- กติกา Free PK Channel และการป้องกัน/กติกา PvP ในเขตปลอดภัย ([BALANCE.md §10–§11](BALANCE.md))

## UI / VFX

- HUD หลักของผู้เล่น (แถบ HP / MP / Stamina / EXP / สถานะนั่งย่อ / บัฟ)
- Animation และ VFX ท่าวิ่ง นั่งย่อ (รวมปรับ hitbox/HipHeight เมื่อมี animation), Dodge (`Step`/`Roll`) และการโจมตี
- ปรับแต่งดีไซน์แถบ HP มอนสเตอร์และตัวเลขดาเมจลอยจาก placeholder เป็น UI จริง

## Economy / Loot

- ปรับจูนตารางดรอปไอเทมจริง (Common / Rare / Mini-Boss) และระบบ Pity / Fail Stack ([BALANCE.md §4](BALANCE.md))
- ของตกพื้น (World Drop) และระบบแบ่งดรอปปาร์ตี้ (ปัจจุบันของเข้ากระเป๋าผู้ตีครั้งสุดท้ายทันที และถ้ากระเป๋าเต็มของชิ้นนั้นจะหายไป)
- ฟีเจอร์จัดการไอเทมในกระเป๋าที่ยังไม่ทำ: ลากวาง (drag-and-drop), ขายไอเทม, ใช้ไอเทม (consumable), สวมใส่อุปกรณ์, ค้นหา และเดินช้าเมื่อน้ำหนักเกิน
- กระเป๋าตีบวกไม่จำกัดช่อง การแบ่งซ้ำทำให้จำนวนกองโตได้ถึงหนึ่งกองต่อชิ้น เสนอให้ตรวจขนาดข้อมูลที่จะบันทึกรวม backup ก่อนเพิ่มกอง และปฏิเสธการแบ่งเมื่อพื้นที่ไม่พอ โดยยังจัดเรียงเพื่อรวมกองได้
- คลังเมือง (Town Storage) และการซื้อช่อง/น้ำหนักเพิ่ม ([BALANCE.md §6](BALANCE.md))
- ย้ายข้อมูลกระเป๋าแฟมิลี่ (`PlayerData.family`) ออกไปเก็บระดับบัญชีเมื่อเพิ่มระบบหลายตัวละครต่อบัญชี (ปัจจุบันหนึ่งบัญชีมีตัวละครเดียวจึงเก็บใน profile เดิม)
- ระบบซื้อ **"เหรียญนักเดินทาง"** (`travelerCoins`) ด้วย Robux (`MarketplaceService` + `ProcessReceipt` แบบ idempotent + economy log) และร้านค้าสำหรับใช้เหรียญ — **ต้องไม่ขาย stat หรือดาเมจ (AGENT.md §1 ข้อ 8)** ([BALANCE.md §5](BALANCE.md))
- ระบบเงินตรา (`gold`), แหล่งได้เงิน, ราคาขาย NPC และตลาดกลาง `MarketplaceService` แบบ Escrow ([BALANCE.md §5](BALANCE.md))
