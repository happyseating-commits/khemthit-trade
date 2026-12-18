//+------------------------------------------------------------------+
//|                                                  KhemthitAI.mq5 |
//|  เข็มทิศเทรด AI EA  - บอทเทรดที่ให้ AI วางแผน / ให้สัญญาณ         |
//|                                                                  |
//|  Flow (ตามผังระบบ)                                                |
//|   OnInit : ตรวจคีย์ AI, โหลดกำไรวันนี้                               |
//|   OnTick : รีเซ็ตวันใหม่ -> ดูแลไม้ที่เปิดอยู่ (Break Even, ลิมิตวัน)      |
//|            -> Quick Profit -> เลือกโหมด (UsePlanMode)               |
//|            -> โหมดวางแผน / โหมดสัญญาณ -> อัปเดตแดชบอร์ด              |
//|                                                                  |
//|  ไม่ใช่คำแนะนำการลงทุน ทดสอบในบัญชี Demo ก่อนใช้จริงเสมอ                |
//+------------------------------------------------------------------+
#property copyright "Khemthit Trade"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

//==================================================================
// Inputs
//==================================================================
enum ENUM_AI_PROVIDER
  {
   AI_CLAUDE = 0,        // Claude (Anthropic API)
   AI_OPENAI_COMPAT = 1  // OpenAI-compatible API (OpenAI / Gemini / อื่นๆ)
  };

input group "=== AI ==="
input ENUM_AI_PROVIDER InpProvider     = AI_CLAUDE;                               // ผู้ให้บริการ AI
input string InpApiKeys                = "";                                      // คีย์ AI (หลายคีย์คั่นด้วย , เพื่อหมุนเวียนเมื่อเจอ 429)
input string InpModel                  = "claude-opus-5-5";                       // ชื่อโมเดล
input string InpApiUrl                 = "https://api.anthropic.com/v1/messages"; // URL ของ API
input string InpEffort                 = "medium";                                // Claude effort: low / medium / high
input bool   InpUseFallbacks           = true;                                    // Claude: เปิด server-side fallback เมื่อโมเดลปฏิเสธคำขอ
input int    InpAiTimeoutSec           = 120;                                     // รอ AI สูงสุด (วินาที)

input group "=== โหมดทำงาน ==="
input bool   InpUsePlanMode            = true;   // UsePlanMode: true = โหมดวางแผน, false = โหมดสัญญาณ
input int    InpPlanHours              = 4;      // โหมดวางแผน: ขอแผนใหม่ทุก N ชั่วโมง (นับตามเวลา Server)
input int    InpMaxPlansPerCycle       = 3;      // จำนวนแผนสูงสุดต่อรอบ
input int    InpSignalMinutes          = 60;     // โหมดสัญญาณ: ถาม AI ทุก N นาที

input group "=== เกณฑ์ตรวจแผน ==="
input int    InpMinConfidence          = 70;     // Confidence ขั้นต่ำ (0-100)
input double InpMinRR                  = 1.5;    // RR ขั้นต่ำ (จาก SL/TP ที่ AI เสนอ)
input double InpMaxEntryDistATR        = 1.5;    // จุดเข้าห่างราคาปัจจุบันได้ไม่เกิน x เท่าของ ATR(H1)
input int    InpEntryTolerancePts      = 50;     // ราคาเข้าใกล้จุดเข้าภายในกี่จุดจึงเปิดไม้
input int    InpDuplicateTolPts        = 150;    // แผนทิศเดียวกันที่จุดเข้าห่างกันไม่เกินกี่จุด = ซ้ำ

input group "=== คำสั่งซื้อขาย ==="
input double InpLots                   = 0.01;   // ขนาด Lot
input bool   InpUseFixedSLTP           = true;   // ใช้ SL/TP ตายตัว (ถ้า false ใช้ SL/TP ที่ AI เสนอ)
input int    InpStopLossPts            = 1000;   // SL (จุด)
input int    InpTakeProfitPts          = 2000;   // TP (จุด)
input int    InpMaxOpenPositions       = 1;      // เข้าไม้พร้อมกันได้สูงสุด
input int    InpSlippagePts            = 30;     // Slippage (จุด)
input ulong  InpMagic                  = 880088; // Magic number

input group "=== Break Even ==="
input bool   InpUseBreakEven           = true;   // เปิด Break Even
input int    InpBETriggerPts           = 800;    // ราคาวิ่งถึงกี่จุดจึงเลื่อน SL
input int    InpBELockPts              = 200;    // เลื่อน SL ไปล็อกกำไรกี่จุด

input group "=== Quick Profit ==="
input bool   InpUseQuickProfit         = false;  // ปิดทันทีเมื่อกำไรถึงเป้า
input double InpQuickProfitMoney       = 10.0;   // เป้ากำไรต่อไม้ (สกุลเงินบัญชี)

input group "=== ลิมิตรายวัน ==="
input double InpDailyProfitTarget      = 50.0;   // เป้ากำไรต่อวัน (0 = ปิด) ถึงเป้า = ปิดทั้งหมดแล้วหยุด
input double InpDailyLossLimit         = 30.0;   // ขาดทุนสูงสุดต่อวัน (0 = ปิด) ถึงลิมิต = ปิดทั้งหมดแล้วหยุด
input int    InpMaxTradesPerDay        = 10;     // จำนวนไม้สูงสุดต่อวัน

input group "=== ตัวกรองช่วงเวลา (ชั่วโมงตามเวลา Server) ==="
input bool   InpTradeAsia              = true;   // เทรดช่วง Asia
input int    InpAsiaStart              = 2;      // Asia เริ่ม
input int    InpAsiaEnd                = 10;     // Asia จบ
input bool   InpTradeLondon            = true;   // เทรดช่วง London
input int    InpLondonStart            = 10;     // London เริ่ม
input int    InpLondonEnd              = 19;     // London จบ
input bool   InpTradeNewYork           = true;   // เทรดช่วง New York
input int    InpNewYorkStart           = 15;     // New York เริ่ม
input int    InpNewYorkEnd             = 23;     // New York จบ

