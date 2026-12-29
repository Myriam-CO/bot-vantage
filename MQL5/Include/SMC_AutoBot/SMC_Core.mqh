//+------------------------------------------------------------------+
//| SMC_Core.mqh - Núcleo: utilidades, persistencia, mercado, riesgo, noticias |
//| Extraído sin cambios de lógica de SMC_AutoBot v7.00 (archivo único)|
//| Requiere: inputs, structs y globals definidos en SMC_AutoBot.mq5  |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Helpers generales                                                |
//+------------------------------------------------------------------+
bool IsBotMagic(const ulong magic) { return (magic == InpMagic); }

datetime ServerTimeNow()
{
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   return t;
}

string TrimStr(string s)
{
   StringTrimLeft(s);
   StringTrimRight(s);
   return s;
}

string LowerStr(string s)
{
   StringToLower(s);
   return s;
}

string SanitizeFilename(string s)
{
   StringReplace(s, "\\", "_");
   StringReplace(s, "/", "_");
   StringReplace(s, ":", "_");
   StringReplace(s, "*", "_");
   StringReplace(s, "?", "_");
   StringReplace(s, "\"", "_");
   StringReplace(s, "<", "_");
   StringReplace(s, ">", "_");
   StringReplace(s, "|", "_");
   return s;
}

string ShortenStr(const string s, const int maxLen)
{
   if(maxLen <= 3 || StringLen(s) <= maxLen) return s;
   return StringSubstr(s, 0, maxLen - 2) + "..";
}

int GetDayKey(const datetime t)
{
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return dt.year * 10000 + dt.mon * 100 + dt.day;
}

ENUM_TIMEFRAMES GetSlotTF(const int idx)
{
   return g_slots[idx].isSynth ? InpSynthTF : InpEntryTF;
}

double GetEffectiveDailyMaxLossUSD()
{
   if(InpDailyMaxLossPct <= 0.0) return 0.0;
   double baseBal = (g_dayStartBalance > 0.0) ? g_dayStartBalance : AccountInfoDouble(ACCOUNT_BALANCE);
   return MathMax(0.0, baseBal * (InpDailyMaxLossPct / 100.0));
}

double GetEffectiveDailyTargetUSD()
{
   if(InpDailyTargetPct <= 0.0) return 0.0;
   double baseBal = (g_dayStartBalance > 0.0) ? g_dayStartBalance : AccountInfoDouble(ACCOUNT_BALANCE);
   return MathMax(0.0, baseBal * (InpDailyTargetPct / 100.0));
}

//+------------------------------------------------------------------+
//| Cola Telegram no bloqueante                                      |
//+------------------------------------------------------------------+
void QueueTelegram(const string text)
{
   if(!InpEnableTelegram || g_isTester) return;
   if(StringLen(InpTelegramToken) < 10 || StringLen(InpTelegramChatID) < 2) return;
   int nextTail = (g_tgTail + 1) % TG_QUEUE_MAX;
   if(nextTail == g_tgHead) return; // Cola llena, descarta sin bloquear
   g_tgQueue[g_tgTail] = text;
   g_tgTail = nextTail;
}

void FlushTelegramQueue()
{
   if(g_isTester || !InpEnableTelegram || g_tgHead == g_tgTail) return;
   string msg = g_tgQueue[g_tgHead];
   g_tgHead = (g_tgHead + 1) % TG_QUEUE_MAX;

   string url = "https://api.telegram.org/bot" + InpTelegramToken + "/sendMessage";
   string cleanMsg = msg;
   StringReplace(cleanMsg, "\\", "/");
   StringReplace(cleanMsg, "\"", "'");
   StringReplace(cleanMsg, "\r", "");
   StringReplace(cleanMsg, "\n", "\\n");
   string payload = "{\"chat_id\":\"" + InpTelegramChatID + "\",\"text\":\"" + cleanMsg + "\"}";

   char data[];
   char result[];
   string headers = "Content-Type: application/json\r\n";
   string resHeaders = "";
   int len = StringToCharArray(payload, data, 0, WHOLE_ARRAY, CP_UTF8);
   if(len > 1) ArrayResize(data, len - 1);

   ResetLastError();
   int code = WebRequest("POST", url, headers, 1500, data, result, resHeaders);
   if(code < 200 || code >= 300)
      PrintFormat("[TG] HTTP=%d Err=%d (agrega https://api.telegram.org en Opciones->EA)", code, GetLastError());
}

//+------------------------------------------------------------------+
//| Persistencia de posiciones y estadísticas MFE/MAE                |
//+------------------------------------------------------------------+
string GVPrefix(const int slotIdx)
{
   return StringFormat("SMCA700_%I64u_S%02d_", InpMagic, slotIdx);
}

string PosGV(const ulong posId, const string tag)
{
   return StringFormat("SMCA700_%I64u_%s_%I64u", InpMagic, tag, posId);
}

int FindPosTrack(const ulong posId)
{
   if(posId == 0) return -1;
   for(int i = 0; i < g_posTrackCount; i++)
      if(g_posTracks[i].posId == posId) return i;
   return -1;
}

int EnsurePosTrack(const ulong posId, const string sym, const string eng, const int dir,
                   const datetime oTime, const double oPrice, const double lots)
{
   int k = FindPosTrack(posId);
   if(k >= 0) return k;

   if(g_posTrackCount >= TRACKED_POS_MAX)
   {
      for(int i = 1; i < TRACKED_POS_MAX; i++)
         g_posTracks[i - 1] = g_posTracks[i];
      g_posTrackCount = TRACKED_POS_MAX - 1;
   }
   k = g_posTrackCount++;
   g_posTracks[k].posId         = posId;
   g_posTracks[k].symbol        = sym;
   g_posTracks[k].engineTag     = eng;
   g_posTracks[k].dir           = dir;
   g_posTracks[k].openTime      = oTime;
   g_posTracks[k].openPrice     = oPrice;
   g_posTracks[k].lots          = lots;
   g_posTracks[k].rDist         = GlobalVariableCheck(PosGV(posId, "R"))    ? GlobalVariableGet(PosGV(posId, "R"))    : 0.0;
   g_posTracks[k].rUSD          = GlobalVariableCheck(PosGV(posId, "RUSD")) ? GlobalVariableGet(PosGV(posId, "RUSD")) : 0.0;
   g_posTracks[k].mfeR          = GlobalVariableCheck(PosGV(posId, "MFE"))  ? GlobalVariableGet(PosGV(posId, "MFE"))  : 0.0;
   g_posTracks[k].maeR          = GlobalVariableCheck(PosGV(posId, "MAE"))  ? GlobalVariableGet(PosGV(posId, "MAE"))  : 0.0;
   g_posTracks[k].entrySpread   = GlobalVariableCheck(PosGV(posId, "SPD"))  ? GlobalVariableGet(PosGV(posId, "SPD"))  : 0.0;
   g_posTracks[k].fibRatio      = GlobalVariableCheck(PosGV(posId, "FIB"))  ? GlobalVariableGet(PosGV(posId, "FIB"))  : 0.0;
   g_posTracks[k].score         = GlobalVariableCheck(PosGV(posId, "SCR"))  ? (int)GlobalVariableGet(PosGV(posId, "SCR")) : 0;
   g_posTracks[k].partialDone   = GlobalVariableCheck(PosGV(posId, "PD"))   && (GlobalVariableGet(PosGV(posId, "PD")) > 0.5);
   g_posTracks[k].newsProtected = false;
   return k;
}

