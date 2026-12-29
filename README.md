# bot-vantage — SMC AutoBot DualEngine v7.x (Vantage Raw ECN)

EA de MetaTrader 5 con dos motores: **A)** SMC real para DJ30 / XAUUSD+ (M5 entrada, M15 sesgo)
y **B)** motor estadístico para símbolos Spike (M1).

Lee primero [`AUDIT.md`](./AUDIT.md): diagnóstico de la efectividad (~35%), hallazgos y plan.

## Arquitectura

```
bot-vantage/
├── AUDIT.md
├── README.md
└── MQL5/
    ├── Experts/SMC_AutoBot/
    │   └── SMC_AutoBot.mq5        # Inputs, enums, structs, globals, handlers OnInit/OnTick/...
    └── Include/SMC_AutoBot/
        ├── SMC_Core.mqh           # Utilidades, persistencia, símbolos, riesgo, noticias, sesiones, historial
        ├── SMC_Engines.mqh        # Motor A (SMC) y Motor B (sintético): generación de señales
        ├── SMC_Execution.mqh      # Envío de órdenes y gestión de posiciones (BE, parcial, trailing)
        ├── SMC_Charts.mqh         # Niveles en gráfico, plantilla de símbolo, botón VOLVER AL PANEL
        └── SMC_UI.mqh             # Dashboard pantalla completa 5x2 + panel de noticias USD
```

### Origen del código y orden de inclusión
- Los `.mqh` son **extracciones textuales por rango de líneas** del EA de un solo archivo
  (v7.00, 3.438 líneas). No se reescribió la lógica.
- El orden de `#include` respeta el orden original de definición (`Core → Engines → Execution →
  Charts → UI`), así que la semántica de compilación es la misma que la del archivo único.
- Los `input`, `struct` y variables globales viven en `SMC_AutoBot.mq5` (antes de los includes).
- Los includes usan `<SMC_AutoBot/...>`: MQL5 los busca en `MQL5/Include`.

## Cambios respecto a v7.00

| Cambio | Tipo | Por defecto |
|--------|------|-------------|
| `RemovePosTrackAndGVs`: `PosGV(posId,"MAE")` (eliminado `pidSafe`) | Corrección cosmética | Activo |
| `InpStrictBOS`: BOS solo con cierre de la última vela y cuerpo a favor | Estrategia | **OFF** |
| `InpUseStrictOTE`: zona OTE 0.618–0.786 | Estrategia | **OFF** |

Los cambios de estrategia están detrás de inputs para validarlos por separado en Strategy Tester
antes de activarlos (ver `AUDIT.md` §6).

## Instalación en MetaTrader 5
1. Copia `MQL5/Experts/SMC_AutoBot/SMC_AutoBot.mq5` a `<Terminal>/MQL5/Experts/SMC_AutoBot/`.
2. Copia `MQL5/Include/SMC_AutoBot/*.mqh` a `<Terminal>/MQL5/Include/SMC_AutoBot/`.
3. Compila `SMC_AutoBot.mq5` en MetaEditor (F7) y revisa errores y warnings.
4. Arrástralo a un gráfico. Por defecto arranca en **OF** (`InpStartAuto=false`); pulsa **AUTO** tras validar.

> Estado: **no compilado ni probado** desde este repositorio (el entorno de desarrollo no incluye
> MetaEditor). Compila y valida en Demo antes de usarlo.

## Parámetros clave (defaults de v7.00)
| Grupo | Input | Default | Nota |
|-------|-------|---------|------|
| Riesgo | `InpRiskPctPerTrade` | 1.0% | Riesgo por operación |
| Riesgo | `InpDailyTargetPct` / `InpDailyMaxLossPct` | 5% / 3% | Tope diario |
| Motor A | `InpSMCMinScore` | 5/7 | Umbral de señal |
| Motor A | `InpEntryTF` / `InpHTF` | M5 / M15 | Temporalidades |
| Motor B | `InpSynthMinScore` | 3/4 | Muy permisivo (ver AUDIT §5.5) |
| Motor B | `InpSynthSafetyMaxHoldMin` | 0 | Time-stop desactivado (ver AUDIT §5.5) |
| Salidas | `InpTP1_R / TP2_R / TP3_R` | 1.0 / 1.6 / 2.2 | BE / parcial / nivel final |
| Salidas | `InpServerTP_R_Major` | 2.2 | Techo de ganancia (ver AUDIT §5.2) |

## Flujo de trabajo
- Un cambio de estrategia por vez; backtest de 3–6 meses; comparar contra el baseline con
  `SMC_v700_Journal_*.csv` (win-rate, profit factor, avg win/loss, max DD).
- Las variables globales están en el `.mq5`; los `.mqh` contienen funciones.