input group "=== แดชบอร์ด ==="
input bool   InpShowDashboard          = true;   // แสดงแดชบอร์ดบนกราฟ
input int    InpDashX                  = 12;     // ตำแหน่ง X
input int    InpDashY                  = 24;     // ตำแหน่ง Y

//==================================================================
// Types & globals
//==================================================================
enum PLAN_STATUS { PLAN_PENDING = 0, PLAN_TRIGGERED = 1, PLAN_EXPIRED = 2, PLAN_REPLACED = 3 };

struct TradePlan
  {
   int      dir;        // +1 BUY, -1 SELL
   double   entry;
   double   sl;
   double   tp;
   int      confidence;
   string   reason;
   datetime created;
   datetime expires;
   int      status;
   long     cycle;
  };

CTrade    g_trade;
string    g_keys[];
int       g_keyIdx      = 0;
int       g_atrH1       = INVALID_HANDLE;
int       g_atrD1       = INVALID_HANDLE;

TradePlan g_plans[];               // แผนทั้งหมดของวันนี้ (รวมที่หมดอายุ/ถูกแทนที่ ไว้เช็กแผนซ้ำ)
long      g_lastPlanCycle   = -1;
long      g_lastSignalCycle = -1;

int       g_dayKey      = 0;       // yyyymmdd ของวันปัจจุบัน (เวลา Server)
bool      g_haltedToday = false;
string    g_haltReason  = "";

// สถิติรายวัน
double    g_closedPL    = 0.0;
double    g_floatPL     = 0.0;
int       g_tradesToday = 0;
int       g_wins        = 0;
int       g_losses      = 0;
int       g_expired     = 0;

// สถานะล่าสุดไว้แสดงบนแดชบอร์ด
string    g_lastAiStatus  = "-";
string    g_lastAiSummary = "-";
string    g_lastSkip      = "-";
datetime  g_lastAiTime    = 0;
int       g_lastRejected  = 0;
string    g_lastRejectWhy = "";

const string DASH_PREFIX = "KTAI_";

//==================================================================
// Small helpers
//==================================================================
string Trim(string s)
  {
   StringTrimLeft(s);
   StringTrimRight(s);
   return s;
  }

int DayKey(datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   return d.year * 10000 + d.mon * 100 + d.day;
  }

datetime DayStart(datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
  }

string DirText(int dir) { return dir > 0 ? "BUY" : "SELL"; }

string Px(double v) { return DoubleToString(v, _Digits); }

bool InHourRange(int h, int start, int end)
  {
   if(start == end) return true;
   if(start < end)  return (h >= start && h < end);
   return (h >= start || h < end);           // ช่วงข้ามเที่ยงคืน
  }

// คืนชื่อ Session ที่เปิดให้เทรดตอนนี้ ("" = อยู่นอก Session)
string CurrentSession()
  {
   MqlDateTime d;
   TimeToStruct(TimeCurrent(), d);
   string s = "";
   if(InpTradeAsia     && InHourRange(d.hour, InpAsiaStart, InpAsiaEnd))         s += (s == "" ? "" : "+") + "Asia";
   if(InpTradeLondon   && InHourRange(d.hour, InpLondonStart, InpLondonEnd))     s += (s == "" ? "" : "+") + "London";
   if(InpTradeNewYork  && InHourRange(d.hour, InpNewYorkStart, InpNewYorkEnd))   s += (s == "" ? "" : "+") + "NewYork";
   return s;
  }

double GetATR(int handle)
  {
   if(handle == INVALID_HANDLE) return 0.0;
   double buf[];
   if(CopyBuffer(handle, 0, 1, 1, buf) != 1) return 0.0;
   return buf[0];
  }

int CountOpenPositions()
  {
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++;
     }
   return n;
  }

//==================================================================
// Minimal JSON helpers (พอสำหรับอ่านคำตอบจาก AI)
//==================================================================
string JsonEscape(const string s)
  {
   string out = "";
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(c == '"')       out += "\\\"";
      else if(c == '\\') out += "\\\\";
      else if(c == '\n') out += "\\n";
      else if(c == '\r') out += "\\r";
      else if(c == '\t') out += "\\t";
      else if(c < 0x20)  out += StringFormat("\\u%04x", c);
      else               out += ShortToString(c);
     }
   return out;
  }

ushort HexToUShort(const string hex)
  {
   ushort v = 0;
   for(int k = 0; k < StringLen(hex); k++)
     {
      ushort c = StringGetCharacter(hex, k);
      int d = 0;
      if(c >= '0' && c <= '9')      d = c - '0';
      else if(c >= 'a' && c <= 'f') d = c - 'a' + 10;
      else if(c >= 'A' && c <= 'F') d = c - 'A' + 10;
      v = (ushort)(v * 16 + d);
     }
   return v;
  }

int SkipWs(const string s, int i)
  {
   int n = StringLen(s);
   while(i < n)
     {
      ushort c = StringGetCharacter(s, i);
      if(c != ' ' && c != '\n' && c != '\r' && c != '\t') break;
      i++;
     }
   return i;
  }

// อ่าน JSON string ที่เริ่มที่ตำแหน่ง i (ต้องเป็น ") คืนค่า string และตั้ง endPos หลังเครื่องหมาย " ปิด
string JsonReadString(const string s, int i, int &endPos)
  {
   string out = "";
   int n = StringLen(s);
   if(i >= n || StringGetCharacter(s, i) != '"') { endPos = i; return ""; }
   i++;
   while(i < n)
     {
      ushort c = StringGetCharacter(s, i);
      if(c == '"') { endPos = i + 1; return out; }
      if(c == '\\' && i + 1 < n)
        {
         ushort e = StringGetCharacter(s, i + 1);
         if(e == 'n')      out += "\n";
         else if(e == 'r') out += "\r";
         else if(e == 't') out += "\t";
         else if(e == 'u' && i + 5 < n)
           {
            string hex = StringSubstr(s, i + 2, 4);
            ushort code = HexToUShort(hex);
            out += ShortToString(code);
            i += 6;
            continue;
           }
         else out += ShortToString(e);       // \" \\ \/
         i += 2;
         continue;
        }
      out += ShortToString(c);
      i++;
     }
   endPos = n;
   return out;
  }

