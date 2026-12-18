# เข็มทิศเทรด AI — EA สำหรับ MetaTrader 5

EA ตัวนี้ทำตามผังระบบ 3 หน้า: ให้ AI วางแผนเทรดทุก N ชั่วโมง (หรือตอบ BUY / SELL / HOLD) แล้ว EA เฝ้าราคา เปิดไม้ ดูแลไม้ และหยุดเองเมื่อถึงลิมิตรายวัน

> ไม่ใช่คำแนะนำการลงทุน ทดสอบในบัญชี Demo ก่อนใช้เงินจริงเสมอ

## ติดตั้ง

1. คัดลอก `KhemthitAI.mq5` ไปไว้ที่ `MQL5/Experts/` (ใน MT5 กด File > Open Data Folder)
2. เปิด MetaEditor แล้วกด Compile (F7)
3. ใน MT5 ไปที่ **Tools > Options > Expert Advisors** ติ๊ก **Allow WebRequest for listed URL** แล้วเพิ่ม URL ของ AI
   - Claude: `https://api.anthropic.com`
   - OpenAI: `https://api.openai.com`
   - Gemini (OpenAI-compatible): `https://generativelanguage.googleapis.com`
4. ลาก EA ลงกราฟ (เช่น XAUUSD) ใส่คีย์ AI ในช่อง `InpApiKeys` แล้วเปิดปุ่ม Algo Trading

หมายเหตุ: Strategy Tester เรียก WebRequest ไม่ได้ จึง backtest โหมด AI ไม่ได้ ให้ทดสอบบนบัญชี Demo แบบ forward test

## การทำงาน (ตรงกับผัง)

**ทุก tick**: รีเซ็ตวันใหม่ → เช็กไม้ที่เปิดอยู่ → Break Even → เช็กลิมิตรายวัน → Quick Profit (ถ้าเปิด) → เลือกโหมดตาม `InpUsePlanMode` → อัปเดตแดชบอร์ด

**โหมดวางแผน** (`InpUsePlanMode = true`)
1. ขึ้นรอบใหม่ทุก `InpPlanHours` ชั่วโมง นับตามเวลา Server
2. เช็กก่อนขอแผน: หยุดวันนี้หรือยัง, ครบไม้ต่อวันหรือยัง, อยู่ใน Session ไหม ถ้าไม่ผ่านจะข้ามรอบโดยไม่เรียก AI
3. รวบรวมข้อมูล: แท่ง D1 30 แท่ง, H1 72 แท่ง, ATR14 ของ D1 และ H1
4. ขอแผนจาก AI ครั้งเดียวต่อรอบ รอสูงสุด 120 วินาที ถ้าเจอ 429 จะลองคีย์ถัดไป
5. ตรวจแผนทีละรายการ ตัดทิ้งเมื่อ: ทิศทางหรือราคาไม่ถูกต้อง, Confidence ต่ำกว่าเกณฑ์, จุดเข้าไกลราคาเกิน, RR ต่ำกว่าเกณฑ์, อยู่นอก Session, ซ้ำกับแผนก่อนหน้า
6. แทนที่แผนเก่าเฉพาะที่ยังไม่ติดไม้
7. เฝ้าราคา เมื่อราคาเข้าใกล้จุดเข้า (`InpEntryTolerancePts`) จะเปิดไม้ด้วย SL 1000 / TP 2000 จุด
8. ติดตามผล: ชนะ / แพ้ / หมดเวลา / สรุปวัน (ดูในแท็บ Experts)

**โหมดสัญญาณ** (`InpUsePlanMode = false`): ถาม AI ทุก `InpSignalMinutes` นาที ถ้า AI ตอบ BUY หรือ SELL และ Confidence ผ่านเกณฑ์จะเปิดไม้ทันทีที่ราคาตลาด

**Break Even**: ไม้ BUY วิ่งถึง +800 จุด จะเลื่อน SL ไป +200 จุดเพื่อล็อกกำไร (ไม้ SELL กลับด้านกัน)

## ค่าที่ควรตั้ง

| ค่า | ค่าเริ่มต้น | ความหมาย |
|---|---|---|
| `InpProvider` | Claude | ผู้ให้บริการ AI |
| `InpApiKeys` | (ว่าง) | คีย์ AI หลายคีย์คั่นด้วย `,` |
| `InpModel` | `claude-opus-5-5` | ชื่อโมเดล ถ้าใช้ OpenAI/Gemini ให้เปลี่ยนเป็นชื่อของค่ายนั้น |
| `InpApiUrl` | `https://api.anthropic.com/v1/messages` | OpenAI: `https://api.openai.com/v1/chat/completions` · Gemini: `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` |
| `InpUsePlanMode` | true | true = วางแผน, false = สัญญาณ |
| `InpPlanHours` | 4 | ขอแผนทุกกี่ชั่วโมง |
| `InpMinConfidence` | 70 | Confidence ขั้นต่ำ |
| `InpMinRR` | 1.5 | RR ขั้นต่ำของแผนที่ AI เสนอ |
| `InpStopLossPts` / `InpTakeProfitPts` | 1000 / 2000 | SL / TP เป็นจุด (ทองคำ 2 ทศนิยม 1000 จุด = 10 ดอลลาร์) |
| `InpBETriggerPts` / `InpBELockPts` | 800 / 200 | Break Even |
| `InpDailyProfitTarget` / `InpDailyLossLimit` | 50 / 30 | ถึงเป้า = ปิดทั้งหมดแล้วหยุดถึงวันใหม่ |
| `InpMaxTradesPerDay` | 10 | ครบแล้วหยุดเปิดไม้ใหม่ |
| `InpMaxOpenPositions` | 1 | เข้าไม้พร้อมกันได้กี่ไม้ |
| Session | Asia 2-10, London 10-19, NY 15-23 | ชั่วโมงตามเวลา Server ของโบรกเกอร์ ปรับให้ตรงกับโบรกของคุณ |

## ค่าใช้จ่าย AI

โหมดวางแผนทุก 4 ชั่วโมงเรียก AI ไม่เกิน 6 ครั้งต่อวัน รอบไหนไม่ผ่านเงื่อนไขจะไม่เรียก AI เลย ถ้าต้องการลดค่าใช้จ่ายให้ตั้ง `InpEffort = low` หรือใช้โมเดลที่ถูกกว่า