void SavePosTrackGVs(const int k)
{
   if(k < 0 || k >= g_posTrackCount) return;
   ulong pid = g_posTracks[k].posId;
   GlobalVariableSet(PosGV(pid, "R"),    g_posTracks[k].rDist);
   GlobalVariableSet(PosGV(pid, "RUSD"), g_posTracks[k].rUSD);
   GlobalVariableSet(PosGV(pid, "MFE"),  g_posTracks[k].mfeR);
   GlobalVariableSet(PosGV(pid, "MAE"),  g_posTracks[k].maeR);
   GlobalVariableSet(PosGV(pid, "SPD"),  g_posTracks[k].entrySpread);
   GlobalVariableSet(PosGV(pid, "FIB"),  g_posTracks[k].fibRatio);
   GlobalVariableSet(PosGV(pid, "SCR"),  (double)g_posTracks[k].score);
   GlobalVariableSet(PosGV(pid, "PD"),   g_posTracks[k].partialDone ? 1.0 : 0.0);
}

void RemovePosTrackAndGVs(const ulong posId)
{
   GlobalVariableDel(PosGV(posId, "R"));
   GlobalVariableDel(PosGV(posId, "RUSD"));
   GlobalVariableDel(PosGV(posId, "MFE"));
   GlobalVariableDel(PosGV(posId, "MAE"));   // Auditoría §4.1: normalizado (antes pidSafe)
   GlobalVariableDel(PosGV(posId, "SPD"));
   GlobalVariableDel(PosGV(posId, "FIB"));
   GlobalVariableDel(PosGV(posId, "SCR"));
   GlobalVariableDel(PosGV(posId, "PD"));

   int k = FindPosTrack(posId);
   if(k < 0) return;
   for(int i = k + 1; i < g_posTrackCount; i++)
      g_posTracks[i - 1] = g_posTracks[i];
   g_posTrackCount--;
}


bool IsPositionStillOpenById(const ulong posId)
{
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if((ulong)PositionGetInteger(POSITION_IDENTIFIER) == posId)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Diario CSV de operaciones cerradas                               |
//+------------------------------------------------------------------+
void WriteCSVJournalRow(const PosTrack &pt, const datetime closeTime, const double closePrice,
                        const double netProfit, const string closeReason)
{
   if(!InpEnableCSVJournal) return;
   string fname = SanitizeFilename(InpCSVPrefix + "_" + _Symbol + ".csv");
   int fh = FileOpen(fname, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
   if(fh == INVALID_HANDLE) return;

   if(FileSize(fh) == 0)
   {
      FileWrite(fh, "posId", "symbol", "engine", "dir", "openTime", "closeTime",
                "openPrice", "closePrice", "lots", "riskUSD", "netProfit", "R_mult",
                "MFE_R", "MAE_R", "spreadAtEntry", "fibRatio", "score", "reason");
   }
   else
   {
      FileSeek(fh, 0, SEEK_END);
   }

   int dig = (int)SymbolInfoInteger(pt.symbol, SYMBOL_DIGITS);
   double rMult = (pt.rUSD > 0.01) ? (netProfit / pt.rUSD) : 0.0;
   FileWrite(fh,
             (string)pt.posId,
             pt.symbol,
             pt.engineTag,
             (pt.dir == 1 ? "BUY" : "SELL"),
             TimeToString(pt.openTime, TIME_DATE | TIME_SECONDS),
             TimeToString(closeTime, TIME_DATE | TIME_SECONDS),
             DoubleToString(pt.openPrice, dig),
             DoubleToString(closePrice, dig),
             DoubleToString(pt.lots, 2),
             DoubleToString(pt.rUSD, 2),
             DoubleToString(netProfit, 2),
             DoubleToString(rMult, 2),
             DoubleToString(pt.mfeR, 2),
             DoubleToString(pt.maeR, 2),
             DoubleToString(pt.entrySpread, dig),
             DoubleToString(pt.fibRatio, 3),
             (string)pt.score,
             closeReason);
   FileClose(fh);
}

//+------------------------------------------------------------------+
//| Caché de señales y guardias por slot                             |
//+------------------------------------------------------------------+
void SaveSignalCache(const int idx)
{
   if(g_isTester) return;
   string p = GVPrefix(idx);
   GlobalVariableSet(p + "DIR",  (double)g_slots[idx].signalDir);
   GlobalVariableSet(p + "SCR",  (double)g_slots[idx].score);
   GlobalVariableSet(p + "ENT",  g_slots[idx].entryPrice);
   GlobalVariableSet(p + "SL",   g_slots[idx].slPrice);
   GlobalVariableSet(p + "TP1",  g_slots[idx].tp1);
   GlobalVariableSet(p + "TP2",  g_slots[idx].tp2);
   GlobalVariableSet(p + "TP3",  g_slots[idx].tp3);
   GlobalVariableSet(p + "FHI",  g_slots[idx].fibHigh);
   GlobalVariableSet(p + "FLO",  g_slots[idx].fibLow);
   GlobalVariableSet(p + "POC",  g_slots[idx].vpPOC);
   GlobalVariableSet(p + "VAL",  g_slots[idx].vpVAL);
   GlobalVariableSet(p + "VAH",  g_slots[idx].vpVAH);
   GlobalVariableSet(p + "TIME", (double)g_slots[idx].signalTime);
   GlobalVariableSet(p + "LCK",  g_slots[idx].signalLocked ? 1.0 : 0.0);
   GlobalVariableSet(p + "PUNT", (double)g_slots[idx].pauseUntil);
   GlobalVariableSet(p + "LSL",  (double)g_slots[idx].lastSLTime);
   GlobalVariableSet(p + "CSL",  (double)g_slots[idx].consecSL);
   GlobalVariableSet(p + "EN",   g_slots[idx].enabled ? 1.0 : 0.0);
}

void LoadSignalCache(const int idx)
{
   if(g_isTester) return;
   string p = GVPrefix(idx);
   if(GlobalVariableCheck(p + "DIR"))
   {
      g_slots[idx].signalDir    = (int)GlobalVariableGet(p + "DIR");
      g_slots[idx].score        = (int)GlobalVariableGet(p + "SCR");
      g_slots[idx].entryPrice   = GlobalVariableGet(p + "ENT");
      g_slots[idx].slPrice      = GlobalVariableGet(p + "SL");
      g_slots[idx].tp1          = GlobalVariableGet(p + "TP1");
      g_slots[idx].tp2          = GlobalVariableGet(p + "TP2");
      g_slots[idx].tp3          = GlobalVariableGet(p + "TP3");
      if(GlobalVariableCheck(p + "FHI")) g_slots[idx].fibHigh = GlobalVariableGet(p + "FHI");
      if(GlobalVariableCheck(p + "FLO")) g_slots[idx].fibLow  = GlobalVariableGet(p + "FLO");
      if(GlobalVariableCheck(p + "POC")) g_slots[idx].vpPOC   = GlobalVariableGet(p + "POC");
      if(GlobalVariableCheck(p + "VAL")) g_slots[idx].vpVAL   = GlobalVariableGet(p + "VAL");
      if(GlobalVariableCheck(p + "VAH")) g_slots[idx].vpVAH   = GlobalVariableGet(p + "VAH");
      g_slots[idx].signalTime   = (datetime)GlobalVariableGet(p + "TIME");
      g_slots[idx].signalLocked = (GlobalVariableGet(p + "LCK") > 0.5);
   }
   if(GlobalVariableCheck(p + "PUNT")) g_slots[idx].pauseUntil = (datetime)GlobalVariableGet(p + "PUNT");
   if(GlobalVariableCheck(p + "LSL"))  g_slots[idx].lastSLTime = (datetime)GlobalVariableGet(p + "LSL");
   if(GlobalVariableCheck(p + "CSL"))  g_slots[idx].consecSL   = (int)GlobalVariableGet(p + "CSL");
   if(GlobalVariableCheck(p + "EN"))   g_slots[idx].enabled    = (GlobalVariableGet(p + "EN") > 0.5);
}

//+------------------------------------------------------------------+
//| Resolución de símbolos y utilidades de mercado                   |
//+------------------------------------------------------------------+
bool IsSymbolAlreadyLoaded(const string sym)
{
   string low = LowerStr(sym);
   for(int i = 0; i < g_totalSlots; i++)
      if(g_slots[i].isValid && LowerStr(g_slots[i].symbol) == low)
         return true;
   return false;
}

string ResolveBrokerSymbol(const string wantedRaw)
{
   string wanted = TrimStr(wantedRaw);
   if(StringLen(wanted) == 0) return "";
   if(SymbolSelect(wanted, true)) return wanted;

   string wantLow = LowerStr(wanted);
   int totalAll = SymbolsTotal(false);

   for(int i = 0; i < totalAll; i++)
   {
      string sName = SymbolName(i, false);
      if(LowerStr(sName) == wantLow && SymbolSelect(sName, true))
         return sName;
   }

   string compactWant = wantLow;
   StringReplace(compactWant, " ", "");
   StringReplace(compactWant, "_", "");
   StringReplace(compactWant, "+", "");

   for(int i = 0; i < totalAll; i++)
   {
      string sName = SymbolName(i, false);
      string sComp = LowerStr(sName);
      StringReplace(sComp, " ", "");
      StringReplace(sComp, "_", "");

      if(StringFind(sComp, compactWant) >= 0)
      {
         bool wUp   = (StringFind(compactWant, "up") >= 0);
         bool wDown = (StringFind(compactWant, "down") >= 0);
         bool sUp   = (StringFind(sComp, "up") >= 0);
         bool sDown = (StringFind(sComp, "down") >= 0);
         if((wUp && !sUp) || (wDown && !sDown) || (wUp && sDown) || (wDown && sUp)) continue;
         if(IsSymbolAlreadyLoaded(sName)) continue;
         if(SymbolSelect(sName, true)) return sName;
      }
   }
   return "";
}

int FindSlotBySymbol(const string sym)
{
   string low = LowerStr(sym);
   for(int i = 0; i < g_totalSlots; i++)
      if(g_slots[i].isValid && LowerStr(g_slots[i].symbol) == low)
         return i;
   return -1;
}

double NormPrice(const string sym, const double price)
{
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double tickSize = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize > 0.0)
      return NormalizeDouble(MathRound(price / tickSize) * tickSize, digits);
   return NormalizeDouble(price, digits);
}

double NormLotFloor(const string sym, const double rawLot)
{
   double vmin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double vmax  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(vmin <= 0.0)  vmin = 0.01;
   if(vmax <= 0.0)  vmax = 100.0;
   if(vstep <= 0.0) vstep = 0.01;

   double lot = MathFloor(MathMin(vmax, rawLot) / vstep + 1e-8) * vstep;
   if(lot < vmin) return 0.0;
   int lotDigits = (vstep >= 1.0) ? 0 : ((vstep >= 0.1) ? 1 : ((vstep >= 0.01) ? 2 : 3));
   return NormalizeDouble(lot, lotDigits);
}

double GetRiskUSDPerPriceUnit(const string sym, const double lot)
{
   double tickValLoss = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickValLoss <= 0.0) tickValLoss = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0) tickSize = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(tickValLoss <= 0.0 || tickSize <= 0.0 || lot <= 0.0) return 0.0;
   return (tickValLoss / tickSize) * lot;
}

