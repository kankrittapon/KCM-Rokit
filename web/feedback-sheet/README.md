# รับความคิดเห็นจากหน้า Work Tree (Google Sheets)

หน้า `web/worktree` ส่งฟอร์มไปที่ `POST /api/feedback` (Vercel Function) แล้วต่อไปยัง Google Apps Script เพื่อเพิ่มแถวใน Google Sheet รอบนี้รับอย่างเดียว ไม่แสดงความคิดเห็นบนหน้าเว็บ

## วิธีตั้งค่า

1. สร้าง Google Sheet ใหม่ 1 ไฟล์ (จะสร้างชีตชื่อ `feedback` พร้อมหัวตารางให้เองเมื่อมีความเห็นแรกเข้ามา)
2. เปิดเมนู **Extensions → Apps Script** แล้ววางเนื้อหาทั้งหมดจาก `web/feedback-sheet/Code.gs` ทับไฟล์ `Code.gs` แล้วบันทึก
3. ไปที่ **Project Settings → Script Properties** เพิ่ม property ชื่อ `FEEDBACK_SECRET` ค่าเป็นข้อความลับยาว ๆ (ห้ามใช้ค่าเดียวกับที่เคย commit ไว้)
4. กด **Deploy → New deployment → Web app**
   - Execute as: **Me**
   - Who has access: **Anyone**
   - Deploy แล้วคัดลอก URL ของ Web app (`https://script.google.com/macros/s/.../exec`)
5. ไปที่โปรเจกต์ Vercel (Root Directory = `web/worktree`) ตั้งค่า Environment Variables:
   - `FEEDBACK_SHEET_URL` = URL ของ Web app จากข้อ 4
   - `FEEDBACK_SECRET` = ค่าเดียวกับ Script Property ในข้อ 3
6. Redeploy โปรเจกต์ Vercel

## หมายเหตุ

- ค่าจำกัด (3 ครั้ง / 10 นาที ต่อผู้ส่ง และ 200 ครั้ง / วัน รวมทั้งเว็บ) เป็นค่าคงที่ด้านบนของ `web/feedback-sheet/Code.gs` — แก้แล้วต้อง deploy Apps Script ใหม่
- ห้ามใส่ secret หรือ URL จริงลงในไฟล์ใน repo หรือ commit
- ถ้าแก้ `Code.gs` ให้สร้าง deployment ใหม่หรืออัปเดต deployment เดิมแล้ว deploy เวอร์ชันล่าสุด
