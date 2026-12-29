//+------------------------------------------------------------------+
//| SMC_Execution.mqh - Ejecución de órdenes y gestión de posiciones |
//| Extraído sin cambios de lógica de SMC_AutoBot v7.00 (archivo único)|
//| Requiere: inputs, structs y globals definidos en SMC_AutoBot.mq5  |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Ejecución robusta con revalidación, retry-throttle y ResultPrice |
//+------------------------------------------------------------------+
bool ExecuteSlotOrder(const int idx, const bool isManualClick)
{
   if(idx < 0 || idx >= g_totalSlots || !g_slots[idx].isValid) return false;
   string sym = g_slots[idx].symbol;
   datetime now = ServerTimeNow();
   datetime curBar = iTime(sym, GetSlotTF(idx), 0);

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))
   {
      g_slots[idx].statusReason = "NO TRADE";
      return false;
   }

   RefreshOpenPositions();
   if(g_slots[idx].openCount >= InpMaxPosPerSymbol)
   {
      g_slots[idx].statusReason = "YA ABIERTA";
      return false;
   }

   if(IsNewsBlockedForSlot(idx) && (!isManualClick || InpBlockManualOnNews))
   {
      g_slots[idx].statusReason = "NOTICIA USD";
      return false;
   }

   if(!isManualClick)
   {
      if(g_dailyLocked) { g_slots[idx].statusReason = g_dailyLockMsg; return false; }
      if(GetTotalBotOpenPositions() >= InpMaxOpenPositions) { g_slots[idx].statusReason = "MAX POS"; return false; }
      string cdMsg = "";
      if(IsSlotInCooldown(idx, cdMsg)) { g_slots[idx].statusReason = cdMsg; return false; }

      // Control anti-spam de reintentos fallidos
      if(g_slots[idx].lastRetryBar != curBar)
      {
         g_slots[idx].lastRetryBar   = curBar;
         g_slots[idx].retriesThisBar = 0;
      }
      if(g_slots[idx].retriesThisBar >= InpMaxRetriesPerBar)
         return false;
      if(g_slots[idx].lastRetryTime > 0 && (now - g_slots[idx].lastRetryTime) < InpOrderRetryCooldownSec)
         return false;
   }

   // Revalidar spread vivo justo antes de abrir
   string spdErr = "";
   if(!isManualClick && !CheckLiveSpreadOK(idx, spdErr))
   {
      g_slots[idx].statusReason  = spdErr;
      g_slots[idx].lastRetryTime = now;
      g_slots[idx].retriesThisBar++;
      return false;
   }

   int dir = g_slots[idx].signalDir;
   if(dir == 0 && isManualClick)
   {
      if(g_slots[idx].onlyBuy)       dir = 1;
      else if(g_slots[idx].onlySell) dir = -1;
      else
      {
         double maH[];
         ArraySetAsSeries(maH, true);
         double htfC = iClose(sym, InpHTF, 1);
         dir = (CopyBuffer(g_slots[idx].hMA_HTF, 0, 0, 2, maH) >= 2 && htfC > 0.0 && maH[1] > 0.0 && htfC < maH[1]) ? -1 : 1;
      }
   }
   if(dir == 0) return false;
   if(g_slots[idx].onlyBuy && dir != 1)   return false;
   if(g_slots[idx].onlySell && dir != -1) return false;

   double medTR = CalcMedianNoSpikeTR(sym, GetSlotTF(idx), InpMedTRLookback);
   if(medTR <= 0.0) medTR = g_slots[idx].lastMedTR;
   if(medTR <= 0.0) { g_slots[idx].statusReason = "VOL WAIT"; return false; }
   g_slots[idx].lastMedTR = medTR;

   double ent, sl, tp1, tp2, tp3, lot, rUSD;
   if(!BuildTradeLevels(idx, dir, medTR, g_slots[idx].structLevel, ent, sl, tp1, tp2, tp3, lot, rUSD))
   {
      g_slots[idx].lastRetryTime = now;
      g_slots[idx].retriesThisBar++;
      return false;
   }

   double slDist    = MathAbs(ent - sl);
   double serverTPR = g_slots[idx].isSynth ? InpServerTP_R_Synth : InpServerTP_R_Major;
   double serverTP  = (serverTPR > 0.0)
                      ? NormPrice(sym, (dir == 1) ? (ent + slDist * serverTPR) : (ent - slDist * serverTPR))
                      : 0.0;

   MqlTick tPre;
   SymbolInfoTick(sym, tPre);
   double entrySpread = (tPre.ask > tPre.bid) ? (tPre.ask - tPre.bid) : 0.0;

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetTypeFilling(GetBestFilling(sym));

   string comment = StringFormat("SMCv7 %s %s %d", g_slots[idx].engineTag, (dir == 1 ? "B" : "S"), g_slots[idx].score);
   bool sent = (dir == 1) ? g_trade.Buy(lot, sym, 0.0, sl, serverTP, comment)
                          : g_trade.Sell(lot, sym, 0.0, sl, serverTP, comment);
   uint rc = g_trade.ResultRetcode();
   bool filled = sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL);

   if(filled)
   {
      double fillPrice = g_trade.ResultPrice();
      if(fillPrice <= 0.0) fillPrice = ent;

      // Recalibrar SL/TP respecto a fillPrice real si hubo slippage relevante
      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      if(MathAbs(fillPrice - ent) > MathMax(pt * 5.0, slDist * 0.08))
      {
         sl = NormPrice(sym, (dir == 1) ? (fillPrice - slDist) : (fillPrice + slDist));
         if(serverTPR > 0.0)
            serverTP = NormPrice(sym, (dir == 1) ? (fillPrice + slDist * serverTPR) : (fillPrice - slDist * serverTPR));
         ulong ordTicket = g_trade.ResultOrder();
         if(PositionSelectByTicket(ordTicket))
            g_trade.PositionModify(ordTicket, sl, serverTP);
      }

      // Capturar posId de forma confiable
      ulong posId = 0;
      ulong ordT = g_trade.ResultOrder();
      if(ordT > 0 && PositionSelectByTicket(ordT))
         posId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(posId == 0)
      {
         ulong dealT = g_trade.ResultDeal();
         if(dealT > 0 && HistoryDealSelect(dealT))
            posId = (ulong)HistoryDealGetInteger(dealT, DEAL_POSITION_ID);
      }
      if(posId == 0) posId = ordT;

      if(posId > 0)
      {
         int k = EnsurePosTrack(posId, sym, g_slots[idx].engineTag, dir, now, fillPrice, lot);
         g_posTracks[k].rDist       = slDist;
         g_posTracks[k].rUSD        = rUSD;
         g_posTracks[k].mfeR        = 0.0;
         g_posTracks[k].maeR        = 0.0;
         g_posTracks[k].entrySpread = entrySpread;
         g_posTracks[k].fibRatio    = g_slots[idx].lastFibRatio;
         g_posTracks[k].score       = g_slots[idx].score;
         g_posTracks[k].partialDone = false;
         SavePosTrackGVs(k);
      }

      g_slots[idx].lastOpenTime   = now;
      g_slots[idx].retriesThisBar = 0;
      g_slots[idx].entryPrice     = fillPrice;
      g_slots[idx].slPrice        = sl;
      g_slots[idx].tp1 = tp1; g_slots[idx].tp2 = tp2; g_slots[idx].tp3 = tp3;
      g_slots[idx].signalLocked   = true;
      g_slots[idx].statusReason   = "ABIERTA";
      SaveSignalCache(idx);

      int dig = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double balPct = (AccountInfoDouble(ACCOUNT_BALANCE) > 0.0) ? (rUSD / AccountInfoDouble(ACCOUNT_BALANCE) * 100.0) : 0.0;
      string msg = StringFormat("[%s] %s %s %.2f\nE:%s | SL:%s ($%.2f / %.2f%%) | TP:%s\nScore:%d/%d | Spd:%s",
                                g_slots[idx].engineTag, (dir == 1 ? "BUY" : "SELL"), sym, lot,
                                DoubleToString(fillPrice, dig), DoubleToString(sl, dig),
                                rUSD, balPct, (serverTP > 0.0 ? DoubleToString(serverTP, dig) : "LIBRE"),
                                g_slots[idx].score, g_slots[idx].maxScore, DoubleToString(entrySpread, dig));
      Print("[ORDER OK] ", msg);
      QueueTelegram(msg);
      return true;
   }

   g_slots[idx].lastRetryTime = now;
   g_slots[idx].retriesThisBar++;
   g_slots[idx].statusReason = "ERR " + (string)rc;
   PrintFormat("[ORDER ERR] %s rc=%u %s", sym, rc, g_trade.ResultRetcodeDescription());
   return false;
}