ENUM_ORDER_TYPE_FILLING GetBestFilling(const string sym)
{
   uint mode = (uint)SymbolInfoInteger(sym, SYMBOL_FILLING_MODE);
   if((mode & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK) return ORDER_FILLING_FOK;
   if((mode & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

double GetSynthMaxSLPoints(const string sym)
{
   string low = LowerStr(sym);
   if(StringFind(low, "150") >= 0)  return InpSynth150MaxSLPts;
   if(StringFind(low, "1000") >= 0) return InpSynth1000MaxSLPts;
   if(StringFind(low, "300") >= 0 || StringFind(low, "600") >= 0) return InpSynth300MaxSLPts;
   return 0.0;
}

int GetSynthPostSpikeWaitBars(const string sym)
{
   string low = LowerStr(sym);
   if(StringFind(low, "150") >= 0)  return InpPostSpikeWait150;
   if(StringFind(low, "1000") >= 0) return InpPostSpikeWait1000;
   if(StringFind(low, "600") >= 0)  return InpPostSpikeWait600;
   return InpPostSpikeWait300;
}

bool IsSynth150(const string sym)
{
   return (StringFind(LowerStr(sym), "150") >= 0);
}

//+------------------------------------------------------------------+
//| Inicialización y liberación de slots e indicadores               |
//+------------------------------------------------------------------+
void InitSlotDefaults(const int idx, const string name, const string resolvedSym,
                      const bool isSynth, const double fixedLot, const double commPerLot)
{
   g_slots[idx].configuredName = TrimStr(name);
   g_slots[idx].symbol         = resolvedSym;
   g_slots[idx].isValid        = (StringLen(resolvedSym) > 0);
   g_slots[idx].isSynth        = isSynth;
   g_slots[idx].engineTag      = isSynth ? "SPK" : "SMC";
   g_slots[idx].enabled        = isSynth ? true : ((idx == SLOT_DJ30) ? InpDJ30StartOn : InpGoldStartOn);
   g_slots[idx].fixedLot       = fixedLot;
   g_slots[idx].commPerLot     = commPerLot;
   g_slots[idx].onlyBuy        = false;
   g_slots[idx].onlySell       = false;

   if(isSynth)
   {
      string low = LowerStr(g_slots[idx].configuredName);
      bool isUp = (StringFind(low, "up") >= 0);
      bool isDn = (StringFind(low, "down") >= 0);
      if(InpSynthStrategy == SYNTH_MODE_CATCH_SPIKE)
      {
         g_slots[idx].onlyBuy  = isUp;
         g_slots[idx].onlySell = isDn;
      }
      else
      {
         g_slots[idx].onlyBuy  = isDn;
         g_slots[idx].onlySell = isUp;
         if(InpFadeSkip150 && IsSynth150(low))
            g_slots[idx].enabled = false;
      }
   }

   g_slots[idx].hMA_Fast    = INVALID_HANDLE;
   g_slots[idx].hMA_Mid     = INVALID_HANDLE;
   g_slots[idx].hMA_Slow    = INVALID_HANDLE;
   g_slots[idx].hMA_HTF     = INVALID_HANDLE;
   g_slots[idx].hATR_Entry  = INVALID_HANDLE;
   g_slots[idx].hMACD_Entry = INVALID_HANDLE;
   g_slots[idx].hRSI_Entry  = INVALID_HANDLE;
   g_slots[idx].hSAR_Entry  = INVALID_HANDLE;
   g_slots[idx].hNexus_IC   = INVALID_HANDLE;

   g_slots[idx].signalDir        = 0;
   g_slots[idx].score            = 0;
   g_slots[idx].maxScore         = isSynth ? 4 : 7;
   g_slots[idx].entryPrice       = 0.0;
   g_slots[idx].slPrice          = 0.0;
   g_slots[idx].tp1 = g_slots[idx].tp2 = g_slots[idx].tp3 = 0.0;
   g_slots[idx].plannedLot       = 0.0;
   g_slots[idx].plannedRiskUSD   = 0.0;
   g_slots[idx].fibHigh = g_slots[idx].fibLow = 0.0;
   g_slots[idx].lastFibRatio     = 0.0;
   g_slots[idx].vpPOC = g_slots[idx].vpVAL = g_slots[idx].vpVAH = 0.0;
   g_slots[idx].lastMedTR        = 0.0;
   g_slots[idx].avgSpread        = 0.0;
   g_slots[idx].structLevel      = 0.0;
   g_slots[idx].lastBosBull      = false;
   g_slots[idx].lastBosBear      = false;
   g_slots[idx].lastEvalBar      = 0;
   g_slots[idx].signalTime       = 0;
   g_slots[idx].signalLocked     = false;
   g_slots[idx].statusReason     = g_slots[idx].isValid ? "ESPERANDO" : "N/A";
   g_slots[idx].setupTag         = g_slots[idx].engineTag;

   g_slots[idx].lastOpenTime     = 0;
   g_slots[idx].lastCloseTime    = 0;
   g_slots[idx].lastLossTime     = 0;
   g_slots[idx].lastSLTime       = 0;
   g_slots[idx].lastCloseBarTime = 0;
   g_slots[idx].pauseUntil       = 0;
   g_slots[idx].consecSL         = 0;
   g_slots[idx].dailySLCount     = 0;
   g_slots[idx].lastRetryBar     = 0;
   g_slots[idx].lastRetryTime    = 0;
   g_slots[idx].retriesThisBar   = 0;

   g_slots[idx].openCount        = 0;
   g_slots[idx].openPnL          = 0.0;
   g_slots[idx].openDir          = 0;
   g_slots[idx].openEntry        = 0.0;
   g_slots[idx].openSL           = 0.0;
   g_slots[idx].openTP           = 0.0;
   g_slots[idx].slInProfit       = false;

   if(!g_slots[idx].isValid) return;

   ENUM_TIMEFRAMES tf = GetSlotTF(idx);
   g_slots[idx].hMA_Slow   = iMA(g_slots[idx].symbol, tf, InpEMASlowPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_slots[idx].hATR_Entry = iATR(g_slots[idx].symbol, tf, 14);
   g_slots[idx].hRSI_Entry = iRSI(g_slots[idx].symbol, tf, InpRSIPeriod, PRICE_CLOSE);

   if(!isSynth)
   {
      g_slots[idx].hMA_Fast    = iMA(g_slots[idx].symbol, tf, InpEMAFastPeriod, 0, MODE_EMA, PRICE_CLOSE);
      g_slots[idx].hMA_Mid     = iMA(g_slots[idx].symbol, tf, InpEMAMidPeriod,  0, MODE_EMA, PRICE_CLOSE);
      g_slots[idx].hMA_HTF     = iMA(g_slots[idx].symbol, InpHTF, InpEMASlowPeriod, 0, MODE_EMA, PRICE_CLOSE);
      g_slots[idx].hMACD_Entry = iMACD(g_slots[idx].symbol, tf, InpMACDFast, InpMACDSlow, InpMACDSignal, PRICE_CLOSE);
      g_slots[idx].hSAR_Entry  = iSAR(g_slots[idx].symbol, tf, InpSARStep, InpSARMax);

      if(InpUseNexusICustom && StringLen(TrimStr(InpNexusIndName)) > 0)
      {
         g_slots[idx].hNexus_IC = iCustom(g_slots[idx].symbol, tf, TrimStr(InpNexusIndName));
         if(g_slots[idx].hNexus_IC == INVALID_HANDLE)
            PrintFormat("[NEXUS] No se pudo cargar '%s' en %s (Err=%d). Usando motor SMC nativo.",
                        InpNexusIndName, g_slots[idx].symbol, GetLastError());
      }
   }

   LoadSignalCache(idx);
}

void ReleaseAllHandles()
{
   for(int i = 0; i < g_totalSlots; i++)
   {
      if(g_slots[i].hMA_Fast    != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hMA_Fast);    g_slots[i].hMA_Fast    = INVALID_HANDLE; }
      if(g_slots[i].hMA_Mid     != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hMA_Mid);     g_slots[i].hMA_Mid     = INVALID_HANDLE; }
      if(g_slots[i].hMA_Slow    != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hMA_Slow);    g_slots[i].hMA_Slow    = INVALID_HANDLE; }
      if(g_slots[i].hMA_HTF     != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hMA_HTF);     g_slots[i].hMA_HTF     = INVALID_HANDLE; }
      if(g_slots[i].hATR_Entry  != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hATR_Entry);  g_slots[i].hATR_Entry  = INVALID_HANDLE; }
      if(g_slots[i].hMACD_Entry != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hMACD_Entry); g_slots[i].hMACD_Entry = INVALID_HANDLE; }
      if(g_slots[i].hRSI_Entry  != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hRSI_Entry);  g_slots[i].hRSI_Entry  = INVALID_HANDLE; }
      if(g_slots[i].hSAR_Entry  != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hSAR_Entry);  g_slots[i].hSAR_Entry  = INVALID_HANDLE; }
      if(g_slots[i].hNexus_IC   != INVALID_HANDLE) { IndicatorRelease(g_slots[i].hNexus_IC);   g_slots[i].hNexus_IC   = INVALID_HANDLE; }
   }
}

