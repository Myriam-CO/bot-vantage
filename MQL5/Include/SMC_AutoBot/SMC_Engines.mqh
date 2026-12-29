//+------------------------------------------------------------------+
//| SMC_Engines.mqh - Motor A (SMC) y Motor B (sintético)           |
//| Extraído sin cambios de lógica de SMC_AutoBot v7.00 (archivo único)|
//| Requiere: inputs, structs y globals definidos en SMC_AutoBot.mq5  |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| MOTOR A: SMC Real + 3xEMA + SAR + MACD + RSI + VP (DJ30/XAUUSD+) |
//+------------------------------------------------------------------+
void EvaluateSMCSlot(const int idx, const bool forceRecalc)
{
   string sym = g_slots[idx].symbol;
   ENUM_TIMEFRAMES tf = InpEntryTF;

   datetime curBar = iTime(sym, tf, 0);
   if(curBar == 0) return;
   if(!forceRecalc && curBar == g_slots[idx].lastEvalBar) return;

   if(g_slots[idx].openCount > 0 && !forceRecalc)
   {
      g_slots[idx].lastEvalBar  = curBar;
      g_slots[idx].statusReason = (g_slots[idx].openPnL < 0.0) ? "EN PERDIDA" : "EN GANANCIA";
      return;
   }
   g_slots[idx].lastEvalBar = curBar;

   int needBars = MathMax(InpSMCLookback + 10, MathMax(InpFibLookback + 10, InpVPLookback + 10));
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, tf, 0, needBars, rates);
   if(copied < 60)
   {
      g_slots[idx].statusReason = "SIN HIST";
      return;
   }

   double maF[], maM[], maS[], maH[], atrB[], macdM[], macdS[], rsiB[], sarB[];
   ArraySetAsSeries(maF, true);   ArraySetAsSeries(maM, true);  ArraySetAsSeries(maS, true);
   ArraySetAsSeries(maH, true);   ArraySetAsSeries(atrB, true); ArraySetAsSeries(macdM, true);
   ArraySetAsSeries(macdS, true); ArraySetAsSeries(rsiB, true); ArraySetAsSeries(sarB, true);

   if(CopyBuffer(g_slots[idx].hMA_Fast,    0, 0, 4, maF)   < 4 ||
      CopyBuffer(g_slots[idx].hMA_Mid,     0, 0, 4, maM)   < 4 ||
      CopyBuffer(g_slots[idx].hMA_Slow,    0, 0, 4, maS)   < 4 ||
      CopyBuffer(g_slots[idx].hMA_HTF,     0, 0, 4, maH)   < 4 ||
      CopyBuffer(g_slots[idx].hATR_Entry,  0, 0, 4, atrB)  < 4 ||
      CopyBuffer(g_slots[idx].hMACD_Entry, 0, 0, 4, macdM) < 4 ||
      CopyBuffer(g_slots[idx].hMACD_Entry, 1, 0, 4, macdS) < 4 ||
      CopyBuffer(g_slots[idx].hRSI_Entry,  0, 0, 4, rsiB)  < 4 ||
      CopyBuffer(g_slots[idx].hSAR_Entry,  0, 0, 4, sarB)  < 4)
   {
      g_slots[idx].statusReason = "IND WAIT";
      return;
   }

   double medTR = CalcMedianNoSpikeTR(sym, tf, InpMedTRLookback);
   if(medTR <= 0.0) medTR = atrB[1];
   if(medTR <= 0.0) { g_slots[idx].statusReason = "VOL=0"; return; }
   g_slots[idx].lastMedTR = medTR;

   MqlTick tick;
   if(!SymbolInfoTick(sym, tick) || tick.ask <= 0.0 || tick.bid <= 0.0) return;
   double curSpread = tick.ask - tick.bid;
   if(g_slots[idx].avgSpread <= 0.0) g_slots[idx].avgSpread = curSpread;
   else g_slots[idx].avgSpread = g_slots[idx].avgSpread * 0.90 + curSpread * 0.10;

   // Bloqueos duros de entorno
   if(IsNewsBlockedForSlot(idx))   { g_slots[idx].signalDir = 0; g_slots[idx].statusReason = "NOTICIA USD"; return; }
   if(IsRolloverBlocked(false))    { g_slots[idx].signalDir = 0; g_slots[idx].statusReason = "ROLLOVER";    return; }
   if(!IsInTradingSession(false))  { g_slots[idx].signalDir = 0; g_slots[idx].statusReason = "FUERA SESION"; return; }
   string spdMsg = "";
   if(!CheckLiveSpreadOK(idx, spdMsg)) { g_slots[idx].signalDir = 0; g_slots[idx].statusReason = spdMsg; return; }

   string cdReason = "";
   if(IsSlotInCooldown(idx, cdReason)) { g_slots[idx].signalDir = 0; g_slots[idx].statusReason = cdReason; return; }

   double c1 = rates[1].close, o1 = rates[1].open, h1 = rates[1].high, l1 = rates[1].low;
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double rng1 = MathMax(h1 - l1, pt);
   double lwRatio = (MathMin(o1, c1) - l1) / rng1;
   double uwRatio = (h1 - MathMax(o1, c1)) / rng1;

   // 1) HTF Trend + Triple EMA
   double htfClose = iClose(sym, InpHTF, 1);
   bool htfBull = (htfClose > maH[1] && maH[1] >= maH[3]);
   bool htfBear = (htfClose < maH[1] && maH[1] <= maH[3]);
   bool emaBull = InpRequireEMARibbon ? (maF[1] > maM[1] && maM[1] > maS[1]) : (c1 > maS[1] && maF[1] >= maM[1]);
   bool emaBear = InpRequireEMARibbon ? (maF[1] < maM[1] && maM[1] < maS[1]) : (c1 < maS[1] && maF[1] <= maM[1]);

   // 2) Swings fractales no-repintables (para BOS/CHoCH y Sweep/EQH/EQL)
   double sh1 = 0, sh2 = 0, sl1 = 0, sl2 = 0;
   int shCount = 0, slCount = 0;
   int scanMax = MathMin(copied - 4, InpSMCLookback);
   for(int p = 3; p <= scanMax; p++)
   {
      if(shCount < 2 &&
         rates[p].high > rates[p - 1].high && rates[p].high > rates[p - 2].high &&
         rates[p].high >= rates[p + 1].high && rates[p].high >= rates[p + 2].high)
      {
         if(shCount == 0) sh1 = rates[p].high;
         else             sh2 = rates[p].high;
         shCount++;
      }
      if(slCount < 2 &&
         rates[p].low < rates[p - 1].low && rates[p].low < rates[p - 2].low &&
         rates[p].low <= rates[p + 1].low && rates[p].low <= rates[p + 2].low)
      {
         if(slCount == 0) sl1 = rates[p].low;
         else             sl2 = rates[p].low;
         slCount++;
      }
      if(shCount >= 2 && slCount >= 2) break;
   }

   bool bosBull = false, bosBear = false;
   int nxExt = 0, nxInt = 0;
   if(ReadNexusStructure(idx, nxExt, nxInt, bosBull, bosBear))
   {
      if(nxExt == 1 && nxInt == 1) bosBull = true;
      if(nxExt == -1 && nxInt == -1) bosBear = true;
   }
   else
   {
      int lim = MathMin(InpStructValidBars, copied - 2);
      if(InpStrictBOS)
      {
         // [v7.1] BOS estricto: ruptura en la última vela cerrada con cuerpo a favor
         if(sh1 > 0.0 && rates[1].close > sh1 && rates[1].close > rates[1].open) bosBull = true;
         if(sl1 > 0.0 && rates[1].close < sl1 && rates[1].close < rates[1].open) bosBear = true;
      }
      else
      {
         for(int k = 1; k <= lim; k++)
         {
            if(sh1 > 0.0 && rates[k].close > sh1) bosBull = true;
            if(sl1 > 0.0 && rates[k].close < sl1) bosBear = true;
         }
      }
   }
   g_slots[idx].lastBosBull = bosBull;
   g_slots[idx].lastBosBear = bosBear;

   // 3) Barrido de liquidez (Sweep sobre Swing o EQH/EQL con cierre de vuelta dentro)
   bool eqh = (shCount >= 2 && MathAbs(sh1 - sh2) <= medTR * 0.65);
   bool eql = (slCount >= 2 && MathAbs(sl1 - sl2) <= medTR * 0.65);
   bool sweepBull = false, sweepBear = false;
   double bullStructSL = sl1, bearStructSL = sh1;
   int swLim = MathMin(InpSweepLookback, copied - 2);
   for(int k = 1; k <= swLim; k++)
   {
      if(sl1 > 0.0 && rates[k].low < sl1 && rates[k].close > sl1)
      {
         sweepBull = true;
         if(bullStructSL == 0.0 || rates[k].low < bullStructSL) bullStructSL = rates[k].low;
      }
      if(sh1 > 0.0 && rates[k].high > sh1 && rates[k].close < sh1)
      {
         sweepBear = true;
         if(bearStructSL == 0.0 || rates[k].high > bearStructSL) bearStructSL = rates[k].high;
      }
   }
   if(eql && sl1 > 0.0 && rates[1].low <= MathMin(sl1, sl2) && c1 > MathMin(sl1, sl2)) sweepBull = true;
   if(eqh && sh1 > 0.0 && rates[1].high >= MathMax(sh1, sh2) && c1 < MathMax(sh1, sh2)) sweepBear = true;

   // 4) Mitigación de Order Block o FVG NO mitigado
   bool obFvgBull = false, obFvgBear = false;
   for(int i = 3; i < MathMin(copied - 4, InpSMCLookback) && (!obFvgBull || !obFvgBear); i++)
   {
      // Bullish FVG: low[i-1] > high[i+1]
      if(!obFvgBull && rates[i - 1].low > rates[i + 1].high &&
         (rates[i - 1].low - rates[i + 1].high) >= medTR * InpMinFVGMult)
      {
         double gLo = rates[i + 1].high, gHi = rates[i - 1].low;
         bool mitigated = false;
         for(int k = i - 2; k >= 2; k--)
            if(rates[k].close < gLo) { mitigated = true; break; }
         if(!mitigated && l1 <= gHi && c1 >= gLo)
         {
            obFvgBull = true;
            if(bullStructSL == 0.0 || gLo < bullStructSL) bullStructSL = gLo;
         }
      }
      // Bearish FVG: high[i-1] < low[i+1]
      if(!obFvgBear && rates[i - 1].high < rates[i + 1].low &&
         (rates[i + 1].low - rates[i - 1].high) >= medTR * InpMinFVGMult)
      {
         double gLo = rates[i - 1].high, gHi = rates[i + 1].low;
         bool mitigated = false;
         for(int k = i - 2; k >= 2; k--)
            if(rates[k].close > gHi) { mitigated = true; break; }
         if(!mitigated && h1 >= gLo && c1 <= gHi)
         {
            obFvgBear = true;
            if(bearStructSL == 0.0 || gHi > bearStructSL) bearStructSL = gHi;
         }
      }
      // Bullish OB
      if(!obFvgBull && rates[i].close < rates[i].open &&
         rates[i - 1].close > rates[i - 1].open &&
         (rates[i - 1].close - rates[i - 1].open) >= medTR * InpSMCDispMult &&
         rates[i - 1].close > rates[i].high)
      {
         double zLo = rates[i].low, zHi = rates[i].high;
         bool broken = false;
         for(int k = i - 2; k >= 2; k--)
            if(rates[k].close < zLo) { broken = true; break; }
         if(!broken && l1 <= zHi && c1 >= zLo)
         {
            obFvgBull = true;
            if(bullStructSL == 0.0 || zLo < bullStructSL) bullStructSL = zLo;
         }
      }
      // Bearish OB
      if(!obFvgBear && rates[i].close > rates[i].open &&
         rates[i - 1].close < rates[i - 1].open &&
         (rates[i - 1].open - rates[i - 1].close) >= medTR * InpSMCDispMult &&
         rates[i - 1].close < rates[i].low)
      {
         double zLo = rates[i].low, zHi = rates[i].high;
         bool broken = false;
         for(int k = i - 2; k >= 2; k--)
            if(rates[k].close > zHi) { broken = true; break; }
         if(!broken && h1 >= zLo && c1 <= zHi)
         {
            obFvgBear = true;
            if(bearStructSL == 0.0 || zHi > bearStructSL) bearStructSL = zHi;
         }
      }
   }

   // 5) Fibonacci OTE con DIRECCIÓN DEL IMPULSO VERIFICADA
   double swingHi = -DBL_MAX, swingLo = DBL_MAX;
   int hiBar = 2, loBar = 2;
   for(int s = 2; s <= InpFibLookback + 1 && s < copied; s++)
   {
      if(rates[s].high > swingHi) { swingHi = rates[s].high; hiBar = s; }
      if(rates[s].low  < swingLo) { swingLo = rates[s].low;  loBar = s; }
   }
   double fibRange = swingHi - swingLo;
   g_slots[idx].fibHigh = swingHi;
   g_slots[idx].fibLow  = swingLo;

   // Series array: índice MAYOR = más antiguo!
   // Impulso alcista: mínimo ocurrió antes (loBar > hiBar).
   // Impulso bajista: máximo ocurrió antes (hiBar > loBar).
   bool bullImpulseValid = (fibRange > 0.0 && loBar > hiBar);
   bool bearImpulseValid = (fibRange > 0.0 && hiBar > loBar);
   double buyRetrace  = bullImpulseValid ? ((swingHi - c1) / fibRange) : -1.0;
   double sellRetrace = bearImpulseValid ? ((c1 - swingLo) / fibRange) : -1.0;

   // 6) Vela de rechazo/impulso + Parabolic SAR (plantilla)
   bool sarBull = (sarB[1] < c1);
   bool sarBear = (sarB[1] > c1);
   bool bullCandle = ((c1 > o1 && (c1 - o1) >= medTR * 0.45 && uwRatio < 0.45) || (lwRatio >= InpMinRejWickRatio && c1 >= l1 + rng1 * 0.50));
   bool bearCandle = ((c1 < o1 && (o1 - c1) >= medTR * 0.45 && lwRatio < 0.45) || (uwRatio >= InpMinRejWickRatio && c1 <= h1 - rng1 * 0.50));

   // 7) MACD (12,26,9) + RSI (14) + Volume Profile corregido
   double poc = 0, val = 0, vah = 0;
   CalcVolumeProfileCorrected(rates, copied, 2, InpVPBins, poc, val, vah);
   g_slots[idx].vpPOC = poc;
   g_slots[idx].vpVAL = val;
   g_slots[idx].vpVAH = vah;

   double hist1 = macdM[1] - macdS[1];
   double hist2 = macdM[2] - macdS[2];
   double vpTol = medTR * 0.80;
   bool momBull = (hist1 >= hist2 && rsiB[1] >= 40.0 && rsiB[1] <= InpRSIBuyMax) ||
                  (val > 0.0 && l1 <= val + vpTol && c1 >= val - vpTol && rsiB[1] <= InpRSIBuyMax);
   bool momBear = (hist1 <= hist2 && rsiB[1] <= 60.0 && rsiB[1] >= InpRSISellMin) ||
                  (vah > 0.0 && h1 >= vah - vpTol && c1 <= vah + vpTol && rsiB[1] >= InpRSISellMin);

   // --- Puntuación BUY (0..7) ---
   // [v7.1] Zona OTE efectiva: estricta 0.618-0.786 o la configurada por input
   double fibMinEff = InpUseStrictOTE ? 0.618 : InpFibMinZone;
   double fibMaxEff = InpUseStrictOTE ? 0.786 : InpFibMaxZone;
   int buyScore = 0; string buyMiss = "";
   if(htfBull && emaBull) buyScore++; else buyMiss += "EMA ";
   if(bosBull)            buyScore++; else buyMiss += "BOS ";
   if(sweepBull)          buyScore++; else buyMiss += "SWP ";
   if(obFvgBull)          buyScore++; else buyMiss += "OB ";
   if(bullImpulseValid && buyRetrace >= fibMinEff && buyRetrace <= fibMaxEff) buyScore++; else buyMiss += "FIB ";
   if(bullCandle && sarBull) buyScore++; else buyMiss += "SAR ";
   if(momBull)            buyScore++; else buyMiss += "MOM ";

   // --- Puntuación SELL (0..7) ---
   int sellScore = 0; string sellMiss = "";
   if(htfBear && emaBear) sellScore++; else sellMiss += "EMA ";
   if(bosBear)            sellScore++; else sellMiss += "BOS ";
   if(sweepBear)          sellScore++; else sellMiss += "SWP ";
   if(obFvgBear)          sellScore++; else sellMiss += "OB ";
   if(bearImpulseValid && sellRetrace >= fibMinEff && sellRetrace <= fibMaxEff) sellScore++; else sellMiss += "FIB ";
   if(bearCandle && sarBear) sellScore++; else sellMiss += "SAR ";
   if(momBear)            sellScore++; else sellMiss += "MOM ";

   int chosenDir = (buyScore >= sellScore) ? 1 : -1;
   int bestScore = (chosenDir == 1) ? buyScore : sellScore;
   string missStr = (chosenDir == 1) ? buyMiss : sellMiss;
   g_slots[idx].score        = bestScore;
   g_slots[idx].maxScore     = 7;
   g_slots[idx].lastFibRatio = (chosenDir == 1) ? MathMax(0.0, buyRetrace) : MathMax(0.0, sellRetrace);
   g_slots[idx].structLevel  = (chosenDir == 1) ? bullStructSL : bearStructSL;
   g_slots[idx].setupTag     = "SMC " + (chosenDir == 1 ? (sweepBull ? "SWEEP" : "TREND") : (sweepBear ? "SWEEP" : "TREND"));

   if(bestScore >= InpSMCMinScore)
   {
      double ent, sl, tp1, tp2, tp3, lot, rUSD;
      if(BuildTradeLevels(idx, chosenDir, medTR, g_slots[idx].structLevel, ent, sl, tp1, tp2, tp3, lot, rUSD))
      {
         g_slots[idx].signalDir      = chosenDir;
         g_slots[idx].entryPrice     = ent;
         g_slots[idx].slPrice        = sl;
         g_slots[idx].tp1            = tp1;
         g_slots[idx].tp2            = tp2;
         g_slots[idx].tp3            = tp3;
         g_slots[idx].plannedLot     = lot;
         g_slots[idx].plannedRiskUSD = rUSD;
         g_slots[idx].signalTime     = ServerTimeNow();
         g_slots[idx].signalLocked   = true;
         g_slots[idx].statusReason   = StringFormat("SMC %s %d/7", (chosenDir == 1 ? "BUY" : "SELL"), bestScore);
         SaveSignalCache(idx);
         if(!g_isTester && idx == FindSlotBySymbol(_Symbol) && InpDrawChartLevels)
            DrawLevelsOnCurrentChart(idx);
         return;
      }
      g_slots[idx].signalDir = 0;
      return;
   }

   g_slots[idx].signalDir    = 0;
   g_slots[idx].signalLocked = false;
   g_slots[idx].statusReason = "SMC | FALTA " + TrimStr(missStr);
}

