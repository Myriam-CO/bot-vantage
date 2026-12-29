//+------------------------------------------------------------------+
//|            SMC_AutoBot_MTS_Unified_EA_v7-00_DualEngine.mq5       |
//|  Dual Engine: A) SMC Real + Plantilla (DJ30/XAUUSD+, M5/M15)     |
//|               B) Estadístico Spike (SpikeUp/SpikeDown, M1)       |
//|  Full-Screen 5x2 + USD News Panel + Dynamic Lot + CSV Journal    |
//+------------------------------------------------------------------+
#property copyright "SMC AutoBot v7.00 DualEngine"
#property version   "7.00"
#property strict
#property description "EA Dual Engine v7.00 para Vantage Raw ECN: SMC real (BOS/CHoCH/Sweep/OB/FVG/Fib dirigido/"
#property description "3xEMA/SAR/MACD/RSI/VP corregido) para DJ30/XAUUSD+ y motor estadístico para SpikeUp/Down."
#property description "Lotaje dinámico por % riesgo + comisión ECN + cola Telegram no bloqueante + CSV MFE/MAE."

#include <Trade\Trade.mqh>

//--- Constantes de layout y capacidad
#define MAX_SYNTH_SLOTS    10
#define MAX_TOTAL_SLOTS    12   // 0=DJ30, 1=XAUUSD+, 2..11=Sintéticos
#define SLOT_DJ30          0
#define SLOT_GOLD          1
#define TRACKED_POS_MAX    128
#define ALERTED_NEWS_MAX   64
#define MAX_NEWS_ROWS      10
#define TG_QUEUE_MAX       32

//--- Enumeraciones
enum ENUM_EXEC_MODE
{
   MODE_OFF  = 0, // OF (Solo alertas / manual)
   MODE_AUTO = 1  // AUTO (Ejecución automática)
};

enum ENUM_SYNTH_STRATEGY
{
   SYNTH_MODE_CATCH_SPIKE = 0, // Cazar el spike a favor (deriva calma + salida en spike)
   SYNTH_MODE_FADE_DRIFT  = 1  // Experimental: operar deriva lenta en contra (solo 600/1000)
};

enum ENUM_NEWS_OPEN_ACTION
{
   NEWS_OPEN_IGNORE = 0, // No tocar posiciones ya abiertas
   NEWS_OPEN_BE     = 1, // Mover a Break-Even si van en ganancia
   NEWS_OPEN_CLOSE  = 2  // Cerrar posiciones DJ30/XAUUSD+ antes de noticia
};

//--- Inputs: 1. General y Riesgo
input group "=== 1. GENERAL Y CONTROL DE RIESGO (% BALANCE) ==="
input ulong                 InpMagic                  = 7002026;      // Magic Number único v7.00
input bool                  InpStartAuto              = false;        // Iniciar en AUTO (false = inicia en OF rojo)
input bool                  InpUseDynamicLot          = true;         // Calcular lote dinámico por % de riesgo
input double                InpRiskPctPerTrade        = 1.0;          // Riesgo objetivo por operación (% balance)
input double                InpMaxHardRiskPct         = 2.0;          // Tope duro por operación si aplica lote mínimo (%)
input bool                  InpAllowMinLotWithinCap   = true;         // Permitir lote mínimo si su riesgo <= InpMaxHardRiskPct
input double                InpDailyTargetPct         = 5.0;          // Meta diaria (% balance; 0 = sin tope)
input double                InpDailyMaxLossPct        = 3.0;          // Pérdida máx. diaria (% balance; 0 = sin tope)
input int                   InpMaxOpenPositions       = 4;            // Máximo total de posiciones del bot
input int                   InpMaxPosPerSymbol        = 1;            // Máximo posiciones del bot por símbolo
input int                   InpSlippagePoints         = 50;           // Desviación máxima (points)

//--- Inputs: 2. Lotes Base, Comisiones Raw ECN y Topes SL
input group "=== 2. LOTES BASE, COMISIONES RAW ECN Y TOPES ==="
input double                InpSynthFixedLot          = 0.10;         // Lote fijo sintéticos (si InpUseDynamicLot=false)
input double                InpDJ30FixedLot           = 0.10;         // Lote fijo DJ30 (si InpUseDynamicLot=false)
input double                InpGoldFixedLot           = 0.01;         // Lote fijo XAUUSD+ (si InpUseDynamicLot=false)
input double                InpGoldCommPerLot         = 6.00;         // Comisión Raw ECN XAUUSD+ round-turn (USD/lote)
input double                InpDJ30CommPerLot         = 0.00;         // Comisión DJ30 round-turn (USD/lote)
input double                InpSynthCommPerLot        = 0.00;         // Comisión sintéticos round-turn (USD/lote)
input double                InpGoldMinSLPrice         = 2.00;         // Piso SL XAUUSD+ (USD/oz; si > riesgo, omite)
input double                InpSynth150MaxSLPts       = 10.0;         // Tope SL puntos precio Spike150 (0=sin tope)
input double                InpSynth300MaxSLPts       = 14.0;         // Tope SL puntos precio Spike300/600 (0=sin tope)
input double                InpSynth1000MaxSLPts      = 18.0;         // Tope SL puntos precio Spike1000 (0=sin tope)
input double                InpBECountLossThresholdR  = 0.15;         // Solo cuenta como SL si pérdida >= X * 1R (protege BE)

