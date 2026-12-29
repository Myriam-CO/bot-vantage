//+------------------------------------------------------------------+
//| SMC_Charts.mqh - Niveles en gráfico y plantilla de símbolo     |
//| Extraído sin cambios de lógica de SMC_AutoBot v7.00 (archivo único)|
//| Requiere: inputs, structs y globals definidos en SMC_AutoBot.mq5  |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Gráficos, Plantilla SMC limpia y Botón VOLVER AL PANEL           |
//+------------------------------------------------------------------+
void RemoveSubwindowMomentumIndicators(const long cid)
{
   if(cid <= 0) return;
   int totalWins = (int)ChartGetInteger(cid, CHART_WINDOWS_TOTAL);
   for(int w = totalWins - 1; w >= 0; w--)
   {
      int indTotal = ChartIndicatorsTotal(cid, w);
      for(int i = indTotal - 1; i >= 0; i--)
      {
         string indName = ChartIndicatorName(cid, w, i);
         string lowName = LowerStr(indName);
         if(StringFind(lowName, "rsi") >= 0 || StringFind(lowName, "macd") >= 0)
            ChartIndicatorDelete(cid, w, indName);
      }
   }
}

void DrawSMCButtonOnChart(const long cid)
{
   if(cid <= 0 || cid == g_panelChartId) return;
   if(ObjectFind(cid, g_backBtnName) < 0)
      ObjectCreate(cid, g_backBtnName, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_XDISTANCE, 175);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_YDISTANCE, 12);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_XSIZE, 160);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_YSIZE, 28);
   ObjectSetString(cid, g_backBtnName, OBJPROP_TEXT, "<- VOLVER AL PANEL");
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_BGCOLOR, CLR_BTN_BLUE);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_BORDER_COLOR, C'28,62,102');
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_FONTSIZE, 8);
   ObjectSetString(cid, g_backBtnName, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_STATE, false);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_HIDDEN, true);
   ObjectSetInteger(cid, g_backBtnName, OBJPROP_ZORDER, 20);
}

