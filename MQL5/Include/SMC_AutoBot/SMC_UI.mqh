//+------------------------------------------------------------------+
//| SMC_UI.mqh - Dashboard pantalla completa y panel de noticias     |
//| Extraído sin cambios de lógica de SMC_AutoBot v7.00 (archivo único)|
//| Requiere: inputs, structs y globals definidos en SMC_AutoBot.mq5  |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| Interfaz pantalla completa 5x2 + Panel Noticias USD              |
//+------------------------------------------------------------------+
void MakeRect(const string name, const int x, const int y, const int w, const int h,
              const color bg, const color bdr, const int borderW = 1, const int z = 10)
{
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, MathMax(1, w));
   ObjectSetInteger(0, name, OBJPROP_YSIZE, MathMax(1, h));
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, bdr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, borderW);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, z);
}

void MakeLabel(const string name, const int x, const int y, const string text,
               const color clr, const int fsize = 8, const bool bold = false,
               const ENUM_ANCHOR_POINT anchor = ANCHOR_LEFT_UPPER, const int z = 12)
{
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fsize);
   ObjectSetString(0, name, OBJPROP_FONT, bold ? "Arial Bold" : "Arial");
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, z);
}

void MakeButton(const string name, const int x, const int y, const int w, const int h,
                const string text, const color bg, const color txtClr, const int fsize = 7, const int z = 15)
{
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, MathMax(18, w));
   ObjectSetInteger(0, name, OBJPROP_YSIZE, MathMax(16, h));
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, txtClr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fsize);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, z);
}

void DeleteByPrefix(const string prefix)
{
   for(int i = ObjectsTotal(0) - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i);
      if(StringFind(name, prefix) == 0) ObjectDelete(0, name);
   }
}

void ComputeFullScreenLayout(UIRect &panel, UIRect &header, UIRect &cards[],
                             UIRect &newsBox, int &outCols, int &outRows)
{
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(cw < 360) cw = 1200;
   if(ch < 260) ch = 520;

   int pad = MathMax(4, InpPanelMargin);
   int gap = MathMax(4, InpCardGap);

   panel.x = pad; panel.y = pad;
   panel.w = InpFullScreenPanel ? (cw - pad * 2) : MathMin(cw - pad * 2, 1080);
   panel.h = g_panelMinimized ? 44 : (ch - pad * 2);

   header.x = panel.x; header.y = panel.y; header.w = panel.w; header.h = 44;

   outCols = (panel.w >= 920) ? 5 : 2;
   if(g_totalSlots <= 2) outCols = MathMax(1, g_totalSlots);
   outRows = MathMax(1, (g_totalSlots + outCols - 1) / outCols);

   int bodyY = header.y + header.h + gap;
   int bodyH = MathMax(160, (panel.y + panel.h) - bodyY - pad);
   double ratio = MathMax(0.24, MathMin(0.48, InpNewsHeightRatio));
   int newsH = g_showNewsPanel ? MathMax(120, MathMin(230, (int)(bodyH * ratio))) : 0;
   int gridH = bodyH - (g_showNewsPanel ? (newsH + gap) : 0);

   int cardW = (panel.w - pad * 2 - gap * (outCols - 1)) / outCols;
   int cardH = MathMax(68, (gridH - gap * (outRows - 1)) / outRows);

   ArrayResize(cards, g_totalSlots);
   for(int pos = 0; pos < g_totalSlots; pos++)
   {
      int r = pos / outCols;
      int c = pos % outCols;
      cards[pos].x = panel.x + pad + c * (cardW + gap);
      cards[pos].y = bodyY + r * (cardH + gap);
      cards[pos].w = cardW;
      cards[pos].h = cardH;
   }

   newsBox.x = panel.x + pad;
   newsBox.y = bodyY + outRows * cardH + (outRows - 1) * gap + gap;
   newsBox.w = panel.w - pad * 2;
   newsBox.h = MathMax(80, (panel.y + panel.h) - newsBox.y - pad);
}