//+------------------------------------------------------------------+
//| Noticias Económicas USD (MT5 nativo + protección posiciones)     |
//+------------------------------------------------------------------+
bool IsNewsAlerted(const ulong valueId)
{
   for(int i = 0; i < g_alertedNewsCount; i++)
      if(g_alertedNewsIDs[i] == valueId) return true;
   return false;
}

void MarkNewsAlerted(const ulong valueId)
{
   if(valueId == 0 || IsNewsAlerted(valueId)) return;
   if(g_alertedNewsCount < ALERTED_NEWS_MAX)
      g_alertedNewsIDs[g_alertedNewsCount++] = valueId;
   else
   {
      for(int i = 1; i < ALERTED_NEWS_MAX; i++)
         g_alertedNewsIDs[i - 1] = g_alertedNewsIDs[i];
      g_alertedNewsIDs[ALERTED_NEWS_MAX - 1] = valueId;
   }
}

long ServerToColombiaOffsetSec()
{
   long srv = (long)TimeTradeServer();
   long gmt = (long)TimeGMT();
   if(srv <= 0 || gmt <= 0) return -5 * 3600;
   long diff = gmt - srv;
   long rounded = (long)(MathRound((double)diff / 1800.0) * 1800.0);
   return rounded - 5 * 3600;
}

string FormatCalendarMultiplier(const ENUM_CALENDAR_EVENT_MULTIPLIER mult)
{
   switch(mult)
   {
      case CALENDAR_MULTIPLIER_THOUSANDS: return "K";
      case CALENDAR_MULTIPLIER_MILLIONS:  return "M";
      case CALENDAR_MULTIPLIER_BILLIONS:  return "B";
      case CALENDAR_MULTIPLIER_TRILLIONS: return "T";
      default:                            return "";
   }
}

string FormatCalendarVal(const bool hasVal, const double val, const MqlCalendarEvent &ev)
{
   if(!hasVal) return "-";
   string s = DoubleToString(val, (int)ev.digits) + FormatCalendarMultiplier(ev.multiplier);
   if(ev.unit == CALENDAR_UNIT_PERCENT) s += "%";
   return s;
}