// หาตำแหน่งของค่า (หลัง :) ของ key ตัวแรกที่เจอหลังตำแหน่ง from, -1 ถ้าไม่เจอ
int JsonFindValue(const string s, const string key, int from = 0)
  {
   string pat = "\"" + key + "\"";
   int n = StringLen(s);
   int p = from;
   while(true)
     {
      p = StringFind(s, pat, p);
      if(p < 0) return -1;
      int q = SkipWs(s, p + StringLen(pat));
      if(q < n && StringGetCharacter(s, q) == ':')
         return SkipWs(s, q + 1);
      p += StringLen(pat);
     }
   return -1;
  }

string JsonGetString(const string s, const string key, int from = 0)
  {
   int v = JsonFindValue(s, key, from);
   if(v < 0) return "";
   int e;
   return JsonReadString(s, v, e);
  }

double JsonGetNumber(const string s, const string key, double def = 0.0, int from = 0)
  {
   int v = JsonFindValue(s, key, from);
   if(v < 0) return def;
   int n = StringLen(s);
   int i = v;
   if(i < n && StringGetCharacter(s, i) == '"') i++;   // เผื่อ AI ส่งตัวเลขมาเป็น string
   int st = i;
   while(i < n)
     {
      ushort c = StringGetCharacter(s, i);
      if((c >= '0' && c <= '9') || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E') i++;
      else break;
     }
   if(i == st) return def;
   return StringToDouble(StringSubstr(s, st, i - st));
  }

// แยก object แต่ละตัวใน array ของ key ที่กำหนด
int JsonArrayObjects(const string s, const string key, string &items[])
  {
   ArrayResize(items, 0);
   int v = JsonFindValue(s, key);
   if(v < 0 || StringGetCharacter(s, v) != '[') return 0;
   int n = StringLen(s);
   int depth = 0, start = -1;
   bool inStr = false;
   for(int i = v + 1; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      if(inStr)
        {
         if(c == '\\') { i++; continue; }
         if(c == '"') inStr = false;
         continue;
        }
      if(c == '"') { inStr = true; continue; }
      if(c == '{') { if(depth == 0) start = i; depth++; }
      else if(c == '}')
        {
         depth--;
         if(depth == 0 && start >= 0)
           {
            int k = ArraySize(items);
            ArrayResize(items, k + 1);
            items[k] = StringSubstr(s, start, i - start + 1);
            start = -1;
           }
        }
      else if(c == ']' && depth == 0) break;
     }
   return ArraySize(items);
  }

// ดึงข้อความคำตอบของ AI ออกจาก response ดิบ
string ExtractAiText(const string resp)
  {
   if(InpProvider == AI_OPENAI_COMPAT)
     {
      int m = JsonFindValue(resp, "message");
      if(m < 0) return "";
      return JsonGetString(resp, "content", m);
     }
   // Claude: หา content block ที่ "type":"text" แล้วอ่าน "text"
   int p = 0;
   while(true)
     {
      int v = JsonFindValue(resp, "type", p);
      if(v < 0) return "";
      int e;
      string t = JsonReadString(resp, v, e);
      if(t == "text")
         return JsonGetString(resp, "text", e);
      p = (e > v) ? e : v + 1;
     }
   return "";
  }

//==================================================================
// AI request (พร้อมหมุนเวียนคีย์เมื่อเจอ 429)
//==================================================================
bool LoadKeys()
  {
   ArrayResize(g_keys, 0);
   string parts[];
   int n = StringSplit(InpApiKeys, ',', parts);
   for(int i = 0; i < n; i++)
     {
      string k = Trim(parts[i]);
      if(k == "") continue;
      int s = ArraySize(g_keys);
      ArrayResize(g_keys, s + 1);
      g_keys[s] = k;
     }
   return ArraySize(g_keys) > 0;
  }

string BuildRequestBody(const string systemPrompt, const string userPrompt, const string schema)
  {
   if(InpProvider == AI_OPENAI_COMPAT)
     {
      return "{\"model\":\"" + JsonEscape(InpModel) + "\"," +
             "\"messages\":[{\"role\":\"system\",\"content\":\"" + JsonEscape(systemPrompt) + "\"}," +
             "{\"role\":\"user\",\"content\":\"" + JsonEscape(userPrompt) + "\"}]," +
             "\"response_format\":{\"type\":\"json_object\"}}";
     }
   string body = "{\"model\":\"" + JsonEscape(InpModel) + "\"," +
                 "\"max_tokens\":16000," +
                 "\"system\":\"" + JsonEscape(systemPrompt) + "\"," +
                 "\"messages\":[{\"role\":\"user\",\"content\":\"" + JsonEscape(userPrompt) + "\"}]," +
                 "\"output_config\":{\"effort\":\"" + JsonEscape(InpEffort) + "\"," +
                 "\"format\":{\"type\":\"json_schema\",\"schema\":" + schema + "}}";
   if(InpUseFallbacks) body += ",\"fallbacks\":\"default\"";
   body += "}";
   return body;
  }

string BuildHeaders(const string key)
  {
   string h = "Content-Type: application/json\r\n";
   if(InpProvider == AI_OPENAI_COMPAT)
      h += "Authorization: Bearer " + key + "\r\n";
   else
     {
      h += "x-api-key: " + key + "\r\n";
      h += "anthropic-version: 2026-10-21\r\n";
      if(InpUseFallbacks) h += "anthropic-beta: server-side-fallback-2026-07-01\r\n";
     }
   return h;
  }

// เรียก AI หนึ่งครั้ง คืนข้อความ JSON ของคำตอบ ("" = ล้มเหลว)
string CallAI(const string systemPrompt, const string userPrompt, const string schema)
  {
   if(MQLInfoInteger(MQL_TESTER))
     {
      g_lastAiStatus = "Strategy Tester เรียก AI ไม่ได้ (WebRequest ใช้ไม่ได้ใน Tester)";
      return "";
     }
   string body = BuildRequestBody(systemPrompt, userPrompt, schema);
   char data[];
   int len = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
   if(len > 0) ArrayResize(data, len - 1);      // ตัด null terminator

   int nKeys = ArraySize(g_keys);
   for(int attempt = 0; attempt < nKeys; attempt++)
     {
      int idx = (g_keyIdx + attempt) % nKeys;
      char result[];
      string resHeaders;
      ResetLastError();
      int code = WebRequest("POST", InpApiUrl, BuildHeaders(g_keys[idx]), InpAiTimeoutSec * 1000,
                            data, result, resHeaders);
      g_lastAiTime = TimeCurrent();
      if(code == -1)
        {
         int err = GetLastError();
         if(err == 4014)
            g_lastAiStatus = "ยังไม่อนุญาต URL: Tools > Options > Expert Advisors > Allow WebRequest เพิ่ม " + InpApiUrl;
         else
            g_lastAiStatus = "WebRequest ผิดพลาด " + IntegerToString(err) + " (หมดเวลา/เครือข่าย)";
         Print("[AI] ", g_lastAiStatus);
         return "";
        }
      string resp = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
      if(code == 429 || code == 529)
        {
         Print("[AI] คีย์ #", idx + 1, " เจอ ", code, " -> ลองคีย์ถัดไป");
         g_keyIdx = (idx + 1) % nKeys;
         continue;
        }
      if(code != 200)
        {
         g_lastAiStatus = "AI ตอบ HTTP " + IntegerToString(code);
         Print("[AI] HTTP ", code, ": ", StringSubstr(resp, 0, 400));
         return "";
        }
      g_keyIdx = idx;
      if(InpProvider == AI_CLAUDE && JsonGetString(resp, "stop_reason") == "refusal")
        {
         g_lastAiStatus = "AI ปฏิเสธคำขอรอบนี้";
         return "";
        }
      string text = ExtractAiText(resp);
      if(text == "")
        {
         g_lastAiStatus = "อ่านคำตอบ AI ไม่ได้";
         Print("[AI] response: ", StringSubstr(resp, 0, 400));
         return "";
        }
      g_lastAiStatus = "OK (" + InpModel + ", คีย์ #" + IntegerToString(idx + 1) + ")";
      return text;
     }
   g_lastAiStatus = "ทุกคีย์ติด 429 (rate limit)";
   return "";
  }

//==================================================================
// Market data for the prompt
//==================================================================
string RatesBlock(ENUM_TIMEFRAMES tf, int count)
  {
   MqlRates r[];
   ArraySetAsSeries(r, false);
   int got = CopyRates(_Symbol, tf, 1, count, r);   // แท่งที่ปิดแล้ว
   string out = "time,open,high,low,close\n";
   for(int i = 0; i < got; i++)
      out += TimeToString(r[i].time, TIME_DATE | TIME_MINUTES) + "," + Px(r[i].open) + "," +
             Px(r[i].high) + "," + Px(r[i].low) + "," + Px(r[i].close) + "\n";
   return out;
  }

string MarketSnapshot()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   string s = "";
   s += "Symbol: " + _Symbol + "\n";
   s += "Digits: " + IntegerToString(_Digits) + ", Point: " + DoubleToString(_Point, _Digits) + "\n";
   s += "Server time: " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES) + "\n";
   s += "Active session: " + CurrentSession() + "\n";
   s += "Bid: " + Px(bid) + "  Ask: " + Px(ask) + "\n";
   s += "ATR14 D1: " + Px(GetATR(g_atrD1)) + "  ATR14 H1: " + Px(GetATR(g_atrH1)) + "\n";
   s += "Order rules: SL " + IntegerToString(InpStopLossPts) + " points, TP " + IntegerToString(InpTakeProfitPts) +
        " points (" + Px(InpStopLossPts * _Point) + " / " + Px(InpTakeProfitPts * _Point) + " in price)\n\n";
   s += "D1 candles (last 30, oldest first):\n" + RatesBlock(PERIOD_D1, 30) + "\n";
   s += "H1 candles (last 72, oldest first):\n" + RatesBlock(PERIOD_H1, 72);
   return s;
  }