void DrawLineAndTextChart(const long cid, const string pfx, const string id, const double price,
                          const color clr, const ENUM_LINE_STYLE style, const string txt, const datetime tEnd)
{
   if(cid <= 0 || price <= 0.0) return;
   string ln = pfx + "L_" + id;
   string tx = pfx + "T_" + id;
   if(ObjectFind(cid, ln) < 0) ObjectCreate(cid, ln, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble(cid, ln, OBJPROP_PRICE, price);
   ObjectSetInteger(cid, ln, OBJPROP_COLOR, clr);
   ObjectSetInteger(cid, ln, OBJPROP_STYLE, style);
   ObjectSetInteger(cid, ln, OBJPROP_WIDTH, 1);
   ObjectSetInteger(cid, ln, OBJPROP_BACK, true);
   ObjectSetInteger(cid, ln, OBJPROP_SELECTABLE, false);

   if(ObjectFind(cid, tx) < 0) ObjectCreate(cid, tx, OBJ_TEXT, 0, tEnd, price);
   ObjectMove(cid, tx, 0, tEnd, price);
   ObjectSetString(cid, tx, OBJPROP_TEXT, txt);
   ObjectSetInteger(cid, tx, OBJPROP_COLOR, clr);
   ObjectSetInteger(cid, tx, OBJPROP_FONTSIZE, 8);
   ObjectSetString(cid, tx, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(cid, tx, OBJPROP_BACK, false);
   ObjectSetInteger(cid, tx, OBJPROP_SELECTABLE, false);
}

void DrawLevelsOnCurrentChart(const int idx)
{
   if(g_isTester || !InpDrawChartLevels) return;
   string lpfx = g_pfx + "LVL_";
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
   {
      string nm = ObjectName(0, i);
      if(StringFind(nm, lpfx) == 0) ObjectDelete(0, nm);
   }
   if(idx < 0 || !g_slots[idx].isValid) return;

   int dig = (int)SymbolInfoInteger(g_slots[idx].symbol, SYMBOL_DIGITS);
   datetime tPos = ServerTimeNow() + PeriodSeconds(PERIOD_CURRENT) * 3;
   if(g_slots[idx].entryPrice > 0.0 && g_slots[idx].slPrice > 0.0)
   {
      DrawLineAndTextChart(0, lpfx, "ENT", g_slots[idx].entryPrice, clrDodgerBlue,     STYLE_SOLID, "ENT " + DoubleToString(g_slots[idx].entryPrice, dig), tPos);
      DrawLineAndTextChart(0, lpfx, "SL",  g_slots[idx].slPrice,    clrCrimson,        STYLE_SOLID, "SL "  + DoubleToString(g_slots[idx].slPrice, dig), tPos);
      DrawLineAndTextChart(0, lpfx, "TP1", g_slots[idx].tp1,        clrMediumSeaGreen, STYLE_DOT,   "TP1 BE", tPos);
      DrawLineAndTextChart(0, lpfx, "TP2", g_slots[idx].tp2,        clrSeaGreen,       STYLE_DOT,   "TP2 50%", tPos);
      DrawLineAndTextChart(0, lpfx, "TP3", g_slots[idx].tp3,        clrForestGreen,    STYLE_DASH,  "TP3", tPos);
   }

   // Corrección: proyecta Fib según signalDir real (1=alcista, -1=bajista)
   double fHi = g_slots[idx].fibHigh, fLo = g_slots[idx].fibLow, fRng = fHi - fLo;
   if(!g_slots[idx].isSynth && fRng > 0.0)
   {
      bool bearProj = (g_slots[idx].signalDir == -1);
      double levels[5] = {0.500, 0.618, 0.705, 0.786, 0.886};
      string names[5]  = {"0.500", "0.618", "0.705", "0.786", "0.886"};
      for(int k = 0; k < 5; k++)
      {
         double lvl = bearProj ? (fLo + fRng * levels[k]) : (fHi - fRng * levels[k]);
         color cF = (levels[k] == 0.618 || levels[k] == 0.705) ? clrDarkOrange : clrSilver;
         DrawLineAndTextChart(0, lpfx, "F" + (string)k, lvl, cF, STYLE_DOT, "Fib " + names[k], tPos);
      }
   }

   if(!g_slots[idx].isSynth && g_slots[idx].vpPOC > 0.0)
   {
      DrawLineAndTextChart(0, lpfx, "POC", g_slots[idx].vpPOC, clrRoyalBlue, STYLE_DASHDOT, "VP POC", tPos);
      DrawLineAndTextChart(0, lpfx, "VAL", g_slots[idx].vpVAL, clrSlateBlue, STYLE_DOT,     "VP VAL", tPos);
      DrawLineAndTextChart(0, lpfx, "VAH", g_slots[idx].vpVAH, clrSlateBlue, STYLE_DOT,     "VP VAH", tPos);
   }
}

void ApplySMCTemplateToChart(const long cid, const int idx)
{
   if(cid <= 0 || idx < 0 || idx >= g_totalSlots || !g_slots[idx].isValid) return;
   if(StringLen(TrimStr(InpOpenChartTemplate)) > 0)
      ChartApplyTemplate(cid, TrimStr(InpOpenChartTemplate));

   ChartSetInteger(cid, CHART_MODE, CHART_CANDLES);
   ChartSetInteger(cid, CHART_COLOR_BACKGROUND, clrWhite);
   ChartSetInteger(cid, CHART_COLOR_FOREGROUND, C'28,34,44');
   ChartSetInteger(cid, CHART_COLOR_CHART_UP, CLR_BTN_GREEN);
   ChartSetInteger(cid, CHART_COLOR_CHART_DOWN, CLR_BTN_RED);
   ChartSetInteger(cid, CHART_COLOR_CANDLE_BULL, CLR_BTN_GREEN);
   ChartSetInteger(cid, CHART_COLOR_CANDLE_BEAR, CLR_BTN_RED);
   ChartSetInteger(cid, CHART_SHOW_GRID, false);
   ChartSetInteger(cid, CHART_SHOW_PERIOD_SEP, false);
   ChartSetInteger(cid, CHART_SHOW_OHLC, true);
   ChartSetInteger(cid, CHART_SHIFT, true);
   ChartSetInteger(cid, CHART_AUTOSCROLL, true);

   if(InpRemoveSubwinOnOpen)
      RemoveSubwindowMomentumIndicators(cid);

   // Agregar EMA50 liberando el handle temporal para evitar fuga de recursos
   if(InpAddMA50OnOpen)
   {
      bool hasMA = false;
      int tot = ChartIndicatorsTotal(cid, 0);
      for(int i = 0; i < tot; i++)
      {
         string nm = LowerStr(ChartIndicatorName(cid, 0, i));
         if(StringFind(nm, "moving average") >= 0 || StringFind(nm, "ma(") >= 0) { hasMA = true; break; }
      }
      if(!hasMA)
      {
         ENUM_TIMEFRAMES ctf = (ENUM_TIMEFRAMES)ChartPeriod(cid);
         if(ctf == GetSlotTF(idx) && g_slots[idx].hMA_Slow != INVALID_HANDLE)
         {
            ChartIndicatorAdd(cid, 0, g_slots[idx].hMA_Slow);
         }
         else
         {
            int hTmp = iMA(g_slots[idx].symbol, ctf, InpEMASlowPeriod, 0, MODE_EMA, PRICE_CLOSE);
            if(hTmp != INVALID_HANDLE)
            {
               ChartIndicatorAdd(cid, 0, hTmp);
               IndicatorRelease(hTmp);
            }
         }
      }
   }

   int dig = (int)SymbolInfoInteger(g_slots[idx].symbol, SYMBOL_DIGITS);
   string spfx = g_pfx + "OPEN_";
   for(int i = ObjectsTotal(cid) - 1; i >= 0; i--)
   {
      string onm = ObjectName(cid, i);
      if(StringFind(onm, spfx) == 0) ObjectDelete(cid, onm);
   }
   datetime tR = ServerTimeNow() + PeriodSeconds((ENUM_TIMEFRAMES)ChartPeriod(cid)) * 5;
   if(g_slots[idx].entryPrice > 0.0 && g_slots[idx].slPrice > 0.0)
   {
      DrawLineAndTextChart(cid, spfx, "ENT", g_slots[idx].entryPrice, clrDodgerBlue, STYLE_SOLID, "ENT " + DoubleToString(g_slots[idx].entryPrice, dig), tR);
      DrawLineAndTextChart(cid, spfx, "SL",  g_slots[idx].slPrice,    clrCrimson,    STYLE_SOLID, "SL "  + DoubleToString(g_slots[idx].slPrice, dig), tR);
      DrawLineAndTextChart(cid, spfx, "TP3", g_slots[idx].tp3,        clrForestGreen,STYLE_DASH,  "TP3 " + DoubleToString(g_slots[idx].tp3, dig), tR);
   }
   if(!g_slots[idx].isSynth && g_slots[idx].vpPOC > 0.0)
      DrawLineAndTextChart(cid, spfx, "POC", g_slots[idx].vpPOC, clrRoyalBlue, STYLE_DASHDOT, "VP POC", tR);

   DrawSMCButtonOnChart(cid);
   ChartRedraw(cid);
}

void CheckBackToPanelClicks()
{
   if(g_isTester || g_panelChartId <= 0) return;
   long cid = ChartFirst();
   while(cid >= 0)
   {
      if(cid != g_panelChartId && ObjectFind(cid, g_backBtnName) >= 0)
      {
         if(ObjectGetInteger(cid, g_backBtnName, OBJPROP_STATE) != 0)
         {
            ObjectSetInteger(cid, g_backBtnName, OBJPROP_STATE, false);
            ChartRedraw(cid);
            ChartSetInteger(g_panelChartId, CHART_BRING_TO_TOP, true);
            ChartRedraw(g_panelChartId);
            return;
         }
      }
      cid = ChartNext(cid);
   }
}

void OpenSymbolChart(const int idx)
{
   if(idx < 0 || idx >= g_totalSlots || !g_slots[idx].isValid) return;
   string sym = g_slots[idx].symbol;
   long targetCid = 0;

   long cid = ChartFirst();
   while(cid >= 0)
   {
      if(cid != g_panelChartId && LowerStr(ChartSymbol(cid)) == LowerStr(sym))
      {
         targetCid = cid;
         break;
      }
      cid = ChartNext(cid);
   }

   // Abre en la MISMA temporalidad del motor para coherencia 1:1
   if(targetCid <= 0) targetCid = ChartOpen(sym, GetSlotTF(idx));
   if(targetCid > 0)
   {
      if(InpApplySMCTemplateOnOpen) ApplySMCTemplateToChart(targetCid, idx);
      else                          DrawSMCButtonOnChart(targetCid);
      ChartSetInteger(targetCid, CHART_BRING_TO_TOP, true);
      ChartRedraw(targetCid);
   }
}