void UpdateUSDNewsCache(const bool force = false)
{
   if(g_isTester)
   {
      g_newsBlockedMajors = false;
      g_newsProtectNow    = false;
      g_newsBannerText    = "Calendario USD omitido en Strategy Tester.";
      return;
   }
   if(!force && (TimeLocal() - g_lastNewsRefresh < MathMax(15, InpNewsRefreshSec)))
      return;
   g_lastNewsRefresh = TimeLocal();

   ArrayResize(g_news, 0);
   g_newsBlockedMajors = false;
   g_newsProtectNow    = false;
   g_newsBannerText    = "Sin eventos USD de alto impacto en ventana critica.";
   g_newsStatusMsg     = "";

   datetime nowSrv = ServerTimeNow();
   MqlCalendarValue vals[];
   ResetLastError();
   int total = CalendarValueHistory(vals, nowSrv - 3600, nowSrv + 24 * 3600, "US", "USD");
   if(total < 0)
   {
      g_newsBannerText = "Error calendario USD MT5.";
      g_newsStatusMsg  = StringFormat("CalendarValueHistory err=%d", GetLastError());
      return;
   }
   if(total == 0)
   {
      g_newsStatusMsg = "Sin eventos USD programados (24 h).";
      return;
   }

   long colOff = ServerToColombiaOffsetSec();
   ENUM_CALENDAR_EVENT_IMPORTANCE minImp = InpNewsIncludeModerate ? CALENDAR_IMPORTANCE_MODERATE : CALENDAR_IMPORTANCE_HIGH;
   int kept = 0;

   for(int i = 0; i < total; i++)
   {
      MqlCalendarEvent ev;
      if(!CalendarEventById(vals[i].event_id, ev)) continue;
      if(ev.importance < minImp) continue;

      ArrayResize(g_news, kept + 1);
      g_news[kept].valueId    = vals[i].id;
      g_news[kept].timeSrv    = vals[i].time;
      g_news[kept].timeCol    = vals[i].time + (datetime)colOff;
      g_news[kept].importance = ev.importance;
      g_news[kept].name       = ev.name;
      g_news[kept].forecast   = FormatCalendarVal(vals[i].HasForecastValue(), vals[i].GetForecastValue(), ev);
      g_news[kept].prev       = FormatCalendarVal(vals[i].HasPreviousValue(), vals[i].GetPreviousValue(), ev);
      g_news[kept].actual     = FormatCalendarVal(vals[i].HasActualValue(),   vals[i].GetActualValue(),   ev);

      bool triggersBlock = (ev.importance == CALENDAR_IMPORTANCE_HIGH) ||
                           (InpNewsBlockModerate && ev.importance == CALENDAR_IMPORTANCE_MODERATE);
      if(triggersBlock)
      {
         long secUntil = (long)(vals[i].time - nowSrv);
         if(secUntil <= (long)InpNewsBlockMinBefore * 60 && secUntil >= -(long)InpNewsBlockMinAfter * 60)
         {
            g_newsBlockedMajors = true;
            g_newsBannerText = StringFormat("ALERTA USD: %s (DJ30/XAUUSD+ PAUSADOS)", ShortenStr(ev.name, 40));

            if(secUntil <= (long)InpNewsProtectMinBefore * 60 && secUntil >= -60)
               g_newsProtectNow = true;

            if(InpNewsTelegramAlert && secUntil >= -60 && !IsNewsAlerted(vals[i].id))
            {
               MarkNewsAlerted(vals[i].id);
               int minsLeft = (int)MathMax(0.0, MathCeil((double)secUntil / 60.0));
               QueueTelegram(StringFormat("ALERTA NOTICIA USD (%s) en %d min\n%s\nCOL: %s | SRV: %s\nMajors pausados -%dm/+%dm.",
                                          (ev.importance == CALENDAR_IMPORTANCE_HIGH ? "ALTO" : "MEDIO"),
                                          minsLeft, ev.name,
                                          TimeToString(g_news[kept].timeCol, TIME_MINUTES),
                                          TimeToString(g_news[kept].timeSrv, TIME_MINUTES),
                                          InpNewsBlockMinBefore, InpNewsBlockMinAfter));
            }
         }
         else if(!g_newsBlockedMajors && secUntil > 0 && secUntil <= 3600)
         {
            g_newsBannerText = StringFormat("PROXIMA EN %d min: %s", (int)(secUntil / 60), ShortenStr(ev.name, 40));
         }
      }
      kept++;
   }

   for(int i = 0; i < kept - 1; i++)
      for(int j = i + 1; j < kept; j++)
         if(g_news[j].timeSrv < g_news[i].timeSrv)
         {
            NewsDisplayItem tmp = g_news[i];
            g_news[i] = g_news[j];
            g_news[j] = tmp;
         }
}

bool IsNewsBlockedForSlot(const int idx)
{
   if(idx < 0 || idx >= g_totalSlots || g_slots[idx].isSynth) return false;
   return g_newsBlockedMajors;
}

//+------------------------------------------------------------------+
//| Sesiones Londres/NY y Rollover (hora servidor)                   |
//+------------------------------------------------------------------+
bool IsRolloverBlocked(const bool isSynth)
{
   if(isSynth || !InpUseRolloverFilter) return false;
   MqlDateTime dt;
   TimeToStruct(ServerTimeNow(), dt);
   if(InpRolloverStartHour > InpRolloverEndHour)
      return (dt.hour >= InpRolloverStartHour || dt.hour < InpRolloverEndHour);
   return (dt.hour >= InpRolloverStartHour && dt.hour < InpRolloverEndHour);
}

bool IsInTradingSession(const bool isSynth)
{
   if(isSynth || !InpUseSessionFilter) return true;
   MqlDateTime dt;
   TimeToStruct(ServerTimeNow(), dt);
   if(dt.day_of_week == 0 || dt.day_of_week == 6) return false;

   bool inS1 = (dt.hour >= InpSess1StartHour && dt.hour < InpSess1EndHour);
   bool inS2 = (dt.hour >= InpSess2StartHour && dt.hour < InpSess2EndHour);
   return (inS1 || inS2);
}