//==================================================================
// Daily stats / limits
//==================================================================
void RefreshDailyStats()
  {
   datetime from = DayStart(TimeCurrent());
   g_closedPL = 0.0; g_tradesToday = 0; g_wins = 0; g_losses = 0;
   if(HistorySelect(from, TimeCurrent() + 60))
     {
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
         if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
         long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_IN) g_tradesToday++;
         double pl = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) +
                     HistoryDealGetDouble(d, DEAL_COMMISSION);
         g_closedPL += pl;
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY)
           {
            if(pl >= 0) g_wins++; else g_losses++;
           }
        }
     }
   g_floatPL = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      g_floatPL += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
  }

void CloseAllPositions()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      g_trade.PositionClose(t);
     }
  }

void CancelPendingPlans(int newStatus)
  {
   for(int i = 0; i < ArraySize(g_plans); i++)
      if(g_plans[i].status == PLAN_PENDING)
        {
         g_plans[i].status = newStatus;
         if(newStatus == PLAN_EXPIRED) g_expired++;
        }
  }

void CheckNewDay()
  {
   int key = DayKey(TimeCurrent());
   if(key == g_dayKey) return;
   if(g_dayKey != 0)
      Print("[DAY] สรุปวัน ", g_dayKey, ": P/L ", DoubleToString(g_closedPL, 2), ", ไม้ ", g_tradesToday,
            ", ชนะ ", g_wins, ", แพ้ ", g_losses, ", แผนหมดเวลา ", g_expired);
   g_dayKey = key;
   g_haltedToday = false;
   g_haltReason = "";
   g_expired = 0;
   ArrayResize(g_plans, 0);           // แผนเก่าข้ามวันทิ้งทั้งหมด
   RefreshDailyStats();
  }

