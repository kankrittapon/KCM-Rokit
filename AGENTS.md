# AGENTS.md — จุดเริ่มต้นสำหรับ AI Agent (Antigravity / agy, OpenCode และอื่น ๆ)

ไฟล์นี้เป็นทางเข้าแบบย่อ กฎฉบับเต็มอยู่ใน `AGENT.md` (ยาวเกินขีดจำกัดของบาง agent จึงไม่ถูกโหลดอัตโนมัติ)

## 1. ก่อนเริ่มงานทุกครั้ง (บังคับ)

ใช้เครื่องมืออ่านไฟล์ อ่านให้จบตามลำดับนี้ก่อนเขียนโค้ด:

1. `AGENT.md` — กฎวิศวกรรม ความปลอดภัย และขอบเขตอำนาจ (§0.3)
2. `Structure.md` — design doc ของเกม (ห้ามแก้เอง)
3. `docs/INTERFACES.md` — ชื่อ/signature/payload ของ Service, Remote, schema
4. `docs/BALANCE.md` — ตัวเลขสมดุลทั้งหมด

ถ้าไฟล์ใดหาย ขัดแย้งกัน หรือค่าเป็น `TBD` → **หยุดและถามผู้ใช้ ห้ามเดา**

## 2. กฎเหล็ก (สรุปจาก AGENT.md §1 — ฉบับเต็มชนะเสมอ)

- Server Authority 100% — Client ส่งได้แค่ intent ห้ามส่งตัวเลขหรือผลลัพธ์
- ห้าม P2P Trade · ห้าม Passive HP/MP Regen
- ห้าม hardcode ตัวเลข balance — ใช้ `src/shared/Config/` ที่ตรงกับ `docs/BALANCE.md`
- Remote สร้างได้เฉพาะใน `src/shared/Net/` และต้องมี validation + rate limit ฝั่ง Server
- ทุกธุรกรรมเงิน/ไอเทมต้อง idempotent และมี economy log
- โค้ดทุกบรรทัดอยู่ใน `src/` (Rojo) — repo คือ source of truth ไม่ใช่ Studio

## 3. ขั้นตอนการทำงาน (agy ทำ → Claude ตรวจ)

- งานหนึ่ง = branch หนึ่ง: `agent/agy/<งาน>` — ห้าม commit/push ตรงเข้า `main`
- เช็ก `git status` / `git diff` ก่อนแก้ ห้ามทับงานที่ค้างของ agent อื่น
- ก่อน commit ต้องผ่านทั้งหมด:
  - `lune run src/tests/run_all.luau`
  - `selene src`
  - `stylua --check src`
- logic ใหม่ต้องมี spec ใน `src/tests/` และเพิ่มเข้า `run_all.luau`
- เปลี่ยน interface → อัปเดต `docs/INTERFACES.md` ใน commit เดียวกัน
- commit message: `<type>(<scope>): <สรุป>` (AGENT.md §12)
- จบงาน: รายงานไฟล์ที่แก้ สิ่งที่ทดสอบ สิ่งที่ยัง `TBD` และ **hash ของ commit** — ผู้ใช้จะส่ง commit นั้นให้ Claude Code ตรวจด้วย `/ponytail-audit <hash>`
- ผลตรวจที่ได้รับกลับมา: แก้เฉพาะข้อที่ผู้ใช้สั่ง เป็น commit ใหม่ ห้าม amend/force push

## 4. Roblox Studio MCP (`Roblox_Studio`)

- เครื่องมือนี้แก้ place ใน Studio ได้จริง ใช้ได้เพื่อ **อ่าน/ตรวจ/ทดสอบ** (เช่น ดู instance, playtest, อ่าน log)
- **ห้ามใช้ `execute_luau` หรือเครื่องมือที่เขียน/ลบ instance โดยไม่ถามผู้ใช้ก่อนทุกครั้ง**
- ห้ามแก้โค้ดใน Studio โดยตรง — แก้ไฟล์ใน `src/` แล้วให้ Rojo sync
- ห้ามรันด้วย `--mode auto` ระหว่างที่ต่อ Studio อยู่
- ห้าม publish place หรือแก้ DataStore จริง