//+------------------------------------------------------------------+
//| Historial real filtrado ESTRICTAMENTE por Magic Number           |
//+------------------------------------------------------------------+
void SyncHistoryCooldowns()
{
   datetime now = ServerTimeNow();
   datetime from = now - (datetime)(InpHistoryLookbackDays * 86400);
   string rstKey = StringFormat("SMCA700_%I64u_CDRSTM", InpMagic);
   if(!g_isTester && GlobalVariableCheck(rstKey))
      g_cdResetTime = (datetime)GlobalVariableGet(rstKey);

   int todayKey  = GetDayKey(now);
   g_dailyDayKey = todayKey;
   g_dailyPnL    = 0.0;

   for(int i = 0; i < g_totalSlots; i++)
   {
      g_slots[i].lastOpenTime  = 0;
      g_slots[i].lastCloseTime = 0;
      g_slots[i].lastLossTime  = 0;
      g_slots[i].lastSLTime    = 0;
      g_slots[i].consecSL      = 0;
      g_slots[i].dailySLCount  = 0;
      g_slots[i].pauseUntil    = 0;
   }

   if(HistorySelect(from, now + 60))
   {
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0) continue;

         // Filtro ESTRICTO: solo operaciones de ESTE EA
         if(!IsBotMagic((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC))) continue;

         string sym = HistoryDealGetString(deal, DEAL_SYMBOL);
         int idx    = FindSlotBySymbol(sym);
         if(idx < 0) continue;

         long entry  = HistoryDealGetInteger(deal, DEAL_ENTRY);
         long reason = HistoryDealGetInteger(deal, DEAL_REASON);
         datetime dt = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
         ulong posId = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
         double net  = HistoryDealGetDouble(deal, DEAL_PROFIT)
                     + HistoryDealGetDouble(deal, DEAL_COMMISSION)
                     + HistoryDealGetDouble(deal, DEAL_SWAP)
                     + HistoryDealGetDouble(deal, DEAL_FEE);

         if(entry == DEAL_ENTRY_IN)
         {
            if(dt > g_cdResetTime && dt > g_slots[idx].lastOpenTime)
               g_slots[idx].lastOpenTime = dt;
         }
         else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
         {
            bool isToday = (GetDayKey(dt) == todayKey);
            if(isToday) g_dailyPnL += net;

            if(dt <= g_cdResetTime) continue;

            // Ignorar cierres parciales para el contador de SL/cooldown si sigue abierta
            if(IsPositionStillOpenById(posId)) continue;

            if(dt > g_slots[idx].lastCloseTime)
            {
               g_slots[idx].lastCloseTime    = dt;
               g_slots[idx].lastCloseBarTime = iTime(g_slots[idx].symbol, GetSlotTF(idx), 0);
            }

            double rUSD = GlobalVariableCheck(PosGV(posId, "RUSD")) ? GlobalVariableGet(PosGV(posId, "RUSD")) : 0.0;
            double lossThresh = (rUSD > 0.0) ? (rUSD * InpBECountLossThresholdR) : 0.25;
            bool realLoss = (net <= -lossThresh);

            if(realLoss && dt > g_slots[idx].lastLossTime)
               g_slots[idx].lastLossTime = dt;

            if(reason == DEAL_REASON_SL && realLoss)
            {
               g_slots[idx].consecSL++;
               if(isToday) g_slots[idx].dailySLCount++;
               if(dt > g_slots[idx].lastSLTime)
                  g_slots[idx].lastSLTime = dt;
            }
            else if(net > 0.0)
            {
               g_slots[idx].consecSL = 0;
            }
         }
      }
   }

   for(int i = 0; i < g_totalSlots; i++)
   {
      if(!g_slots[i].isValid) continue;
      if(g_slots[i].lastSLTime > 0)
         g_slots[i].pauseUntil = MathMax(g_slots[i].pauseUntil, g_slots[i].lastSLTime + InpCooldownAfterSLSec);
      if(g_slots[i].lastLossTime > 0)
         g_slots[i].pauseUntil = MathMax(g_slots[i].pauseUntil, g_slots[i].lastLossTime + InpCooldownAfterLossSec);
      if(g_slots[i].consecSL >= InpMaxConsecSLPerSym && g_slots[i].lastSLTime > 0)
         g_slots[i].pauseUntil = MathMax(g_slots[i].pauseUntil, g_slots[i].lastSLTime + InpPauseAfterMaxSLSec);
      SaveSignalCache(i);
   }

   g_dayStartBalance = MathMax(0.01, AccountInfoDouble(ACCOUNT_BALANCE) - g_dailyPnL);
   RefreshOpenPositions();
   UpdateDailyLockState();
}

void UpdateDailyLockState()
{
   datetime now = ServerTimeNow();
   int today = GetDayKey(now);
   if(today != g_dailyDayKey)
   {
      g_dailyDayKey     = today;
      g_dailyPnL        = 0.0;
      g_dayStartBalance = MathMax(0.01, AccountInfoDouble(ACCOUNT_BALANCE));
      g_dailyLocked     = false;
      g_dailyLockMsg    = "";
      for(int i = 0; i < g_totalSlots; i++)
         g_slots[i].dailySLCount = 0;
   }

   double openPnLAll = 0.0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(IsBotMagic((ulong)PositionGetInteger(POSITION_MAGIC)))
         openPnLAll += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   double effTarget  = GetEffectiveDailyTargetUSD();
   double effMaxLoss = GetEffectiveDailyMaxLossUSD();
   double equityDelta = g_dailyPnL + openPnLAll;

   if(effTarget > 0.0 && g_dailyPnL >= effTarget)
   {
      g_dailyLocked  = true;
      g_dailyLockMsg = "META OK";
   }
   else if(effMaxLoss > 0.0 && equityDelta <= -effMaxLoss)
   {
      g_dailyLocked  = true;
      g_dailyLockMsg = "STOP DIA";
   }
   else
   {
      g_dailyLocked  = false;
      g_dailyLockMsg = "";
   }
}

void RefreshOpenPositions()
{
   for(int i = 0; i < g_totalSlots; i++)
   {
      g_slots[i].openCount  = 0;
      g_slots[i].openPnL    = 0.0;
      g_slots[i].openDir    = 0;
      g_slots[i].openEntry  = 0.0;
      g_slots[i].openSL     = 0.0;
      g_slots[i].openTP     = 0.0;
      g_slots[i].slInProfit = false;
   }

   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      // Filtro ESTRICTO: solo posiciones de ESTE EA
      if(!IsBotMagic((ulong)PositionGetInteger(POSITION_MAGIC))) continue;

      string sym = PositionGetString(POSITION_SYMBOL);
      int idx    = FindSlotBySymbol(sym);
      if(idx < 0) continue;

      ulong  posId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      long   ptype = PositionGetInteger(POSITION_TYPE);
      double op    = PositionGetDouble(POSITION_PRICE_OPEN);
      double osl   = PositionGetDouble(POSITION_SL);
      double otp   = PositionGetDouble(POSITION_TP);
      double vol   = PositionGetDouble(POSITION_VOLUME);
      datetime oT  = (datetime)PositionGetInteger(POSITION_TIME);
      double pnl   = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      EnsurePosTrack(posId, sym, g_slots[idx].engineTag, (ptype == POSITION_TYPE_BUY ? 1 : -1), oT, op, vol);

      g_slots[idx].openCount++;
      g_slots[idx].openPnL  += pnl;
      g_slots[idx].openDir   = (ptype == POSITION_TYPE_BUY) ? 1 : -1;
      g_slots[idx].openEntry = op;
      g_slots[idx].openSL    = osl;
      g_slots[idx].openTP    = otp;
      g_slots[idx].slInProfit = (osl > 0.0) && ((ptype == POSITION_TYPE_BUY && osl >= op) || (ptype == POSITION_TYPE_SELL && osl <= op));
   }
}

int GetTotalBotOpenPositions()
{
   int c = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(IsBotMagic((ulong)PositionGetInteger(POSITION_MAGIC))) c++;
   }
   return c;
}

//+------------------------------------------------------------------+
//| Análisis cuantitativo: Mediana TR sin spikes + VP corregido      |
//+------------------------------------------------------------------+
double CalcMedianNoSpikeTR(const string sym, const ENUM_TIMEFRAMES tf, const int lookback)
{
   int lb = MathMax(12, lookback);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, tf, 1, lb, rates);
   if(copied < 10) return 0.0;

   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double tr[];
   ArrayResize(tr, copied);
   for(int i = 0; i < copied; i++)
      tr[i] = MathMax(rates[i].high - rates[i].low, pt);

   ArraySort(tr);
   double med = tr[copied / 2];
   if(med <= 0.0) return 0.0;

   double clean[];
   int n = 0;
   for(int i = 0; i < copied; i++)
   {
      if(tr[i] <= med * InpSpikeExcludeMult)
      {
         ArrayResize(clean, n + 1);
         clean[n++] = tr[i];
      }
   }
   if(n < 5) return med;
   ArraySort(clean);
   return clean[n / 2];
}