void CheckDailyLimits()
  {
   if(g_haltedToday) return;
   double dayPL = g_closedPL + g_floatPL;
   string why = "";
   if(InpDailyProfitTarget > 0 && dayPL >= InpDailyProfitTarget)
      why = "ถึงเป้ากำไรวันนี้ " + DoubleToString(dayPL, 2);
   else if(InpDailyLossLimit > 0 && dayPL <= -InpDailyLossLimit)
      why = "ถึงลิมิตขาดทุนวันนี้ " + DoubleToString(dayPL, 2);
   if(why == "") return;
   g_haltedToday = true;
   g_haltReason = why;
   CloseAllPositions();
   CancelPendingPlans(PLAN_EXPIRED);
   Print("[LIMIT] ", why, " -> ปิดทุกไม้และหยุดเทรดถึงวันใหม่");
  }

//==================================================================
// Manage open positions: Break Even + Quick Profit
//==================================================================
void ManagePositions()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      long   type   = PositionGetInteger(POSITION_TYPE);
      double open   = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl     = PositionGetDouble(POSITION_SL);
      double tp     = PositionGetDouble(POSITION_TP);
      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      // Quick Profit
      if(InpUseQuickProfit && InpQuickProfitMoney > 0 && profit >= InpQuickProfitMoney)
        {
         if(g_trade.PositionClose(t))
            Print("[QP] ปิดไม้ #", t, " กำไร ", DoubleToString(profit, 2));
         continue;
        }

      // Break Even
      if(!InpUseBreakEven) continue;
      if(type == POSITION_TYPE_BUY)
        {
         double newSL = NormalizeDouble(open + InpBELockPts * _Point, _Digits);
         if(bid - open >= InpBETriggerPts * _Point && (sl == 0 || sl < newSL - _Point / 2))
            if(g_trade.PositionModify(t, newSL, tp))
               Print("[BE] BUY #", t, " เลื่อน SL ไป ", Px(newSL));
        }
      else if(type == POSITION_TYPE_SELL)
        {
         double newSL = NormalizeDouble(open - InpBELockPts * _Point, _Digits);
         if(open - ask >= InpBETriggerPts * _Point && (sl == 0 || sl > newSL + _Point / 2))
            if(g_trade.PositionModify(t, newSL, tp))
               Print("[BE] SELL #", t, " เลื่อน SL ไป ", Px(newSL));
        }
     }
  }