//--- Inputs: 3. Cooldown y Anti-Reentrada
input group "=== 3. COOLDOWN, REINTENTOS Y PROTECCIÓN ==="
input int                   InpSignalCooldownSec      = 300;          // Cooldown general tras abrir (seg)
input int                   InpCooldownAfterLossSec   = 600;          // Cooldown tras pérdida real (seg)
input int                   InpCooldownAfterSLSec     = 900;          // Cooldown tras SL real (seg, 15 min)
input int                   InpMaxConsecSLPerSym      = 2;            // Máx. SLs seguidos por símbolo -> pausa 1h
input int                   InpMaxSLsPerSymDay        = 2;            // Máx. SLs reales por símbolo/día
input int                   InpPauseAfterMaxSLSec     = 3600;         // Pausa tras máx. SLs seguidos (seg)
input bool                  InpWaitNewBarAfterClose   = true;         // Esperar nueva vela tras cierre total
input int                   InpOrderRetryCooldownSec  = 30;           // Espera entre reintentos fallidos (seg)
input int                   InpMaxRetriesPerBar       = 2;            // Máx. intentos fallidos por vela/símbolo
input int                   InpHistoryLookbackDays    = 3;            // Días atrás para sincronizar historial

//--- Inputs: 4. Símbolos
input group "=== 4. SÍMBOLOS DEL ESCÁNER ==="
input string                InpSymDJ30                = "DJ30";
input bool                  InpDJ30StartOn            = true;         // DJ30 inicia encendido (prueba en Demo primero)
input string                InpSymGold                = "XAUUSD+";
input bool                  InpGoldStartOn            = true;         // XAUUSD+ inicia encendido (prueba en Demo primero)
input string                InpSynthList              = "SpikeUp150,SpikeDown150,SpikeUp300,SpikeDown300,SpikeUp600,SpikeDown600,SpikeUp1000,SpikeDown1000";