void DrawNewsPanel(const UIRect &nb)
{
   string ui = g_pfx + "UI_";
   if(!g_showNewsPanel) return;

   color bg     = g_newsBlockedMajors ? C'255,235,238' : C'246,248,251';
   color border = g_newsBlockedMajors ? C'205,50,50'   : C'198,206,216';
   MakeRect(ui + "NW_BG", nb.x, nb.y, nb.w, nb.h, bg, border, g_newsBlockedMajors ? 2 : 1, 11);
   MakeLabel(ui + "NW_TTL", nb.x + 10, nb.y + 6,
             "NOTICIAS ECONOMICAS USD  |  " + g_newsBannerText,
             g_newsBlockedMajors ? C'180,28,28' : CLR_TEXT_DARK, 8, true);

   if(nb.w >= 780)
      MakeLabel(ui + "NW_NOTE", nb.x + nb.w - 10, nb.y + 7,
                StringFormat("Bloqueo Majors: -%dm/+%dm (Sinteticos 24/7)", InpNewsBlockMinBefore, InpNewsBlockMinAfter),
                CLR_TEXT_MUTED, 7, false, ANCHOR_RIGHT_UPPER);

   bool wide = (nb.w >= 720);
   int hy   = nb.y + 26;
   int cCol = nb.x + 10;
   int cSrv = nb.x + 98;
   int cImp = wide ? (nb.x + 158) : (nb.x + 98);
   int cEvt = cImp + 68;
   int cAct = nb.x + nb.w - 68;
   int cPrv = cAct - 78;
   int cFrc = wide ? (cPrv - 84) : (cAct - 84);
   int maxEvtChars = MathMax(16, (cFrc - cEvt - 12) / 6);

   MakeLabel(ui + "NW_H1", cCol, hy, "COL (UTC-5)", CLR_TEXT_MUTED, 7, true);
   if(wide) MakeLabel(ui + "NW_H2", cSrv, hy, "SRV", CLR_TEXT_MUTED, 7, true);
   MakeLabel(ui + "NW_H3", cImp, hy, "IMPACTO",  CLR_TEXT_MUTED, 7, true);
   MakeLabel(ui + "NW_H4", cEvt, hy, "EVENTO",   CLR_TEXT_MUTED, 7, true);
   MakeLabel(ui + "NW_H5", cFrc, hy, "PRONOST.", CLR_TEXT_MUTED, 7, true);
   if(wide) MakeLabel(ui + "NW_H6", cPrv, hy, "PREVIO", CLR_TEXT_MUTED, 7, true);
   MakeLabel(ui + "NW_H7", cAct, hy, "ACTUAL",   CLR_TEXT_MUTED, 7, true);

   int totalNews = ArraySize(g_news);
   int rowH      = 17;
   int maxRows   = MathMin(MAX_NEWS_ROWS, MathMax(1, (nb.h - 46) / rowH));

   if(totalNews == 0) MakeLabel(ui + "NW_EMPTY", cCol, hy + 20, g_newsStatusMsg, CLR_TEXT_MUTED, 8, false);
   else               ObjectDelete(0, ui + "NW_EMPTY");

   for(int i = 0; i < MAX_NEWS_ROWS; i++)
   {
      string rp = ui + "NW_R" + IntegerToString(i) + "_";
      if(i >= totalNews || i >= maxRows)
      {
         ObjectDelete(0, rp + "COL"); ObjectDelete(0, rp + "SRV");
         ObjectDelete(0, rp + "IMP"); ObjectDelete(0, rp + "EVT");
         ObjectDelete(0, rp + "FRC"); ObjectDelete(0, rp + "PRV");
         ObjectDelete(0, rp + "ACT");
         continue;
      }
      int ry = hy + 18 + i * rowH;
      bool isHigh = (g_news[i].importance == CALENDAR_IMPORTANCE_HIGH);
      MakeLabel(rp + "COL", cCol, ry, TimeToString(g_news[i].timeCol, TIME_MINUTES), CLR_TEXT_DARK, 7, isHigh);
      if(wide) MakeLabel(rp + "SRV", cSrv, ry, TimeToString(g_news[i].timeSrv, TIME_MINUTES), CLR_TEXT_MUTED, 7, false);
      else     ObjectDelete(0, rp + "SRV");
      MakeLabel(rp + "IMP", cImp, ry, isHigh ? "ALTO" : "MEDIO", isHigh ? C'198,40,40' : C'224,104,0', 7, true);
      MakeLabel(rp + "EVT", cEvt, ry, ShortenStr(g_news[i].name, maxEvtChars), CLR_TEXT_DARK, 7, isHigh);
      MakeLabel(rp + "FRC", cFrc, ry, g_news[i].forecast, CLR_TEXT_MUTED, 7, false);
      if(wide) MakeLabel(rp + "PRV", cPrv, ry, g_news[i].prev, CLR_TEXT_MUTED, 7, false);
      else     ObjectDelete(0, rp + "PRV");
      MakeLabel(rp + "ACT", cAct, ry, g_news[i].actual, CLR_TEXT_DARK, 7, g_news[i].actual != "-");
   }
}