void CloseSlotPositions(const int idx)
{
   if(idx < 0 || idx >= g_totalSlots || !g_slots[idx].isValid) return;
   string target = LowerStr(g_slots[idx].symbol);
   g_trade.SetExpertMagicNumber(InpMagic);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      // Filtro ESTRICTO Magic Number
      if(!IsBotMagic((ulong)PositionGetInteger(POSITION_MAGIC))) continue;
      if(LowerStr(PositionGetString(POSITION_SYMBOL)) != target) continue;
      g_trade.PositionClose(ticket);
   }
}

void CloseAllPositions()
{
   g_trade.SetExpertMagicNumber(InpMagic);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(IsBotMagic((ulong)PositionGetInteger(POSITION_MAGIC)))
         g_trade.PositionClose(ticket);
   }
}

//+------------------------------------------------------------------+
//| Gestión activa: MFE/MAE, BE neto, Parcial, SAR/MedTR, Spike-Exit |
//+------------------------------------------------------------------+
void ManageOpenPositions()
{
   datetime now = ServerTimeNow();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!IsBotMagic((ulong)PositionGetInteger(POSITION_MAGIC))) continue;

      string sym   = PositionGetString(POSITION_SYMBOL);
      int idx      = FindSlotBySymbol(sym);
      if(idx < 0) continue;

      ulong    posId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      long     type  = PositionGetInteger(POSITION_TYPE);
      double   openP = PositionGetDouble(POSITION_PRICE_OPEN);
      double   sl    = PositionGetDouble(POSITION_SL);
      double   tp    = PositionGetDouble(POSITION_TP);
      double   vol   = PositionGetDouble(POSITION_VOLUME);
      datetime oT    = (datetime)PositionGetInteger(POSITION_TIME);
      int      dir   = (type == POSITION_TYPE_BUY) ? 1 : -1;

      MqlTick tick;
      if(!SymbolInfoTick(sym, tick)) continue;
      double curP = (dir == 1) ? tick.bid : tick.ask;
      double spread = MathMax(0.0, tick.ask - tick.bid);

      int k = EnsurePosTrack(posId, sym, g_slots[idx].engineTag, dir, oT, openP, vol);
      if(g_posTracks[k].rDist <= 0.0 && sl > 0.0)
      {
         bool preBE = (dir == 1 && sl < openP) || (dir == -1 && sl > openP);
         if(preBE)
         {
            g_posTracks[k].rDist = MathAbs(openP - sl);
            g_posTracks[k].rUSD  = g_posTracks[k].rDist * GetRiskUSDPerPriceUnit(sym, vol) + g_slots[idx].commPerLot * vol;
            SavePosTrackGVs(k);
         }
      }
      double rDist = g_posTracks[k].rDist;
      if(rDist <= 0.0) continue;

      double profitDist = (dir == 1) ? (curP - openP) : (openP - curP);
      double curR = profitDist / rDist;

      // Actualizar MFE/MAE
      bool dirtyStats = false;
      if(curR > g_posTracks[k].mfeR) { g_posTracks[k].mfeR = curR; dirtyStats = true; }
      if(curR < g_posTracks[k].maeR) { g_posTracks[k].maeR = curR; dirtyStats = true; }
      if(dirtyStats && !g_isTester) SavePosTrackGVs(k);

      double medTR = (g_slots[idx].lastMedTR > 0.0) ? g_slots[idx].lastMedTR
                                                    : CalcMedianNoSpikeTR(sym, GetSlotTF(idx), InpMedTRLookback);
      if(medTR <= 0.0) medTR = rDist * 0.4;

      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      double minStopDist = MathMax((double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * pt * 1.25, spread * 1.5);
      g_trade.SetExpertMagicNumber(InpMagic);

      // Protección previa a noticias USD de alto impacto (solo DJ30/XAUUSD+)
      if(!g_slots[idx].isSynth && g_newsProtectNow && InpNewsOpenAction != NEWS_OPEN_IGNORE && !g_posTracks[k].newsProtected)
      {
         g_posTracks[k].newsProtected = true;
         if(InpNewsOpenAction == NEWS_OPEN_CLOSE)
         {
            if(g_trade.PositionClose(ticket))
            {
               QueueTelegram(StringFormat("CIERRE PRE-NOTICIA USD: %s (R=%.2f)", sym, curR));
               continue;
            }
         }
         else if(InpNewsOpenAction == NEWS_OPEN_BE && curR > 0.35)
         {
            double commOff = (GetRiskUSDPerPriceUnit(sym, vol) > 0.0) ? (g_slots[idx].commPerLot * vol / GetRiskUSDPerPriceUnit(sym, vol)) : 0.0;
            double beP = NormPrice(sym, openP + dir * (commOff + spread * 1.2));
            bool okBE = (dir == 1) ? (sl < beP - pt && curP - beP > minStopDist) : (sl > beP + pt && beP - curP > minStopDist);
            if(okBE) g_trade.PositionModify(ticket, beP, tp);
         }
      }

      // Motor B: Salida instantánea al capturar SPIKE en CATCH_SPIKE
      if(g_slots[idx].isSynth && InpSynthStrategy == SYNTH_MODE_CATCH_SPIKE && InpSynthExitOnSpike)
      {
         double bOpen0 = iOpen(sym, InpSynthTF, 0);
         double liveSpikeMove = (bOpen0 > 0.0) ? ((dir == 1) ? (curP - bOpen0) : (bOpen0 - curP)) : 0.0;
         bool closedSpike = false;
         datetime t1 = iTime(sym, InpSynthTF, 1);
         if(t1 >= oT - 5)
         {
            double o1 = iOpen(sym, InpSynthTF, 1);
            double c1 = iClose(sym, InpSynthTF, 1);
            double mv1 = (dir == 1) ? (c1 - o1) : (o1 - c1);
            if(mv1 >= medTR * InpSynthSpikeDetectMult) closedSpike = true;
         }
         if((liveSpikeMove >= medTR * InpSynthSpikeDetectMult || closedSpike) && curR >= InpSynthMinSpikeCloseR)
         {
            if(InpSynthCloseImmediately)
            {
               if(g_trade.PositionClose(ticket))
               {
                  QueueTelegram(StringFormat("SPIKE CAPTURADO %s | curR=%.2f", sym, curR));
                  continue;
               }
            }
            else
            {
               double tightSL = NormPrice(sym, curP - dir * MathMax(medTR * 0.80, minStopDist));
               bool better = (dir == 1) ? (tightSL > sl + pt * 5 && tightSL > openP)
                                        : (tightSL < sl - pt * 5 && tightSL < openP);
               if(better) g_trade.PositionModify(ticket, tightSL, tp);
            }
         }
      }

      // Motor B: FADE_DRIFT cierre rápido por tiempo M1
      if(g_slots[idx].isSynth && InpSynthStrategy == SYNTH_MODE_FADE_DRIFT && InpSynthFadeMaxBarsM1 > 0)
      {
         if((int)(now - oT) >= InpSynthFadeMaxBarsM1 * PeriodSeconds(InpSynthTF))
         {
            if(g_trade.PositionClose(ticket)) continue;
         }
      }

      // Motor B: Time-Stop de seguridad opcional (default 0 = DESACTIVADO)
      if(g_slots[idx].isSynth && InpSynthSafetyMaxHoldMin > 0 && curR < 0.15)
      {
         if((int)(now - oT) >= InpSynthSafetyMaxHoldMin * 60)
         {
            if(g_trade.PositionClose(ticket)) continue;
         }
      }

      // 1) Break-Even en TP1 (con buffer de comisión Raw ECN)
      if(InpEnableBreakEven && curR >= InpTP1_R)
      {
         double commOff = 0.0;
         double usdUnit = GetRiskUSDPerPriceUnit(sym, vol);
         if(usdUnit > 0.0 && g_slots[idx].commPerLot > 0.0)
            commOff = (g_slots[idx].commPerLot * vol) / usdUnit;
         double buf  = MathMax(medTR * InpBE_BufferMedTR, spread * 1.2) + commOff;
         double beSL = NormPrice(sym, openP + dir * buf);
         bool needBE = (dir == 1) ? (sl < beSL - pt && curP - beSL > minStopDist)
                                  : (sl > beSL + pt && beSL - curP > minStopDist);
         if(needBE) g_trade.PositionModify(ticket, beSL, tp);
      }

      // 2) Cierre parcial en TP2 (persistido por posId!)
      if(InpEnablePartialClose && curR >= InpTP2_R && !g_posTracks[k].partialDone)
      {
         double vmin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
         double partV = NormLotFloor(sym, vol * (InpPartialClosePercent / 100.0));
         if(partV >= vmin && (vol - partV) >= vmin - 1e-8)
         {
            if(g_trade.PositionClosePartial(ticket, partV))
            {
               g_posTracks[k].partialDone = true;
               SavePosTrackGVs(k);
            }
         }
         else
         {
            g_posTracks[k].partialDone = true; // Volumen mínimo indivisible
            SavePosTrackGVs(k);
         }
      }

      // 3) Trailing Stop por Parabolic SAR (Majors) o MedTR
      if(InpEnableTrailing && curR >= InpTrailStart_R)
      {
         double candSL = curP - dir * MathMax(medTR * InpTrailMedTRMult, minStopDist);
         if(!g_slots[idx].isSynth && InpUseSARTrailingMajors && g_slots[idx].hSAR_Entry != INVALID_HANDLE)
         {
            double sarB[];
            ArraySetAsSeries(sarB, true);
            if(CopyBuffer(g_slots[idx].hSAR_Entry, 0, 1, 2, sarB) >= 2 && sarB[0] > 0.0)
            {
               if((dir == 1 && sarB[0] < curP - minStopDist && sarB[0] > candSL) ||
                  (dir == -1 && sarB[0] > curP + minStopDist && sarB[0] < candSL))
                  candSL = sarB[0];
            }
         }
         double newSL = NormPrice(sym, candSL);
         bool improve = (dir == 1) ? (newSL > sl + pt * 5 && newSL > openP && curP - newSL > minStopDist)
                                   : (newSL < sl - pt * 5 && newSL < openP && newSL - curP > minStopDist);
         if(improve) g_trade.PositionModify(ticket, newSL, tp);
      }
   }
}