//--- Inputs: 5. Motor A — SMC Real + Plantilla Manual (DJ30 / XAUUSD+)
input group "=== 5. MOTOR A: SMC + INDICADORES (DJ30 / XAUUSD+) ==="
input ENUM_TIMEFRAMES       InpEntryTF                = PERIOD_M5;    // Temporalidad principal de entrada (DJ30/XAUUSD+)
input ENUM_TIMEFRAMES       InpHTF                    = PERIOD_M15;   // Temporalidad mayor de sesgo (EMA50)
input int                   InpSMCMinScore            = 5;            // Score mínimo Motor A (sobre 7 factores)
input bool                  InpUseNexusICustom        = false;        // Leer SMC Nexus Market Structure vía iCustom (si instalado)
input string                InpNexusIndName           = "Market\\SMC Nexus Market Structure"; // Ruta indicador Nexus
input int                   InpEMAFastPeriod          = 9;            // EMA rápida (plantilla 3xMA)
input int                   InpEMAMidPeriod           = 21;           // EMA media (plantilla 3xMA)
input int                   InpEMASlowPeriod          = 50;           // EMA lenta / HTF
input bool                  InpRequireEMARibbon       = false;        // Exigir orden estricto EMA9/21/50
input double                InpSARStep                = 0.02;         // Parabolic SAR Step
input double                InpSARMax                 = 0.20;         // Parabolic SAR Maximum
input int                   InpMACDFast               = 12;           // MACD rápida (igual que MACD MIYJU)
input int                   InpMACDSlow               = 26;           // MACD lenta
input int                   InpMACDSignal             = 9;            // MACD señal
input int                   InpRSIPeriod              = 14;           // RSI periodo
input double                InpRSIBuyMax              = 72.0;         // No comprar si RSI > X
input double                InpRSISellMin             = 28.0;         // No vender si RSI < X
input int                   InpSMCLookback            = 90;           // Barras para swings, OB y FVG
input int                   InpStructValidBars        = 12;           // Vigencia de BOS/CHoCH (velas)
input int                   InpSweepLookback          = 8;            // Ventana para barrido de liquidez (velas)
input double                InpSMCDispMult            = 1.15;         // Desplazamiento mín. para OB (X * MedTR)
input double                InpMinFVGMult             = 0.30;         // Tamaño mín. FVG (X * MedTR)
input int                   InpFibLookback            = 50;           // Barras swing Fibonacci (con dirección verificada)
input double                InpFibMinZone             = 0.500;        // Inicio zona Fib OTE
input double                InpFibMaxZone             = 0.886;        // Fin zona Fib OTE
input bool                  InpUseStrictOTE           = false;        // [v7.1] OTE estricto 0.618-0.786 (ignora InpFibMin/MaxZone)
input bool                  InpStrictBOS              = false;        // [v7.1] BOS solo con cierre de la última vela cerrada y cuerpo a favor
input int                   InpVPLookback             = 60;           // Barras Volume Profile (distribución real)
input int                   InpVPBins                 = 24;           // Bins Volume Profile
input double                InpVPValueAreaPct         = 0.70;         // Value Area VP (70%)
input double                InpMinRejWickRatio        = 0.32;         // Mecha mín. rechazo (% rango vela)
input double                InpMajorSL_MedTRMult      = 1.80;         // Multiplicador SL mín. volatilidad (MedTR)
input double                InpMajorMaxSL_MedTRMult   = 4.50;         // Descarta señal si SL estructural > X * MedTR
input double                InpSLPadMedTRMult         = 0.45;         // Colchón detrás de nivel estructural (MedTR)
input double                InpMaxSpreadPriceGold     = 0.70;         // Spread máx. vivo XAUUSD+ (USD/oz)
input double                InpMaxSpreadPriceDJ30     = 18.00;        // Spread máx. vivo DJ30 (puntos precio; Vantage avg ~12.1)
input double                InpMaxSpreadRatio         = 2.20;         // Spread máx. vs media reciente
input double                InpMaxSpreadSLRatio       = 0.25;         // Spread <= 25% del SL
input bool                  InpUseSessionFilter       = true;         // Filtrar por sesiones Londres/NY (hora servidor)
input int                   InpSess1StartHour         = 9;            // Inicio Londres (hora servidor GMT+2 aprox.)
input int                   InpSess1EndHour           = 12;           // Fin Londres
input int                   InpSess2StartHour         = 14;           // Inicio Nueva York
input int                   InpSess2EndHour           = 21;           // Fin Nueva York
input bool                  InpUseRolloverFilter      = true;         // Pausa rollover nocturno metales/índices
input int                   InpRolloverStartHour      = 23;           // Inicio pausa rollover (servidor)
input int                   InpRolloverEndHour        = 1;            // Fin pausa rollover (servidor)

//--- Inputs: 6. Motor B — Estadístico Sintéticos (SpikeUp / SpikeDown)
input group "=== 6. MOTOR B: SINTÉTICOS (SPIKEUP / SPIKEDOWN) ==="
input ENUM_TIMEFRAMES       InpSynthTF                = PERIOD_M1;    // Temporalidad sintéticos (M1 lee cada spike limpio)
input ENUM_SYNTH_STRATEGY   InpSynthStrategy          = SYNTH_MODE_CATCH_SPIKE; // Estrategia sintéticos
input bool                  InpFadeSkip150            = true;         // En FADE_DRIFT omite Spike150 (demasiado frecuente)
input int                   InpSynthMinScore          = 3;            // Score mínimo Motor B (sobre 4 factores)
input int                   InpMedTRLookback          = 30;           // Barras cerradas para Mediana TR sin spikes
input double                InpSpikeExcludeMult       = 3.0;          // Excluye spikes > X * mediana del MedTR
input double                InpSynthSpikeDetectMult   = 3.2;          // Vela >= X * MedTR se clasifica como SPIKE
input int                   InpPostSpikeWait150       = 1;            // Velas M1 espera tras spike (150)
input int                   InpPostSpikeWait300       = 2;            // Velas M1 espera tras spike (300)
input int                   InpPostSpikeWait600       = 3;            // Velas M1 espera tras spike (600)
input int                   InpPostSpikeWait1000      = 5;            // Velas M1 espera tras spike (1000)
input double                InpSynthMaxSpreadMedTR    = 1.60;         // Spread máx. en múltiplos de MedTR (deriva)
input double                InpSynthCalmBarMult       = 2.10;         // Vela previa tranquila <= X * MedTR
input double                InpSynthSL_MedTRMult      = 4.50;         // SL deriva en múltiplos de MedTR
input double                InpSynth150SLBonusMult    = 1.15;         // Buffer extra SL para Spike150
input bool                  InpSynthExitOnSpike       = true;         // CATCH_SPIKE: cerrar/asegurar al ocurrir spike a favor
input double                InpSynthMinSpikeCloseR    = 0.80;         // R mín. para cerrar tras detectar spike a favor
input bool                  InpSynthCloseImmediately  = true;         // true=cerrar en spike | false=trailing apretado
input int                   InpSynthFadeMaxBarsM1     = 4;            // FADE_DRIFT: máx. velas M1 abiertas en contra del spike
input int                   InpSynthSafetyMaxHoldMin  = 0;            // Time-Stop seguridad opcional (min; 0=DESACTIVADO)