//--- Volume Profile corregido: distribuye el tick_volume proporcionalmente en low..high
void CalcVolumeProfileCorrected(const MqlRates &rates[], const int count, const int startShift,
                                const int bins, double &outPOC, double &outVAL, double &outVAH)
{
   outPOC = 0.0; outVAL = 0.0; outVAH = 0.0;
   if(count <= startShift + 5 || bins < 4) return;

   int endShift = MathMin(count - 1, startShift + InpVPLookback - 1);
   double hi = -DBL_MAX, lo = DBL_MAX;
   for(int i = startShift; i <= endShift; i++)
   {
      if(rates[i].high > hi) hi = rates[i].high;
      if(rates[i].low  < lo) lo = rates[i].low;
   }
   double range = hi - lo;
   if(range <= 0.0) return;

   double volHist[];
   ArrayResize(volHist, bins);
   ArrayInitialize(volHist, 0.0);
   double step = range / (double)bins;
   double totalVol = 0.0;

   for(int i = startShift; i <= endShift; i++)
   {
      double v = (double)rates[i].tick_volume;
      if(v <= 0.0) v = 1.0;
      double cLo = rates[i].low;
      double cHi = rates[i].high;
      double cRng = cHi - cLo;

      if(cRng <= 1e-9)
      {
         int b = MathMax(0, MathMin(bins - 1, (int)((cLo - lo) / step)));
         volHist[b] += v;
      }
      else
      {
         int bStart = MathMax(0, MathMin(bins - 1, (int)((cLo - lo) / step)));
         int bEnd   = MathMax(0, MathMin(bins - 1, (int)((cHi - lo) / step)));
         for(int b = bStart; b <= bEnd; b++)
         {
            double binLo = lo + b * step;
            double binHi = binLo + step;
            double overlap = MathMin(cHi, binHi) - MathMax(cLo, binLo);
            if(overlap > 0.0)
               volHist[b] += v * (overlap / cRng);
         }
      }
      totalVol += v;
   }
   if(totalVol <= 0.0) return;

   int bestBin = 0;
   double maxVol = -1.0;
   for(int b = 0; b < bins; b++)
      if(volHist[b] > maxVol) { maxVol = volHist[b]; bestBin = b; }

   outPOC = lo + (bestBin + 0.5) * step;

   double targetVol = totalVol * MathMax(0.50, MathMin(0.90, InpVPValueAreaPct));
   int loIdx = bestBin, hiIdx = bestBin;
   double accVol = volHist[bestBin];
   while(accVol < targetVol && (loIdx > 0 || hiIdx < bins - 1))
   {
      double nextLo = (loIdx > 0) ? volHist[loIdx - 1] : -1.0;
      double nextHi = (hiIdx < bins - 1) ? volHist[hiIdx + 1] : -1.0;
      if(nextHi >= nextLo && hiIdx < bins - 1) { hiIdx++; accVol += volHist[hiIdx]; }
      else if(loIdx > 0)                       { loIdx--; accVol += volHist[loIdx]; }
      else break;
   }
   outVAL = lo + loIdx * step;
   outVAH = lo + (hiIdx + 1) * step;
}