//==================================================================
// Pre-checks & order opening
//==================================================================
// เช็กเงื่อนไขก่อนขอแผน/เปิดไม้: ลิมิตวัน, ครบไม้, Session
bool PreCheck(string &why)
  {
   if(g_haltedToday) { why = "หยุดวันนี้: " + g_haltReason; return false; }
   if(InpMaxTradesPerDay > 0 && g_tradesToday >= InpMaxTradesPerDay)
     { why = "ครบ " + IntegerToString(InpMaxTradesPerDay) + " ไม้วันนี้แล้ว"; return false; }
   if(CurrentSession() == "") { why = "อยู่นอก Session"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     { why = "ยังไม่เปิด Algo Trading"; return false; }
   why = "";
   return true;
  }

bool CanOpenNow(string &why)
  {
   if(!PreCheck(why)) return false;
   if(CountOpenPositions() >= InpMaxOpenPositions)
     { why = "มีไม้เปิดอยู่ครบ " + IntegerToString(InpMaxOpenPositions) + " ไม้"; return false; }
   return true;
  }

bool OpenTrade(int dir, double aiSL, double aiTP, const string comment)
  {
   double price = (dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl, tp;
   if(InpUseFixedSLTP || aiSL <= 0 || aiTP <= 0)
     {
      sl = price - dir * InpStopLossPts * _Point;
      tp = price + dir * InpTakeProfitPts * _Point;
     }
   else
     {
      sl = aiSL;
      tp = aiTP;
     }
   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);
   bool ok = (dir > 0) ? g_trade.Buy(InpLots, _Symbol, 0, sl, tp, comment)
                       : g_trade.Sell(InpLots, _Symbol, 0, sl, tp, comment);
   if(ok && (g_trade.ResultRetcode() == TRADE_RETCODE_DONE || g_trade.ResultRetcode() == TRADE_RETCODE_PLACED))
     {
      Print("[TRADE] เปิด ", DirText(dir), " ", DoubleToString(InpLots, 2), " @", Px(g_trade.ResultPrice()),
            " SL ", Px(sl), " TP ", Px(tp), " (", comment, ")");
      g_tradesToday++;
      return true;
     }
   Print("[TRADE] เปิดไม้ไม่สำเร็จ retcode=", g_trade.ResultRetcode(), " ", g_trade.ResultRetcodeDescription());
   return false;
  }

//==================================================================
// PLAN MODE
//==================================================================
string PlanSchema()
  {
   return "{\"type\":\"object\",\"properties\":{" +
          "\"summary\":{\"type\":\"string\"}," +
          "\"plans\":{\"type\":\"array\",\"items\":{\"type\":\"object\",\"properties\":{" +
          "\"direction\":{\"type\":\"string\",\"enum\":[\"BUY\",\"SELL\"]}," +
          "\"entry\":{\"type\":\"number\"}," +
          "\"sl\":{\"type\":\"number\"}," +
          "\"tp\":{\"type\":\"number\"}," +
          "\"confidence\":{\"type\":\"integer\"}," +
          "\"reason\":{\"type\":\"string\"}}," +
          "\"required\":[\"direction\",\"entry\",\"sl\",\"tp\",\"confidence\",\"reason\"]," +
          "\"additionalProperties\":false}}}," +
          "\"required\":[\"summary\",\"plans\"],\"additionalProperties\":false}";
  }

string PlanSystemPrompt()
  {
   return "You are a disciplined intraday trading planner. From the market data, propose up to " +
          IntegerToString(InpMaxPlansPerCycle) + " limit-style trade plans for the next " +
          IntegerToString(InpPlanHours) + " hours. Each plan has direction (BUY or SELL), an entry price near " +
          "a meaningful level close to the current price (within about " + DoubleToString(InpMaxEntryDistATR, 1) +
          " x ATR H1), a stop loss and take profit price consistent with the direction (BUY: sl < entry < tp, " +
          "SELL: tp < entry < sl), a confidence 0-100, and a short reason written in Thai. " +
          "Return an empty plans array when there is no clear setup. Use the symbol's price precision. " +
          "Reply with JSON only: {\"summary\": string (Thai), \"plans\": [...]}.";
  }

// แผนซ้ำ = ทิศเดียวกันและจุดเข้าใกล้กับแผนก่อนหน้า (ที่ติดไม้ไปแล้ว / ยังรอเข้า) หรือซ้ำในชุดเดียวกัน
// ถ้าซ้ำกับแผนเก่าที่ยังรอเข้า จะคืน index ของแผนเก่าทาง oldPending เพื่อเก็บแผนเก่าไว้ต่อ
bool IsDuplicate(const TradePlan &p, const TradePlan &fresh[], int &oldPending)
  {
   oldPending = -1;
   double tol = InpDuplicateTolPts * _Point;
   for(int i = 0; i < ArraySize(fresh); i++)
      if(fresh[i].dir == p.dir && MathAbs(fresh[i].entry - p.entry) <= tol) return true;
   for(int i = 0; i < ArraySize(g_plans); i++)
     {
      if(g_plans[i].dir != p.dir) continue;
      if(g_plans[i].status != PLAN_PENDING && g_plans[i].status != PLAN_TRIGGERED) continue;
      if(MathAbs(g_plans[i].entry - p.entry) > tol) continue;
      if(g_plans[i].status == PLAN_PENDING) oldPending = i;
      return true;
     }
   return false;
  }

// ตรวจแผนทีละรายการ คืน "" ถ้าผ่าน
string ValidatePlan(const TradePlan &p)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double mid = (bid + ask) / 2.0;
   if(p.dir == 0 || p.entry <= 0 || p.sl <= 0 || p.tp <= 0) return "ทิศทางหรือราคาไม่ถูกต้อง";
   if(p.dir > 0 && !(p.sl < p.entry && p.entry < p.tp))     return "ทิศทางหรือราคาไม่ถูกต้อง";
   if(p.dir < 0 && !(p.tp < p.entry && p.entry < p.sl))     return "ทิศทางหรือราคาไม่ถูกต้อง";
   if(p.confidence < InpMinConfidence)                       return "Confidence ต่ำกว่าเกณฑ์";
   double atr = GetATR(g_atrH1);
   if(atr > 0 && MathAbs(p.entry - mid) > InpMaxEntryDistATR * atr) return "จุดเข้าไกลจากราคาเกินไป";
   double risk = MathAbs(p.entry - p.sl);
   double rr = (risk > 0) ? MathAbs(p.tp - p.entry) / risk : 0;
   if(rr < InpMinRR)                                          return "RR ต่ำกว่าเกณฑ์";
   if(CurrentSession() == "")                                 return "อยู่นอก Session";
   return "";
  }