//--- Inputs: 7. Salidas, Break-Even, Parcial y Trailing
input group "=== 7. GESTIÓN DE SALIDAS (BE / PARCIAL / TRAILING) ==="
input double                InpTP1_R                  = 1.0;          // TP1 (R) - Activa Break-Even neto (+comisión)
input double                InpTP2_R                  = 1.6;          // TP2 (R) - Cierre parcial (si lote >= 2*min)
input double                InpTP3_R                  = 2.2;          // TP3 (R) - Nivel visual principal
input double                InpServerTP_R_Major       = 2.2;          // TP servidor DJ30/XAUUSD+ (R)
input double                InpServerTP_R_Synth       = 0.0;          // TP servidor sintéticos (R; 0=libre para spike)
input double                InpMinRR                  = 1.5;          // R:R mínimo aceptable (cuando hay ServerTP)
input bool                  InpEnableBreakEven        = true;         // Break-Even en TP1 (incluye comisión ECN)
input double                InpBE_BufferMedTR         = 0.12;         // Colchón extra BE (MedTR)
input bool                  InpEnablePartialClose     = true;         // Cierre parcial en TP2 (solo si volumen >= 2*min)
input double                InpPartialClosePercent    = 50.0;         // % a cerrar en TP2
input bool                  InpEnableTrailing         = true;         // Trailing Stop tras InpTrailStart_R
input bool                  InpUseSARTrailingMajors   = true;         // Usar Parabolic SAR como referencia trailing en Majors
input double                InpTrailStart_R           = 1.4;          // Inicio trailing (R)
input double                InpTrailMedTRMult         = 1.40;         // Distancia trailing MedTR

//--- Inputs: 8. Noticias Económicas USD (Calendario Nativo MT5)
input group "=== 8. NOTICIAS USD (CALENDARIO MT5, HORA COLOMBIA) ==="
input bool                  InpShowNewsOnStart        = true;         // Mostrar panel inferior Noticias USD
input bool                  InpNewsIncludeModerate    = true;         // Mostrar impacto MEDIO además de ALTO
input bool                  InpNewsBlockModerate      = false;        // Bloquear DJ30/XAUUSD+ también en impacto MEDIO
input bool                  InpBlockManualOnNews      = false;        // Bloquear clic manual EJECUTAR en noticia
input int                   InpNewsBlockMinBefore     = 20;           // Bloqueo X min ANTES noticia USD
input int                   InpNewsBlockMinAfter      = 30;           // Bloqueo X min DESPUÉS noticia USD
input int                   InpNewsProtectMinBefore   = 5;            // Proteger posiciones abiertas X min antes
input ENUM_NEWS_OPEN_ACTION InpNewsOpenAction         = NEWS_OPEN_BE; // Acción sobre Majors abiertos ante noticia
input int                   InpNewsRefreshSec         = 60;           // Refresco calendario MT5 (seg)
input bool                  InpNewsTelegramAlert      = true;         // Avisar por Telegram antes de noticia USD

//--- Inputs: 9. Interfaz Pantalla Completa, Gráficos y Telegram
input group "=== 9. UI PANTALLA COMPLETA, GRÁFICO Y TELEGRAM ==="
input bool                  InpEnableUI               = true;         // Activar panel visual (se auto-desactiva en Tester)
input bool                  InpFullScreenPanel        = true;         // Distribuir 5x2 en toda la pantalla
input int                   InpPanelMargin            = 8;            // Margen exterior (px)
input int                   InpCardGap                = 8;            // Espacio entre tarjetas (px)
input double                InpNewsHeightRatio        = 0.34;         // Proporción vertical Noticias USD (0.24..0.48)
input bool                  InpDrawChartLevels        = true;         // Dibujar niveles TP/SL/Fib/VP en gráfico del EA
input bool                  InpApplySMCTemplateOnOpen = true;         // Aplicar estilo limpio al pulsar ABRIR
input bool                  InpRemoveSubwinOnOpen     = false;        // Quitar RSI/MACD de subventanas al pulsar ABRIR
input bool                  InpAddMA50OnOpen          = true;         // Agregar EMA50 en gráfico abierto
input string                InpOpenChartTemplate      = "";           // Plantilla .tpl opcional (vacío = integrada)
input int                   InpRefreshSec             = 1;            // Intervalo refresco UI/gestión (seg)
input bool                  InpEnableTelegram         = false;        // Alertas Telegram (cola no bloqueante)
input string                InpTelegramToken          = "";           // Bot Token Telegram
input string                InpTelegramChatID         = "";           // Chat ID Telegram