//+------------------------------------------------------------------+
//| Cooldown / tope diario / throttle de reintentos                  |
//+------------------------------------------------------------------+
bool IsSlotInCooldown(const int idx, string &reasonOut)
{
   datetime now = ServerTimeNow();
   if(InpMaxSLsPerSymDay > 0 && g_slots[idx].dailySLCount >= InpMaxSLsPerSymDay)
   {
      reasonOut = StringFormat("MAX SL DIA (%d/%d)", g_slots[idx].dailySLCount, InpMaxSLsPerSymDay);
      return true;
   }
   if(g_slots[idx].pauseUntil > now)
   {
      int rem = (int)(g_slots[idx].pauseUntil - now);
      reasonOut = StringFormat("CD %dm%02ds", rem / 60, rem % 60);
      return true;
   }
   if(g_slots[idx].lastOpenTime > 0 && (now - g_slots[idx].lastOpenTime) < InpSignalCooldownSec)
   {
      int rem = InpSignalCooldownSec - (int)(now - g_slots[idx].lastOpenTime);
      reasonOut = StringFormat("CD %dm%02ds", rem / 60, rem % 60);
      return true;
   }
   if(InpWaitNewBarAfterClose && g_slots[idx].lastCloseBarTime > 0)
   {
      if(iTime(g_slots[idx].symbol, GetSlotTF(idx), 0) == g_slots[idx].lastCloseBarTime)
      {
         reasonOut = "ESPERA VELA";
         return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| Cálculo real: SL por invalidación + Lote dinámico + Comisión ECN |
//+------------------------------------------------------------------+
bool CalcDynamicLotAndSL(const int idx, const int dir, const double entryPrice,
                         const double medTR, const double structLevel,
                         double &outSL, double &outLot, double &outRiskUSD)
{
   string sym = g_slots[idx].symbol;
   bool isBuy = (dir == 1);
   double pt  = SymbolInfoDouble(sym, SYMBOL_POINT);
   double stopLvl = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * pt;

   MqlTick tNow;
   if(!SymbolInfoTick(sym, tNow) || tNow.ask <= 0.0 || tNow.bid <= 0.0) return false;
   double spread = tNow.ask - tNow.bid;
   if(medTR <= 0.0 || pt <= 0.0) return false;

   double minStopPx = MathMax(stopLvl * 1.25, spread * 2.0);
   double padPrice  = MathMax(medTR * InpSLPadMedTRMult, spread * 1.8);
   double distChosen = 0.0;

   if(g_slots[idx].isSynth)
   {
      double mult = InpSynthSL_MedTRMult;
      if(IsSynth150(sym)) mult *= InpSynth150SLBonusMult;
      distChosen = MathMax(medTR * mult, minStopPx);
      double maxPts = GetSynthMaxSLPoints(sym);
      if(maxPts > 0.0 && distChosen > maxPts)
         distChosen = MathMax(minStopPx, maxPts);
   }
   else
   {
      // Motor A: invalidación estructural real (MathMax, nunca recorta SL al ruido)
      double distDrift  = MathMax(medTR * InpMajorSL_MedTRMult, minStopPx);
      double distStruct = distDrift;
      if(structLevel > 0.0)
      {
         double slCand = isBuy ? (structLevel - padPrice) : (structLevel + padPrice);
         bool validSide = isBuy ? (slCand < entryPrice - minStopPx * 0.5)
                                : (slCand > entryPrice + minStopPx * 0.5);
         if(validSide) distStruct = MathAbs(entryPrice - slCand);
      }

      distChosen = MathMax(distStruct, distDrift);
      if(idx == SLOT_GOLD && InpGoldMinSLPrice > 0.0)
         distChosen = MathMax(distChosen, InpGoldMinSLPrice);

      if(distChosen > medTR * InpMajorMaxSL_MedTRMult)
      {
         g_slots[idx].statusReason = "SL>MAX_ATR";
         return false;
      }
   }

   // Validar spread vs distancia SL
   if(distChosen <= 0.0 || (spread / distChosen) > InpMaxSpreadSLRatio)
   {
      g_slots[idx].statusReason = "SPD>SL";
      return false;
   }

   double usdPer1LotPriceUnit = GetRiskUSDPerPriceUnit(sym, 1.0);
   if(usdPer1LotPriceUnit <= 0.0) return false;

   double lossPer1Lot = distChosen * usdPer1LotPriceUnit + g_slots[idx].commPerLot;
   if(lossPer1Lot <= 0.0) return false;

   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double targetRisk  = balance * (InpRiskPctPerTrade / 100.0);
   double hardMaxRisk = balance * (InpMaxHardRiskPct / 100.0);
   double vmin        = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(vmin <= 0.0) vmin = 0.01;

   double lot = 0.0;
   if(InpUseDynamicLot)
   {
      lot = NormLotFloor(sym, targetRisk / lossPer1Lot);
      if(lot <= 0.0)
      {
         double minLotRisk = vmin * lossPer1Lot;
         if(InpAllowMinLotWithinCap && minLotRisk <= hardMaxRisk)
            lot = vmin;
         else
         {
            g_slots[idx].statusReason = "LOTE>RIESGO";
            return false;
         }
      }
   }
   else
   {
      lot = NormLotFloor(sym, g_slots[idx].fixedLot);
      if(lot <= 0.0) lot = vmin;
      if(lot * lossPer1Lot > hardMaxRisk)
      {
         g_slots[idx].statusReason = "LOTE>RIESGO";
         return false;
      }
   }

   // Verificación real de margen libre
   ENUM_ORDER_TYPE oType = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double reqMargin = 0.0;
   if(OrderCalcMargin(oType, sym, lot, entryPrice, reqMargin))
   {
      double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(reqMargin > freeM * 0.90)
      {
         g_slots[idx].statusReason = "SIN MARGEN";
         return false;
      }
   }

   outLot     = lot;
   outSL      = NormPrice(sym, isBuy ? (entryPrice - distChosen) : (entryPrice + distChosen));
   outRiskUSD = lot * lossPer1Lot;
   return (MathAbs(entryPrice - outSL) >= minStopPx * 0.90);
}

bool BuildTradeLevels(const int idx, const int dir, const double medTR, const double structLvl,
                      double &outEntry, double &outSL, double &tp1, double &tp2, double &tp3,
                      double &outLot, double &outRiskUSD)
{
   string sym = g_slots[idx].symbol;
   MqlTick tick;
   if(!SymbolInfoTick(sym, tick) || tick.ask <= 0.0 || tick.bid <= 0.0) return false;

   outEntry = (dir == 1) ? tick.ask : tick.bid;
   if(!CalcDynamicLotAndSL(idx, dir, outEntry, medTR, structLvl, outSL, outLot, outRiskUSD))
      return false;

   double slDist = MathAbs(outEntry - outSL);
   double sgn    = (dir == 1) ? 1.0 : -1.0;
   double serverTPR = g_slots[idx].isSynth ? InpServerTP_R_Synth : InpServerTP_R_Major;

   // Para TP1 BE añadimos compensación de comisión en precio (aprox.)
   double commPriceOff = 0.0;
   double usdPerUnitLot = GetRiskUSDPerPriceUnit(sym, outLot);
   if(usdPerUnitLot > 0.0 && g_slots[idx].commPerLot > 0.0)
      commPriceOff = (g_slots[idx].commPerLot * outLot) / usdPerUnitLot;

   tp1 = NormPrice(sym, outEntry + sgn * (slDist * InpTP1_R + commPriceOff));
   tp2 = NormPrice(sym, outEntry + sgn * slDist * InpTP2_R);
   tp3 = NormPrice(sym, outEntry + sgn * slDist * InpTP3_R);

   if(serverTPR > 0.0 && serverTPR < InpMinRR * 0.98)
   {
      g_slots[idx].statusReason = "RR LOW";
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
//| Lectura opcional de SMC Nexus Market Structure (iCustom)         |
//+------------------------------------------------------------------+
bool ReadNexusStructure(const int idx, int &outExtDir, int &outIntDir, bool &outBosBull, bool &outBosBear)
{
   outExtDir = 0; outIntDir = 0; outBosBull = false; outBosBear = false;
   if(g_slots[idx].hNexus_IC == INVALID_HANDLE) return false;

   double bExt[], bBosE[], bChE[], bInt[], bBosI[], bChI[];
   ArraySetAsSeries(bExt,  true); ArraySetAsSeries(bBosE, true); ArraySetAsSeries(bChE, true);
   ArraySetAsSeries(bInt,  true); ArraySetAsSeries(bBosI, true); ArraySetAsSeries(bChI, true);

   if(CopyBuffer(g_slots[idx].hNexus_IC, 0, 1, 5, bExt)  < 5 ||
      CopyBuffer(g_slots[idx].hNexus_IC, 1, 1, 5, bBosE) < 5 ||
      CopyBuffer(g_slots[idx].hNexus_IC, 2, 1, 5, bChE)  < 5 ||
      CopyBuffer(g_slots[idx].hNexus_IC, 3, 1, 5, bInt)  < 5 ||
      CopyBuffer(g_slots[idx].hNexus_IC, 4, 1, 5, bBosI) < 5 ||
      CopyBuffer(g_slots[idx].hNexus_IC, 5, 1, 5, bChI)  < 5)
      return false;

   outExtDir = (bExt[0] > 0.5) ? 1 : ((bExt[0] < -0.5) ? -1 : 0);
   outIntDir = (bInt[0] > 0.5) ? 1 : ((bInt[0] < -0.5) ? -1 : 0);

   for(int k = 0; k < 5; k++)
   {
      if((bBosE[k] != EMPTY_VALUE && bBosE[k] > 0.0) || (bChE[k] != EMPTY_VALUE && bChE[k] > 0.0) ||
         (bBosI[k] != EMPTY_VALUE && bBosI[k] > 0.0) || (bChI[k] != EMPTY_VALUE && bChI[k] > 0.0))
      {
         if(outExtDir == 1 || outIntDir == 1)  outBosBull = true;
         if(outExtDir == -1 || outIntDir == -1) outBosBear = true;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| Validación spread en vivo (usado en evaluación Y antes de orden) |
//+------------------------------------------------------------------+
bool CheckLiveSpreadOK(const int idx, string &reasonOut)
{
   string sym = g_slots[idx].symbol;
   MqlTick tick;
   if(!SymbolInfoTick(sym, tick) || tick.ask <= 0.0 || tick.bid <= 0.0)
   {
      reasonOut = "NO TICK";
      return false;
   }
   double curSpread = tick.ask - tick.bid;
   if(g_slots[idx].avgSpread <= 0.0) g_slots[idx].avgSpread = curSpread;

   if(!g_slots[idx].isSynth)
   {
      if(idx == SLOT_GOLD && InpMaxSpreadPriceGold > 0.0 && curSpread > InpMaxSpreadPriceGold)
      {
         reasonOut = "SPREAD ALTO";
         return false;
      }
      if(idx == SLOT_DJ30 && InpMaxSpreadPriceDJ30 > 0.0 && curSpread > InpMaxSpreadPriceDJ30)
      {
         reasonOut = "SPREAD ALTO";
         return false;
      }
      if(g_slots[idx].avgSpread > 0.0 && curSpread > g_slots[idx].avgSpread * InpMaxSpreadRatio)
      {
         reasonOut = "SPD ANOM";
         return false;
      }
   }
   else
   {
      if(g_slots[idx].lastMedTR > 0.0 && curSpread > g_slots[idx].lastMedTR * InpSynthMaxSpreadMedTR)
      {
         reasonOut = "SPD>DRIFT";
         return false;
      }
   }
   return true;
}