void RunPlanMode()
  {
   long cycle = (long)(TimeCurrent() / (InpPlanHours * 3600));

   // หมดเวลาแผนที่ยังไม่ติดไม้
   for(int i = 0; i < ArraySize(g_plans); i++)
      if(g_plans[i].status == PLAN_PENDING && TimeCurrent() >= g_plans[i].expires)
        {
         g_plans[i].status = PLAN_EXPIRED;
         g_expired++;
         Print("[PLAN] แผน ", DirText(g_plans[i].dir), " @", Px(g_plans[i].entry), " หมดเวลา");
        }

   // ขึ้นรอบใหม่ทุก N ชั่วโมง
   if(cycle != g_lastPlanCycle)
     {
      string why;
      if(!PreCheck(why))
        {
         g_lastSkip = TimeToString(TimeCurrent(), TIME_MINUTES) + " ข้ามรอบ: " + why;
         Print("[PLAN] ", g_lastSkip, " (ไม่เสียการเรียก AI)");
         g_lastPlanCycle = cycle;
        }
      else
        {
         g_lastPlanCycle = cycle;           // ขอแผนครั้งเดียวต่อรอบ ถึงจะล้มเหลวก็ไม่ยิงซ้ำ
         string text = CallAI(PlanSystemPrompt(), MarketSnapshot(), PlanSchema());
         if(text != "")
           {
            g_lastAiSummary = JsonGetString(text, "summary");
            string items[];
            int n = JsonArrayObjects(text, "plans", items);
            TradePlan fresh[];
            int accepted = 0;
            g_lastRejected = 0; g_lastRejectWhy = "";
            bool keep[];
            ArrayResize(keep, ArraySize(g_plans));
            ArrayInitialize(keep, false);
            for(int k = 0; k < n && accepted < InpMaxPlansPerCycle; k++)
              {
               TradePlan p;
               string d = JsonGetString(items[k], "direction");
               StringToUpper(d);
               p.dir        = (d == "BUY") ? 1 : (d == "SELL" ? -1 : 0);
               p.entry      = NormalizeDouble(JsonGetNumber(items[k], "entry"), _Digits);
               p.sl         = NormalizeDouble(JsonGetNumber(items[k], "sl"), _Digits);
               p.tp         = NormalizeDouble(JsonGetNumber(items[k], "tp"), _Digits);
               p.confidence = (int)JsonGetNumber(items[k], "confidence");
               p.reason     = JsonGetString(items[k], "reason");
               p.created    = TimeCurrent();
               p.expires    = (datetime)((cycle + 1) * InpPlanHours * 3600);
               p.status     = PLAN_PENDING;
               p.cycle      = cycle;
               string bad = ValidatePlan(p);
               int oldIdx = -1;
               if(bad == "" && IsDuplicate(p, fresh, oldIdx))
                 {
                  bad = "ซ้ำกับแผนก่อนหน้า";
                  if(oldIdx >= 0)                 // เก็บแผนเก่าที่ยังรอเข้าไว้ต่ออีกรอบ
                    {
                     keep[oldIdx] = true;
                     g_plans[oldIdx].expires = p.expires;
                    }
                 }
               if(bad != "")
                 {
                  g_lastRejected++;
                  g_lastRejectWhy = bad;
                  Print("[PLAN] ตัดแผน ", d, " @", Px(p.entry), ": ", bad);
                  continue;
                 }
               int s = ArraySize(fresh);
               ArrayResize(fresh, s + 1);
               fresh[s] = p;
               accepted++;
              }
            // แทนที่แผนเก่า เฉพาะที่ยังไม่ติดไม้ (ยกเว้นแผนที่ AI เสนอซ้ำมา)
            for(int k = 0; k < ArraySize(keep); k++)
               if(!keep[k] && g_plans[k].status == PLAN_PENDING) g_plans[k].status = PLAN_REPLACED;
            for(int k = 0; k < ArraySize(fresh); k++)
              {
               int s = ArraySize(g_plans);
               ArrayResize(g_plans, s + 1);
               g_plans[s] = fresh[k];
               Print("[PLAN] เก็บแผน ", DirText(fresh[k].dir), " @", Px(fresh[k].entry), " conf ",
                     fresh[k].confidence, " : ", fresh[k].reason);
              }
           }
        }
     }

   // เฝ้าราคา แล้วเปิดไม้
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   for(int i = 0; i < ArraySize(g_plans); i++)
     {
      if(g_plans[i].status != PLAN_PENDING) continue;
      double px = (g_plans[i].dir > 0) ? ask : bid;
      if(MathAbs(px - g_plans[i].entry) > InpEntryTolerancePts * _Point) continue;
      string why;
      if(!CanOpenNow(why)) { g_lastSkip = "ถึงจุดเข้าแต่ไม่เปิด: " + why; continue; }
      if(OpenTrade(g_plans[i].dir, g_plans[i].sl, g_plans[i].tp, "KTAI plan"))
         g_plans[i].status = PLAN_TRIGGERED;
     }
  }

//==================================================================
// SIGNAL MODE
//==================================================================
string SignalSchema()
  {
   return "{\"type\":\"object\",\"properties\":{" +
          "\"action\":{\"type\":\"string\",\"enum\":[\"BUY\",\"SELL\",\"HOLD\"]}," +
          "\"confidence\":{\"type\":\"integer\"}," +
          "\"reason\":{\"type\":\"string\"}}," +
          "\"required\":[\"action\",\"confidence\",\"reason\"],\"additionalProperties\":false}";
  }

string SignalSystemPrompt()
  {
   return "You are a disciplined intraday trading assistant. From the market data decide whether to open a " +
          "market order right now. Answer BUY, SELL or HOLD with a confidence 0-100 and a short reason in Thai. " +
          "Prefer HOLD when the setup is unclear. Reply with JSON only: " +
          "{\"action\": \"BUY|SELL|HOLD\", \"confidence\": int, \"reason\": string}.";
  }

void RunSignalMode()
  {
   long cycle = (long)(TimeCurrent() / (InpSignalMinutes * 60));
   if(cycle == g_lastSignalCycle) return;
   g_lastSignalCycle = cycle;

   string why;
   if(!CanOpenNow(why))
     {
      g_lastSkip = TimeToString(TimeCurrent(), TIME_MINUTES) + " ข้ามรอบ: " + why;
      return;
     }
   string text = CallAI(SignalSystemPrompt(), MarketSnapshot(), SignalSchema());
   if(text == "") return;
   string action = JsonGetString(text, "action");
   StringToUpper(action);
   int conf = (int)JsonGetNumber(text, "confidence");
   string reason = JsonGetString(text, "reason");
   g_lastAiSummary = action + " (" + IntegerToString(conf) + "%) " + reason;
   Print("[SIGNAL] ", g_lastAiSummary);
   if(action == "HOLD") return;
   if(conf < InpMinConfidence) { g_lastSkip = "สัญญาณ Confidence ต่ำกว่าเกณฑ์"; return; }
   int dir = (action == "BUY") ? 1 : (action == "SELL" ? -1 : 0);
   if(dir == 0) return;
   OpenTrade(dir, 0, 0, "KTAI signal");
  }

//==================================================================
// Dashboard
//==================================================================
void DashLine(int row, const string text, color clr = clrWhiteSmoke, int size = 9)
  {
   string name = DASH_PREFIX + IntegerToString(row);
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
     }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, InpDashX + 10);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, InpDashY + 8 + row * 18);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
  }

void DashBackground(int rows)
  {
   string name = DASH_PREFIX + "bg";
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, C'7,13,11');
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, name, OBJPROP_COLOR, C'226,176,74');
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, InpDashX);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, InpDashY);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, 470);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, 16 + rows * 18);
  }