//--- Inputs: 10. Backtesting y Diario CSV
input group "=== 10. BACKTEST Y EXPORTACIÓN CSV ==="
input bool                  InpEnableCSVJournal       = true;         // Exportar trades cerrados con MFE/MAE a MQL5/Files
input string                InpCSVPrefix              = "SMC_v700_Journal"; // Prefijo archivo CSV
input bool                  InpTesterEvalAllSlots     = false;        // En Strategy Tester: evaluar todos (false = solo _Symbol)

//--- Estructuras
struct UIRect { int x, y, w, h; };

struct NewsDisplayItem
{
   ulong                          valueId;
   datetime                       timeSrv;
   datetime                       timeCol;
   ENUM_CALENDAR_EVENT_IMPORTANCE importance;
   string                         name;
   string                         forecast;
   string                         prev;
   string                         actual;
};

struct PosTrack
{
   ulong    posId;
   string   symbol;
   string   engineTag;
   int      dir;
   datetime openTime;
   double   openPrice;
   double   lots;
   double   rDist;
   double   rUSD;
   double   mfeR;
   double   maeR;
   double   entrySpread;
   double   fibRatio;
   int      score;
   bool     partialDone;
   bool     newsProtected;
};

struct SymSlot
{
   string         configuredName;
   string         symbol;
   bool           isValid;
   bool           enabled;
   bool           isSynth;
   string         engineTag;       // "SMC" o "SPK"
   bool           onlyBuy;
   bool           onlySell;
   double         fixedLot;
   double         commPerLot;

   // Handles indicadores
   int            hMA_Fast;
   int            hMA_Mid;
   int            hMA_Slow;
   int            hMA_HTF;
   int            hATR_Entry;
   int            hMACD_Entry;
   int            hRSI_Entry;
   int            hSAR_Entry;
   int            hNexus_IC;

   // Caché señal
   int            signalDir;
   int            score;
   int            maxScore;
   double         entryPrice;
   double         slPrice;
   double         tp1, tp2, tp3;
   double         plannedLot;
   double         plannedRiskUSD;
   double         fibHigh, fibLow;
   double         lastFibRatio;
   double         vpPOC, vpVAL, vpVAH;
   double         lastMedTR;
   double         avgSpread;
   double         structLevel;
   bool           lastBosBull, lastBosBear;
   datetime       lastEvalBar;
   datetime       signalTime;
   bool           signalLocked;
   string         statusReason;
   string         setupTag;

   // Control ejecución / reintentos / cooldown
   datetime       lastOpenTime;
   datetime       lastCloseTime;
   datetime       lastLossTime;
   datetime       lastSLTime;
   datetime       lastCloseBarTime;
   datetime       pauseUntil;
   int            consecSL;
   int            dailySLCount;
   datetime       lastRetryBar;
   datetime       lastRetryTime;
   int            retriesThisBar;

   // Snapshot vivo
   int            openCount;
   double         openPnL;
   int            openDir;
   double         openEntry;
   double         openSL;
   double         openTP;
   bool           slInProfit;
};

//--- Variables globales
CTrade            g_trade;
SymSlot           g_slots[MAX_TOTAL_SLOTS];
int               g_totalSlots          = 0;
ENUM_EXEC_MODE    g_execMode            = MODE_OFF;
bool              g_uiActive            = true;
bool              g_panelMinimized      = false;
bool              g_showNewsPanel       = true;
string            g_pfx                 = "SMCAUTOV700_";
long              g_panelChartId        = 0;
string            g_backBtnName         = "SMCAUTOV700_BTN_BACK_PANEL";
double            g_dailyPnL            = 0.0;
double            g_dayStartBalance     = 0.0;
int               g_dailyDayKey         = 0;
bool              g_dailyLocked         = false;
string            g_dailyLockMsg        = "";
datetime          g_cdResetTime         = 0;
bool              g_isTester            = false;

PosTrack          g_posTracks[TRACKED_POS_MAX];
int               g_posTrackCount       = 0;

//--- Cola Telegram no bloqueante
string            g_tgQueue[TG_QUEUE_MAX];
int               g_tgHead              = 0;
int               g_tgTail              = 0;

//--- Estado layout UI
bool              g_prevMinimized       = false;
bool              g_prevShowNews        = true;
int               g_prevCols            = 0;
int               g_prevChartW          = 0;
int               g_prevChartH          = 0;