//+------------------------------------------------------------------+
//| MOTOR B: Estadístico Sintéticos (SpikeUp/SpikeDown en M1)        |
//+------------------------------------------------------------------+
void EvaluateSynthSlot(const int idx, const bool forceRecalc)
{
   string sym = g_slots[idx].symbol;
   ENUM_TIMEFRAMES tf = InpSynthTF;

   datetime curBar = iTime(sym, tf, 0);
   if(curBar == 0) return;
   if(!forceRecalc && curBar == g_slots[idx].lastEvalBar) return;

   if(g_slots[idx].openCount > 0 && !forceRecalc)
   {
      g_slots[idx].lastEvalBar  = curBar;
      g_slots[idx].statusReason = (g_slots[idx].openPnL < 0.0) ? "EN PERDIDA" : "EN GANANCIA";
      return;
   }
   g_slots[idx].lastEvalBar = curBar;

   int waitBars = GetSynthPostSpikeWaitBars(sym);
   int needBars = MathMax(InpMedTRLookback + 10, waitBars + 25);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, tf, 0, needBars, rates);
   if(copied < 25) { g_slots[idx].statusReason = "SIN HIST"; return; }

   double maS[], atrB[], rsiB[];
   ArraySetAsSeries(maS, true); ArraySetAsSeries(atrB, true); ArraySetAsSeries(rsiB, true);
   if(CopyBuffer(g_slots[idx].hMA_Slow,   0, 0, 3, maS)  < 3 ||
      CopyBuffer(g_slots[idx].hATR_Entry, 0, 0, 3, atrB) < 3 ||
      CopyBuffer(g_slots[idx].hRSI_Entry, 0, 0, 3, rsiB) < 3)
   {
      g_slots[idx].statusReason = "IND WAIT";
      return;
   }

   double medTR = CalcMedianNoSpikeTR(sym, tf, InpMedTRLookback);
   if(medTR <= 0.0) medTR = atrB[1];
   if(medTR <= 0.0) { g_slots[idx].statusReason = "VOL=0"; return; }
   g_slots[idx].lastMedTR = medTR;

   MqlTick tick;
   if(!SymbolInfoTick(sym, tick) || tick.ask <= 0.0 || tick.bid <= 0.0) return;
   double curSpread = tick.ask - tick.bid;
   if(g_slots[idx].avgSpread <= 0.0) g_slots[idx].avgSpread = curSpread;
   else g_slots[idx].avgSpread = g_slots[idx].avgSpread * 0.90 + curSpread * 0.10;

   if(InpSynthStrategy == SYNTH_MODE_FADE_DRIFT && InpFadeSkip150 && IsSynth150(sym))
   {
      g_slots[idx].signalDir = 0;
      g_slots[idx].statusReason = "FADE OMITE 150";
      return;
   }

   string cdReason = "";
   if(IsSlotInCooldown(idx, cdReason)) { g_slots[idx].signalDir = 0; g_slots[idx].statusReason = cdReason; return; }

   // Verificar si ocurrió un spike recientemente (evita entrar justo tras un pico en contra o a favor)
   bool recentSpike = false;
   double spkThr = medTR * InpSynthSpikeDetectMult;
   for(int b = 1; b <= MathMax(1, waitBars) && b < copied; b++)
   {
      if((rates[b].high - rates[b].low) >= spkThr) { recentSpike = true; break; }
   }

   double c1 = rates[1].close, h1 = rates[1].high, l1 = rates[1].low;
   double rng1 = h1 - l1;
   bool spdOK  = (curSpread <= medTR * InpSynthMaxSpreadMedTR);
   bool calmOK = (rng1 <= medTR * InpSynthCalmBarMult);

   int chosenDir = g_slots[idx].onlyBuy ? 1 : (g_slots[idx].onlySell ? -1 : 0);
   if(chosenDir == 0) { g_slots[idx].statusReason = "SIN DIR"; return; }

   int score = 0; string miss = "";

   if(InpSynthStrategy == SYNTH_MODE_CATCH_SPIKE)
   {
      g_slots[idx].setupTag = "CAZA SPIKE";
      // 1) No entrar inmediatamente después de un spike
      if(!recentSpike) score++; else miss += "POS_SPK ";
      // 2) Costo spread razonable frente a la deriva normal
      if(spdOK)        score++; else miss += "SPD ";
      // 3) Vela previa en deriva tranquila (NO exige vela verde en SpikeUp!)
      if(calmOK)       score++; else miss += "VOL ";
      // 4) No perseguir rebote extendido por encima/debajo de EMA50
      bool notChasing = (chosenDir == 1) ? (c1 <= maS[1] + medTR * 0.6) : (c1 >= maS[1] - medTR * 0.6);
      if(notChasing)   score++; else miss += "EXT ";
   }
   else
   {
      g_slots[idx].setupTag = "FADE DRIFT";
      // Operar la deriva lenta: entrar justo tras spike reciente agotado con vela tranquila
      if(recentSpike)  score++; else miss += "WAIT_SPK ";
      if(spdOK)        score++; else miss += "SPD ";
      if(calmOK)       score++; else miss += "CALM ";
      bool rsiOk = (chosenDir == -1) ? (rsiB[1] >= 52.0) : (rsiB[1] <= 48.0);
      if(rsiOk)        score++; else miss += "RSI ";
   }

   g_slots[idx].score    = score;
   g_slots[idx].maxScore = 4;

   if(score >= InpSynthMinScore && !recentSpike)
   {
      double ent, sl, tp1, tp2, tp3, lot, rUSD;
      if(BuildTradeLevels(idx, chosenDir, medTR, 0.0, ent, sl, tp1, tp2, tp3, lot, rUSD))
      {
         g_slots[idx].signalDir      = chosenDir;
         g_slots[idx].entryPrice     = ent;
         g_slots[idx].slPrice        = sl;
         g_slots[idx].tp1            = tp1;
         g_slots[idx].tp2            = tp2;
         g_slots[idx].tp3            = tp3;
         g_slots[idx].plannedLot     = lot;
         g_slots[idx].plannedRiskUSD = rUSD;
         g_slots[idx].signalTime     = ServerTimeNow();
         g_slots[idx].signalLocked   = true;
         g_slots[idx].statusReason   = StringFormat("SPK %s %d/4", (chosenDir == 1 ? "BUY" : "SELL"), score);
         SaveSignalCache(idx);
         return;
      }
      g_slots[idx].signalDir = 0;
      return;
   }
   else if(InpSynthStrategy == SYNTH_MODE_FADE_DRIFT && score >= InpSynthMinScore)
   {
      double ent, sl, tp1, tp2, tp3, lot, rUSD;
      if(BuildTradeLevels(idx, chosenDir, medTR, 0.0, ent, sl, tp1, tp2, tp3, lot, rUSD))
      {
         g_slots[idx].signalDir      = chosenDir;
         g_slots[idx].entryPrice     = ent;
         g_slots[idx].slPrice        = sl;
         g_slots[idx].tp1            = tp1;
         g_slots[idx].tp2            = tp2;
         g_slots[idx].tp3            = tp3;
         g_slots[idx].plannedLot     = lot;
         g_slots[idx].plannedRiskUSD = rUSD;
         g_slots[idx].signalTime     = ServerTimeNow();
         g_slots[idx].signalLocked   = true;
         g_slots[idx].statusReason   = StringFormat("FADE %s %d/4", (chosenDir == 1 ? "BUY" : "SELL"), score);
         SaveSignalCache(idx);
         return;
      }
      g_slots[idx].signalDir = 0;
      return;
   }

   g_slots[idx].signalDir    = 0;
   g_slots[idx].signalLocked = false;
   g_slots[idx].statusReason = "SPK | " + TrimStr(miss);
}

void EvaluateSlotSignal(const int idx, const bool forceRecalc)
{
   if(idx < 0 || idx >= g_totalSlots || !g_slots[idx].isValid) return;
   if(g_slots[idx].isSynth) EvaluateSynthSlot(idx, forceRecalc);
   else                     EvaluateSMCSlot(idx, forceRecalc);
}