void UpdateDashboard()
{
   if(!g_uiActive || g_isTester) return;

   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(cw < 360) cw = 1200;
   if(ch < 260) ch = 520;

   UIRect panel, hdr, cards[], newsBox;
   int cols = 5, rows = 2;
   ComputeFullScreenLayout(panel, hdr, cards, newsBox, cols, rows);

   if(g_panelMinimized != g_prevMinimized || g_showNewsPanel != g_prevShowNews ||
      cols != g_prevCols || cw != g_prevChartW || ch != g_prevChartH)
   {
      DeleteByPrefix(g_pfx + "UI_");
      g_prevMinimized = g_panelMinimized;
      g_prevShowNews  = g_showNewsPanel;
      g_prevCols      = cols;
      g_prevChartW    = cw;
      g_prevChartH    = ch;
   }

   string ui = g_pfx + "UI_";
   MakeRect(ui + "BG",  panel.x, panel.y, panel.w, panel.h, CLR_PANEL_BG, CLR_PANEL_BORDER, 1, 10);
   MakeRect(ui + "HDR", hdr.x,   hdr.y,   hdr.w,   hdr.h,   CLR_HEADER_BG, CLR_PANEL_BORDER, 1, 11);

   MakeLabel(ui + "TITLE", hdr.x + 10, hdr.y + 6,
             (hdr.w >= 650) ? "SMC AutoBot v7.00 DualEngine (Raw ECN)" : "SMC v7.00",
             CLR_TEXT_DARK, 10, true);

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double effMaxLoss = GetEffectiveDailyMaxLossUSD();
   double effTarget  = GetEffectiveDailyTargetUSD();
   string balWarn    = (bal < 50.0) ? " | BAL BAJO!" : "";
   string newsTag    = g_newsBlockedMajors ? " | NOTICIA USD!" : "";
   string sub = StringFormat("Bal:$%.2f | Hoy:%s$%.2f | Meta:+$%.2f | SL Dia:-$%.2f | Riesgo:%.1f%%%s%s",
                             bal, (g_dailyPnL >= 0.0 ? "+" : ""), g_dailyPnL,
                             effTarget, effMaxLoss, InpRiskPctPerTrade,
                             (g_dailyLocked ? (" | " + g_dailyLockMsg) : ""), newsTag + balWarn);
   color subClr = (g_dailyPnL < 0.0 || g_newsBlockedMajors || bal < 50.0) ? CLR_BTN_RED
                  : (g_dailyPnL > 0.0 ? C'28,125,52' : CLR_TEXT_MUTED);
   MakeLabel(ui + "SUB", hdr.x + 10, hdr.y + 24,
             ShortenStr(sub, MathMax(40, (hdr.w - 375) / 6)), subClr, 7, g_dailyLocked || g_newsBlockedMajors || bal < 50.0);

   int rx = hdr.x + hdr.w - 8, by = hdr.y + 9, bh = 26, sp = 6;
   rx -= 28; MakeButton(ui + "BTN_MIN",   rx, by, 28, bh, (g_panelMinimized ? "+" : "_"), CLR_BTN_GRAY, clrWhite, 9);
   rx -= (sp + 86); MakeButton(ui + "BTN_NEWS",  rx, by, 86, bh, (g_showNewsPanel ? "NOTICIAS ON" : "NOTICIAS"),
                               (g_newsBlockedMajors ? C'198,40,40' : (g_showNewsPanel ? C'25,118,210' : CLR_BTN_GRAY)), clrWhite, 7);
   rx -= (sp + 62); MakeButton(ui + "BTN_RSTCD", rx, by, 62, bh, "RST CD", CLR_BTN_BLUE, clrWhite, 7);
   rx -= (sp + 96); MakeButton(ui + "BTN_CLALL", rx, by, 96, bh, "CERRAR TODO", CLR_BTN_RED, clrWhite, 7);
   rx -= (sp + 58); MakeButton(ui + "BTN_AUTO",  rx, by, 58, bh, (g_execMode == MODE_AUTO ? "AUTO" : "OF"),
                               (g_execMode == MODE_AUTO ? CLR_BTN_GREEN : CLR_BTN_RED), clrWhite, 8);

   if(g_panelMinimized) { ChartRedraw(0); return; }

   for(int pos = 0; pos < g_totalSlots; pos++)
   {
      int idx = pos;
      UIRect r = cards[pos];
      bool isMajor   = !g_slots[idx].isSynth;
      bool inLoss    = (g_slots[idx].openCount > 0 && g_slots[idx].openPnL < 0.0);
      bool inWin     = (g_slots[idx].openCount > 0 && g_slots[idx].openPnL >= 0.0);
      bool inCD      = (g_slots[idx].pauseUntil > ServerTimeNow());
      bool isBlocked = (IsNewsBlockedForSlot(idx) || (InpMaxSLsPerSymDay > 0 && g_slots[idx].dailySLCount >= InpMaxSLsPerSymDay));
      bool hasSig    = (g_slots[idx].signalDir != 0 && g_slots[idx].openCount == 0);
      bool isOff     = !g_slots[idx].enabled;

      color cBg  = isOff ? C'236,238,242' : (inLoss ? CLR_CARD_LOSS_BG : (inWin ? CLR_CARD_WIN_BG : (isBlocked ? CLR_CARD_BLK_BG
                  : (inCD ? CLR_CARD_CD_BG : (hasSig ? CLR_CARD_SIG_BG : CLR_CARD_IDLE)))));
      color cBdr = isOff ? C'176,182,190' : (inLoss ? CLR_CARD_LOSS_BDR : (inWin ? CLR_CARD_WIN_BDR : (isBlocked ? CLR_CARD_BLK_BDR
                  : (inCD ? CLR_CARD_CD_BDR : (hasSig ? CLR_CARD_SIG_BDR : CLR_CARD_IDLE_BDR)))));
      color tSub = inLoss ? C'48,22,0' : CLR_TEXT_MUTED;

      string id = IntegerToString(idx);
      MakeRect(ui + "C_" + id, r.x, r.y, r.w, r.h, cBg, cBdr, ((inLoss || inWin || hasSig) && !isOff) ? 2 : 1, 12);

      string dispSym = g_slots[idx].isValid ? g_slots[idx].symbol : (g_slots[idx].configuredName + " (N/A)");
      MakeLabel(ui + "N_" + id, r.x + 7, r.y + 5, ShortenStr(dispSym, 13), CLR_TEXT_DARK, (r.w >= 185 ? 8 : 7), true);
      int tBtnW = 34, tBtnH = 16;
      MakeButton(ui + "TOG_" + id, r.x + r.w - tBtnW - 6, r.y + 4, tBtnW, tBtnH,
                 g_slots[idx].enabled ? "ON" : "OFF", g_slots[idx].enabled ? CLR_BTN_GREEN : CLR_BTN_GRAY, clrWhite, 6);

      string engDir = StringFormat("[%s] %s", g_slots[idx].engineTag,
                                   isMajor ? (g_slots[idx].plannedLot > 0 ? DoubleToString(g_slots[idx].plannedLot, 2) : "AUTO")
                                           : (g_slots[idx].onlyBuy ? "BUY" : (g_slots[idx].onlySell ? "SELL" : "BI")));
      MakeLabel(ui + "L_" + id, r.x + r.w - tBtnW - 11, r.y + 6, engDir, tSub, 7, false, ANCHOR_RIGHT_UPPER);

      string stLine = "";
      if(g_slots[idx].openCount > 0)
         stLine = StringFormat("%s %s%s %s$%.2f", g_slots[idx].engineTag,
                               (g_slots[idx].openDir == 1 ? "B" : "S"),
                               (g_slots[idx].slInProfit ? " [SL+]" : ""),
                               (g_slots[idx].openPnL >= 0.0 ? "+" : ""), g_slots[idx].openPnL);
      else if(isOff) stLine = "OFF | DESACTIVADA";
      else           stLine = g_slots[idx].statusReason;

      MakeLabel(ui + "M_" + id, r.x + 7, r.y + 23, ShortenStr(stLine, MathMax(18, (r.w - 14) / 5)),
                CLR_TEXT_DARK, 7, inLoss || g_slots[idx].openCount > 0 || hasSig);

      if(r.h >= 84)
      {
         string scLine = StringFormat("Score %d/%d | SL %d/%d | %s",
                                      g_slots[idx].score, g_slots[idx].maxScore,
                                      g_slots[idx].dailySLCount, InpMaxSLsPerSymDay,
                                      g_slots[idx].setupTag);
         MakeLabel(ui + "SC_" + id, r.x + 7, r.y + 39, ShortenStr(scLine, MathMax(20, (r.w - 14) / 5)), tSub, 7, false);
      }
      else ObjectDelete(0, ui + "SC_" + id);

      if(r.h >= 104)
      {
         int dig = g_slots[idx].isValid ? MathMin((int)SymbolInfoInteger(g_slots[idx].symbol, SYMBOL_DIGITS), 2) : 2;
         string infoLine = "";
         if(g_slots[idx].openCount > 0 && g_slots[idx].openEntry > 0.0)
            infoLine = StringFormat("E:%s %s:%s TP:%s",
                                    DoubleToString(g_slots[idx].openEntry, dig),
                                    g_slots[idx].slInProfit ? "SL+" : "SL",
                                    DoubleToString(g_slots[idx].openSL, dig),
                                    (g_slots[idx].openTP > 0.0 ? DoubleToString(g_slots[idx].openTP, dig) : "LIBRE"));
         else if(g_slots[idx].slPrice > 0.0 && g_slots[idx].entryPrice > 0.0)
            infoLine = StringFormat("L:%.2f ($%.2f) SL:%s",
                                    g_slots[idx].plannedLot, g_slots[idx].plannedRiskUSD,
                                    DoubleToString(g_slots[idx].slPrice, dig));
         else if(g_slots[idx].lastMedTR > 0.0)
            infoLine = StringFormat("MedTR:%.2f | %s", g_slots[idx].lastMedTR, EnumToString(GetSlotTF(idx)));
         MakeLabel(ui + "S_" + id, r.x + 7, r.y + 55, ShortenStr(infoLine, MathMax(22, (r.w - 14) / 5)),
                   g_slots[idx].slInProfit ? C'24,110,46' : tSub, 7, g_slots[idx].slInProfit);
      }
      else ObjectDelete(0, ui + "S_" + id);

      int bPad = 5, bGap = 3, bw = (r.w - bPad * 2 - bGap * 2) / 3, btnH = 22, btnY = r.y + r.h - btnH - 6;
      int bFont = (bw >= 64) ? 7 : 6;
      string b1Txt = isMajor ? ((bw >= 56) ? "EJECUTAR" : "EJEC.") : "TOMAR";
      color b1Bg = (isBlocked && isMajor && InpBlockManualOnNews) ? CLR_BTN_GRAY
                   : ((hasSig || g_slots[idx].openCount == 0) ? CLR_BTN_GREEN : CLR_BTN_GRAY);
      color clsBg = (g_slots[idx].openCount > 0) ? CLR_BTN_RED : CLR_BTN_GRAY;

      MakeButton(ui + "EXEC_"  + id, r.x + bPad,                 btnY, bw, btnH, b1Txt,   b1Bg,         clrWhite, bFont);
      MakeButton(ui + "OPEN_"  + id, r.x + bPad + bw + bGap,     btnY, bw, btnH, "ABRIR", CLR_BTN_BLUE, clrWhite, bFont);
      MakeButton(ui + "CLOSE_" + id, r.x + bPad + (bw + bGap)*2, btnY, bw, btnH, "CERRAR", clsBg,       clrWhite, bFont);
   }

   DrawNewsPanel(newsBox);
   ChartRedraw(0);
}