//--- Estado Noticias USD
NewsDisplayItem   g_news[];
datetime          g_lastNewsRefresh     = 0;
bool              g_newsBlockedMajors   = false;
bool              g_newsProtectNow      = false;
string            g_newsBannerText      = "Consultando calendario USD nativo MT5...";
string            g_newsStatusMsg       = "";
ulong             g_alertedNewsIDs[ALERTED_NEWS_MAX];
int               g_alertedNewsCount    = 0;

//--- Paleta visual
color             CLR_PANEL_BG          = clrWhite;
color             CLR_PANEL_BORDER      = C'190,196,204';
color             CLR_HEADER_BG         = C'242,245,249';
color             CLR_TEXT_DARK         = C'28,34,44';
color             CLR_TEXT_MUTED        = C'96,108,124';
color             CLR_CARD_IDLE         = clrWhite;
color             CLR_CARD_IDLE_BDR     = C'200,206,214';
color             CLR_CARD_LOSS_BG      = C'255,156,28';
color             CLR_CARD_LOSS_BDR     = C'200,88,0';
color             CLR_CARD_WIN_BG       = C'224,247,230';
color             CLR_CARD_WIN_BDR      = C'40,148,72';
color             CLR_CARD_CD_BG        = C'255,248,230';
color             CLR_CARD_CD_BDR       = C'215,150,20';
color             CLR_CARD_SIG_BG       = C'232,245,255';
color             CLR_CARD_SIG_BDR      = C'30,115,190';
color             CLR_CARD_BLK_BG       = C'246,240,240';
color             CLR_CARD_BLK_BDR      = C'188,110,110';
color             CLR_BTN_GREEN         = C'34,139,34';
color             CLR_BTN_BLUE          = C'46,94,148';
color             CLR_BTN_RED           = C'192,48,42';
color             CLR_BTN_GRAY          = C'130,140,152';


//--- Módulos (orden de inclusión = orden de dependencia)
#include <SMC_AutoBot/SMC_Core.mqh>
#include <SMC_AutoBot/SMC_Engines.mqh>
#include <SMC_AutoBot/SMC_Execution.mqh>
#include <SMC_AutoBot/SMC_Charts.mqh>
#include <SMC_AutoBot/SMC_UI.mqh>

//+------------------------------------------------------------------+
//| Eventos principales MT5                                          |
//+------------------------------------------------------------------+
int OnInit()
{
   g_isTester      = (bool)MQLInfoInteger(MQL_TESTER);
   g_uiActive      = (!g_isTester && InpEnableUI);
   g_panelChartId  = ChartID();
   g_execMode      = (g_isTester || InpStartAuto) ? MODE_AUTO : MODE_OFF;
   g_showNewsPanel = (g_uiActive && InpShowNewsOnStart);
   g_totalSlots    = 0;

   if(g_uiActive)
   {
      DeleteByPrefix("SMCAUTOV680_");
      DeleteByPrefix("SMCAUTOV681_");
   }

   string resDJ30 = ResolveBrokerSymbol(InpSymDJ30);
   InitSlotDefaults(SLOT_DJ30, InpSymDJ30, resDJ30, false, InpDJ30FixedLot, InpDJ30CommPerLot);
   g_totalSlots++;

   string resGold = ResolveBrokerSymbol(InpSymGold);
   InitSlotDefaults(SLOT_GOLD, InpSymGold, resGold, false, InpGoldFixedLot, InpGoldCommPerLot);
   g_totalSlots++;

   string parts[];
   int n = StringSplit(InpSynthList, ',', parts);
   for(int i = 0; i < n && g_totalSlots < MAX_TOTAL_SLOTS; i++)
   {
      string item = TrimStr(parts[i]);
      if(StringLen(item) == 0) continue;
      string resolved = ResolveBrokerSymbol(item);
      if(StringLen(resolved) > 0 && IsSymbolAlreadyLoaded(resolved)) continue;
      InitSlotDefaults(g_totalSlots, item, resolved, true, InpSynthFixedLot, InpSynthCommPerLot);
      g_totalSlots++;
   }

   SyncHistoryCooldowns();
   UpdateUSDNewsCache(true);

   for(int i = 0; i < g_totalSlots; i++)
   {
      if(g_isTester && !InpTesterEvalAllSlots && LowerStr(g_slots[i].symbol) != LowerStr(_Symbol)) continue;
      EvaluateSlotSignal(i, false);
   }

   if(g_uiActive)
   {
      g_prevCols = -1;
      UpdateDashboard();
      EventSetTimer(MathMax(1, InpRefreshSec));
   }

   PrintFormat("[INIT] SMC AutoBot v7.00 DualEngine listo. Slots=%d Modo=%s Balance=$%.2f Tester=%s",
               g_totalSlots, (g_execMode == MODE_AUTO ? "AUTO" : "OF"),
               AccountInfoDouble(ACCOUNT_BALANCE), (g_isTester ? "SI" : "NO"));
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   if(!g_isTester) EventKillTimer();
   if(g_uiActive && reason != REASON_CHARTCHANGE)
   {
      DeleteByPrefix(g_pfx + "UI_");
      DeleteByPrefix(g_pfx + "LVL_");
   }
   ReleaseAllHandles();
}