void UpdateDashboard()
  {
   if(!InpShowDashboard) return;
   color gold = C'226,176,74', green = C'34,197,139', red = C'255,98,98', grey = C'150,160,155';
   int r = 0;
   double dayPL = g_closedPL + g_floatPL;
   string sess = CurrentSession();
   DashLine(r++, "เข็มทิศเทรด AI  |  " + _Symbol + "  |  " + (InpUsePlanMode ? "โหมดวางแผน" : "โหมดสัญญาณ"), gold, 10);
   DashLine(r++, "สถานะ: " + (g_haltedToday ? "หยุดวันนี้ - " + g_haltReason : "ทำงาน") +
                 "   Session: " + (sess == "" ? "นอกเวลา" : sess), g_haltedToday ? red : green);
   DashLine(r++, "P/L วันนี้: " + DoubleToString(dayPL, 2) + "  (ปิดแล้ว " + DoubleToString(g_closedPL, 2) +
                 ", ลอย " + DoubleToString(g_floatPL, 2) + ")", dayPL >= 0 ? green : red);
   DashLine(r++, "ไม้วันนี้: " + IntegerToString(g_tradesToday) + "/" + IntegerToString(InpMaxTradesPerDay) +
                 "   ชนะ " + IntegerToString(g_wins) + "  แพ้ " + IntegerToString(g_losses) +
                 "  แผนหมดเวลา " + IntegerToString(g_expired) +
                 "   เปิดอยู่ " + IntegerToString(CountOpenPositions()) + "/" + IntegerToString(InpMaxOpenPositions));
   DashLine(r++, "AI: " + g_lastAiStatus + (g_lastAiTime > 0 ? "  @" + TimeToString(g_lastAiTime, TIME_MINUTES) : ""), grey);
   DashLine(r++, "สรุป AI: " + StringSubstr(g_lastAiSummary, 0, 70), clrWhiteSmoke);
   if(InpUsePlanMode)
     {
      long cycle = (long)(TimeCurrent() / (InpPlanHours * 3600));
      datetime next = (datetime)((cycle + 1) * InpPlanHours * 3600);
      DashLine(r++, "รอบถัดไป: " + TimeToString(next, TIME_DATE | TIME_MINUTES) +
                    (g_lastRejected > 0 ? "   ตัดทิ้ง " + IntegerToString(g_lastRejected) + " (" + g_lastRejectWhy + ")" : ""), grey);
      int shown = 0;
      for(int i = 0; i < ArraySize(g_plans) && shown < 4; i++)
        {
         if(g_plans[i].status != PLAN_PENDING) continue;
         DashLine(r++, "รอเข้า " + DirText(g_plans[i].dir) + " @" + Px(g_plans[i].entry) + "  conf " +
                       IntegerToString(g_plans[i].confidence) + "  " + StringSubstr(g_plans[i].reason, 0, 40),
                  g_plans[i].dir > 0 ? green : red);
         shown++;
        }
      if(shown == 0) DashLine(r++, "ไม่มีแผนที่รอเข้า", grey);
     }
   DashLine(r++, "ล่าสุด: " + g_lastSkip, grey);
   DashLine(r++, "ไม่ใช่คำแนะนำการลงทุน ทดสอบบัญชี Demo ก่อนใช้จริง", grey, 8);
   // ลบบรรทัดเก่าที่เกิน
   for(int k = r; k < 20; k++) ObjectDelete(0, DASH_PREFIX + IntegerToString(k));
   DashBackground(r);
   ChartRedraw(0);
  }

//==================================================================
// Event handlers
//==================================================================
int OnInit()
  {
   // 1) ตรวจคีย์ AI
   if(!LoadKeys())
     {
      Alert("เข็มทิศเทรด AI: ยังไม่ได้ใส่คีย์ AI ในช่อง InpApiKeys");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpPlanHours <= 0 || InpSignalMinutes <= 0 || InpLots <= 0)
     {
      Alert("เข็มทิศเทรด AI: ค่าพารามิเตอร์ไม่ถูกต้อง");
      return INIT_PARAMETERS_INCORRECT;
     }
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippagePts);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   g_atrH1 = iATR(_Symbol, PERIOD_H1, 14);
   g_atrD1 = iATR(_Symbol, PERIOD_D1, 14);

   // 2) โหลดกำไรวันนี้
   g_dayKey = DayKey(TimeCurrent());
   RefreshDailyStats();
   CheckDailyLimits();

   Print("เข็มทิศเทรด AI เริ่มทำงาน: คีย์ ", ArraySize(g_keys), " ตัว, โหมด ",
         InpUsePlanMode ? "วางแผน" : "สัญญาณ", ", P/L วันนี้ ", DoubleToString(g_closedPL + g_floatPL, 2));
   Print("อย่าลืมเพิ่ม ", InpApiUrl, " ใน Tools > Options > Expert Advisors > Allow WebRequest");
   UpdateDashboard();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0, DASH_PREFIX);
   if(g_atrH1 != INVALID_HANDLE) IndicatorRelease(g_atrH1);
   if(g_atrD1 != INVALID_HANDLE) IndicatorRelease(g_atrD1);
  }

void OnTick()
  {
   // ทุกครั้งที่ราคาขยับ: รีเซ็ตวันใหม่ + เช็กไม้ที่เปิดอยู่
   CheckNewDay();
   RefreshDailyStats();

   // ดูแลไม้ที่เปิดอยู่: Break Even, Quick Profit, ลิมิตรายวัน
   ManagePositions();
   CheckDailyLimits();

   // เลือกโหมดทำงานตามค่า UsePlanMode
   if(!g_haltedToday)
     {
      if(InpUsePlanMode) RunPlanMode();
      else               RunSignalMode();
     }

   // อัปเดตแดชบอร์ด แล้วรอ tick ถัดไป
   UpdateDashboard();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic) return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return;
   double pl = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
               HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   long why = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   string how = (why == DEAL_REASON_TP) ? "TP" : (why == DEAL_REASON_SL ? "SL" : "ปิดเอง/ระบบ");
   Print("[RESULT] ปิดไม้ ", (pl >= 0 ? "ชนะ" : "แพ้"), " ", DoubleToString(pl, 2), " (", how, ")");
  }
//+------------------------------------------------------------------+