void OnTick()
{
   ManageOpenPositions();

   // En Strategy Tester evaluamos al cierre de cada nueva vela dentro de OnTick
   if(g_isTester)
   {
      RefreshOpenPositions();
      UpdateDailyLockState();
      for(int i = 0; i < g_totalSlots; i++)
      {
         if(!g_slots[i].isValid) continue;
         if(!InpTesterEvalAllSlots && LowerStr(g_slots[i].symbol) != LowerStr(_Symbol)) continue;
         EvaluateSlotSignal(i, false);
         if(g_execMode == MODE_AUTO && !g_dailyLocked && g_slots[i].enabled &&
            g_slots[i].signalDir != 0 && g_slots[i].openCount == 0)
            ExecuteSlotOrder(i, false);
      }
   }
}

void OnTimer()
{
   if(g_isTester) return;
   FlushTelegramQueue();
   CheckBackToPanelClicks();
   RefreshOpenPositions();
   ManageOpenPositions();
   UpdateDailyLockState();
   UpdateUSDNewsCache(false);

   for(int i = 0; i < g_totalSlots; i++)
   {
      if(!g_slots[i].isValid) continue;
      EvaluateSlotSignal(i, false);
      if(g_execMode == MODE_AUTO && !g_dailyLocked && g_slots[i].enabled &&
         g_slots[i].signalDir != 0 && g_slots[i].openCount == 0 &&
         !IsNewsBlockedForSlot(i))
      {
         ExecuteSlotOrder(i, false);
      }
   }
   UpdateDashboard();
}

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong deal = trans.deal;
   if(deal == 0 || !HistoryDealSelect(deal)) return;
   // Filtro ESTRICTO: nunca contamina trades manuales o de otros EAs
   if(!IsBotMagic((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC))) return;

   string sym = HistoryDealGetString(deal, DEAL_SYMBOL);
   int idx    = FindSlotBySymbol(sym);
   if(idx < 0) return;

   long entry  = HistoryDealGetInteger(deal, DEAL_ENTRY);
   long reason = HistoryDealGetInteger(deal, DEAL_REASON);
   ulong posId = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   datetime now = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
   if(now <= 0) now = ServerTimeNow();

   if(entry == DEAL_ENTRY_IN)
   {
      g_slots[idx].lastOpenTime = now;
      return;
   }

   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
   {
      double net = HistoryDealGetDouble(deal, DEAL_PROFIT)
                 + HistoryDealGetDouble(deal, DEAL_COMMISSION)
                 + HistoryDealGetDouble(deal, DEAL_SWAP)
                 + HistoryDealGetDouble(deal, DEAL_FEE);
      double closePx = HistoryDealGetDouble(deal, DEAL_PRICE);
      g_dailyPnL += net;

      // Si es cierre parcial (la posición sigue abierta), NO limpiar señal ni activar cooldown
      if(IsPositionStillOpenById(posId))
      {
         int kp = FindPosTrack(posId);
         if(kp >= 0) { g_posTracks[kp].partialDone = true; SavePosTrackGVs(kp); }
         return;
      }

      string rReason = (reason == DEAL_REASON_SL) ? "SL" : ((reason == DEAL_REASON_TP) ? "TP" : "CLOSE");
      int k = FindPosTrack(posId);
      double rUSD = (k >= 0) ? g_posTracks[k].rUSD : 0.0;
      if(k >= 0)
      {
         WriteCSVJournalRow(g_posTracks[k], now, closePx, net, rReason);
         RemovePosTrackAndGVs(posId);
      }

      g_slots[idx].lastCloseTime    = now;
      g_slots[idx].lastCloseBarTime = iTime(g_slots[idx].symbol, GetSlotTF(idx), 0);
      g_slots[idx].signalDir        = 0;
      g_slots[idx].signalLocked     = false;

      // Solo cuenta como SL real si supera el umbral marginal (evita contar Break-Even con -$0.02!)
      double lossThresh = (rUSD > 0.0) ? (rUSD * InpBECountLossThresholdR) : 0.25;
      bool realLoss = (net <= -lossThresh);

      if(reason == DEAL_REASON_SL && realLoss)
      {
         g_slots[idx].lastSLTime   = now;
         g_slots[idx].lastLossTime = now;
         g_slots[idx].consecSL++;
         g_slots[idx].dailySLCount++;
         int waitSec = (g_slots[idx].consecSL >= InpMaxConsecSLPerSym) ? InpPauseAfterMaxSLSec : InpCooldownAfterSLSec;
         g_slots[idx].pauseUntil   = now + waitSec;
         g_slots[idx].statusReason = (InpMaxSLsPerSymDay > 0 && g_slots[idx].dailySLCount >= InpMaxSLsPerSymDay)
                                     ? StringFormat("MAX SL DIA (%d/%d)", g_slots[idx].dailySLCount, InpMaxSLsPerSymDay)
                                     : StringFormat("CD SL %dm", waitSec / 60);
         QueueTelegram(StringFormat("SL %s ($%.2f) | Hoy SL:%d/%d | Consec:%d | CD:%dm",
                                    sym, net, g_slots[idx].dailySLCount, InpMaxSLsPerSymDay, g_slots[idx].consecSL, waitSec / 60));
      }
      else if(realLoss)
      {
         g_slots[idx].lastLossTime = now;
         g_slots[idx].pauseUntil   = MathMax(g_slots[idx].pauseUntil, now + InpCooldownAfterLossSec);
         g_slots[idx].statusReason = StringFormat("CD LOSS %dm", InpCooldownAfterLossSec / 60);
      }
      else if(net > 0.0)
      {
         g_slots[idx].consecSL     = 0;
         g_slots[idx].statusReason = "WIN OK";
         QueueTelegram(StringFormat("WIN %s (+$%.2f) | Hoy:$%.2f", sym, net, g_dailyPnL));
      }
      else
      {
         g_slots[idx].statusReason = "BE OK";
      }

      SaveSignalCache(idx);
      UpdateDailyLockState();
      if(g_uiActive) UpdateDashboard();
   }
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!g_uiActive || g_isTester) return;
   if(id == CHARTEVENT_CHART_CHANGE) { UpdateDashboard(); return; }
   if(id != CHARTEVENT_OBJECT_CLICK) return;

   string ui = g_pfx + "UI_";
   if(StringFind(sparam, ui) != 0) return;
   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);

   if(sparam == ui + "BTN_MIN")   { g_panelMinimized = !g_panelMinimized; UpdateDashboard(); return; }
   if(sparam == ui + "BTN_NEWS")  { g_showNewsPanel = !g_showNewsPanel; if(g_showNewsPanel) UpdateUSDNewsCache(true); UpdateDashboard(); return; }
   if(sparam == ui + "BTN_AUTO")  { g_execMode = (g_execMode == MODE_AUTO) ? MODE_OFF : MODE_AUTO; UpdateDashboard(); return; }
   if(sparam == ui + "BTN_CLALL") { CloseAllPositions(); UpdateDashboard(); return; }
   if(sparam == ui + "BTN_RSTCD")
   {
      g_cdResetTime = ServerTimeNow();
      GlobalVariableSet(StringFormat("SMCA700_%I64u_CDRSTM", InpMagic), (double)g_cdResetTime);
      for(int i = 0; i < g_totalSlots; i++)
      {
         g_slots[i].pauseUntil = 0; g_slots[i].lastOpenTime = 0; g_slots[i].lastCloseBarTime = 0;
         g_slots[i].consecSL = 0; g_slots[i].dailySLCount = 0; g_slots[i].retriesThisBar = 0;
         SaveSignalCache(i);
         EvaluateSlotSignal(i, true);
      }
      UpdateDashboard();
      return;
   }
   if(StringFind(sparam, ui + "TOG_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(sparam, StringLen(ui + "TOG_")));
      if(idx >= 0 && idx < g_totalSlots) { g_slots[idx].enabled = !g_slots[idx].enabled; SaveSignalCache(idx); }
      UpdateDashboard();
      return;
   }
   if(StringFind(sparam, ui + "EXEC_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(sparam, StringLen(ui + "EXEC_")));
      ExecuteSlotOrder(idx, true);
      UpdateDashboard();
      return;
   }
   if(StringFind(sparam, ui + "OPEN_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(sparam, StringLen(ui + "OPEN_")));
      OpenSymbolChart(idx);
      return;
   }
   if(StringFind(sparam, ui + "CLOSE_") == 0)
   {
      int idx = (int)StringToInteger(StringSubstr(sparam, StringLen(ui + "CLOSE_")));
      CloseSlotPositions(idx);
      UpdateDashboard();
      return;
   }
}
//+------------------------------------------------------------------+