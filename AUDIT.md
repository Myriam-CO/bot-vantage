# Auditoría — SMC AutoBot v7.00 DualEngine (Vantage Raw ECN)

> **Propósito del documento:** evaluar la efectividad actual (~35%) del EA adjunto,
> identificar errores de corrección y debilidades de estrategia que limitan el
> win-rate / la expectativa matemática, y proponer un plan priorizado y *testeable*
> para subirla. El código auditado es el archivo `SMC_AutoBot_MTS_Unified_EA_v7-00_DualEngine.txt`
> (3.439 líneas, MQL5), que en este repo se reestructura en módulos (ver `README.md`).

---

## 1. Resumen ejecutivo

| Ítem | Hallazgo |
|------|----------|
| Calidad general del código | **Alta.** Arquitectura de doble motor, gestión de riesgo por % de balance, lotaje dinámico, filtros de spread/sesión/noticias, journal CSV con MFE/MAE, UI completa. Es un EA "de producción", no un prototipo. |
| Efectividad actual (~35%) | Se interpreta como **win-rate** (≈35% de operaciones cerradas en ganancia). Con el perfil R:R por defecto eso sitúa al bot **cerca del punto de equilibrio**, no rentable de forma robusta. |
| Causa principal | No es un bug de ejecución, sino **calidad de entrada** (señales demasiado permisivas sobre niveles no confirmados) y **techo de ganancia** (TP servidor fijo en 2.2R que no deja correr a los ganadores). |
| Bugs de corrección | **2 de baja gravedad** (no rompen el bot pero afectan contabilidad/robustez). Ningún bug crítico de ejecución encontrado. |
| Motor sintético (SpikeUp/Down) | **Riesgo de expectativa negativa**: la salida por spike exige ≥0.8R mientras el riesgo es 1R (SL estructural = 4.5×MedTR). Con 0.8:1 el punto de equilibrio exige ~56% de win-rate, y el motor entra con 3 de 4 factores (muy permisivo). Requiere validación en Vantage (la disponibilidad de estos símbolos en Vantage no está verificada). |
| Acción recomendada | Aplicar los fixes de corrección + 4 mejoras de estrategia **gated por inputs** (activables/desactivables), y validar cada una en Strategy Tester con el journal CSV antes de combinarlas. |

---

## 2. ¿Qué significa "35% de efectividad"?

En contexto de trading el término "efectividad" casi siempre se refiere al **win-rate** (porcentaje de trades que cierran en ganancia). Con los parámetros por defecto del EA:

- Riesgo por trade: **1% del balance** (`InpRiskPctPerTrade = 1.0`).
- SL estructural: `MedTR × [1.8 … 4.5]` (Motor A) → definimos **1R**.
- TP1 = **1.0R** → dispara Break-Even (protege capital).
- TP2 = **1.6R** → cierre parcial del 50% (`InpPartialClosePercent = 50`).
- TP3 = **2.2R** → TP de servidor que cierra el resto.
- Trailing desde **1.4R**.

### Expectativa matemática simplificada (Motor A)

Sea `w` la probabilidad de ganar (llegar a TP3). Si una operación ganadora entrega en promedio
`0.5×1.6R + 0.5×2.2R = 1.9R` (mitad cerrada en TP2, mitad en TP3), y una perdedora `-1R`
(más una fracción pequeña que queda en BE ≈ 0 por comisión), la expectativa por trade es:

```
EV ≈ w·1.9R − (1−w)·1R
```

| Win-rate (w) | EV por trade |
|---|---|
| 30% | −0.13R |
| 35% | +0.065R |
| 40% | +0.26R |
| 50% | +0.45R |

**Conclusión:** a 35% el sistema es *apenas* positivo (≈+0.07R/trade, <0.1% del balance por
operación). Cualquier fricción (slippage, comisiones ECN, un par de SL amplios por noticia) lo
lleva a terreno negativo. **Para que el bot sea robustamente rentable** necesitamos llevar el
win-rate a ~45–50% **o** subir el R promedio ganador (dejar correr), o ambos.

> Nota: si "35%" se refiere a % de señales que terminan en TP (cualquiera) vs SL, el diagnóstico
> es el mismo: el techo de ganancia en 2.2R limita la recuperación ante rachas de SL.

---

## 3. Arquitectura actual (y propuesta de este repo)

El EA original es un **solo archivo** de ~3.400 líneas con dos motores:

- **Motor A — SMC real** (DJ30 / XAUUSD+): BOS/CHoCH, sweep de liquidez, Order Block / FVG,
  Fibonacci OTE con dirección de impulso verificada, 3×EMA + EMA50(HTF) + SAR + MACD + RSI + Volume
  Profile. Puntúa 0–7 factores; entra con `score ≥ 5`.
- **Motor B — Estadístico sintético** (SpikeUp*/SpikeDown*): entra en deriva tranquila y sale en
  spike a favor.

Esta auditoría reestructura ese archivo en **módulos MQL5** (ver `README.md`):

```
MQL5/Experts/SMC_AutoBot/SMC_AutoBot.mq5   # orquestador: inputs, structs, globals, handlers
MQL5/Include/SMC_AutoBot/SMC_Core.mqh      # utils, persistencia, mercado, slots, noticias,
                                           #   sesión, historial, volatilidad, riesgo, indicadores
MQL5/Include/SMC_AutoBot/SMC_Engines.mqh   # EvaluateSMCSlot (Motor A) / EvaluateSynthSlot (Motor B)
MQL5/Include/SMC_AutoBot/SMC_Execution.mqh # ExecuteSlotOrder / ManageOpenPositions / cierres
MQL5/Include/SMC_AutoBot/SMC_Charts.mqh    # niveles en gráfico, plantilla, botón VOLVER
MQL5/Include/SMC_AutoBot/SMC_UI.mqh        # dashboard pantalla completa
```

El orden de `#include` preserva el orden de definición original → **la semántica de compilación es
idéntica al archivo único**; solo se reorganiza para edición eficiente y se aplican los fixes.

---

## 4. Hallazgos — Bugs de corrección

### 4.1 [BAJA] `RemovePosTrackAndGVs` usa `pidSafe(posId)` solo en la clave "MAE"
```mql5
GlobalVariableDel(PosGV(pidSafe(posId), "MAE"));   // las demás usan PosGV(posId, ...)
```
`pidSafe()` es una identidad, así que no hay efecto funcional; es solo inconsistencia.
**Estado: CORREGIDO** en `SMC_Core.mqh` (`PosGV(posId,"MAE")`, y se eliminó `pidSafe`).

### 4.2 [BAJA] Captura de `posId` post-ejecución frágil
En `ExecuteSlotOrder`, tras el fill se hace `PositionSelectByTicket(ordTicket)` para recalibrar
SL/TP. En MT5 el *order ticket* de una orden de mercado **no es** el *position ticket*, por lo que
esa rama suele fallar y se depende del fallback vía `HistoryDealSelect`. Funciona, pero es frágil.
**Estado: PENDIENTE (no verificado).** La sugerencia original de usar `g_trade.ResultPosition()` no
pudo confirmarse contra la API de `CTrade` en este entorno (no hay compilador MetaEditor aquí), así
que no se cambió. Validar primero en compilación antes de sustituir.

### 4.3 [OBSERVACIÓN] `BuildTradeLevels` valida `serverTPR < InpMinRR*0.98` sobre el *input*, no sobre el R:R real
**Estado: NO CAMBIADO** (requiere decidir la política de rechazo; ver §6).
```mql5
if(serverTPR > 0.0 && serverTPR < InpMinRR * 0.98) { ... "RR LOW"; return false; }
```
Esto rechaza solo si el parámetro de TP es < 1.47R. No verifica el R:R efectivo dado el SL
estructural real (que puede ser >2.2×MedTR). No es un bug de pérdida, pero el filtro "RR mínimo"
es más débil de lo que parece. Recomendación: comparar `serverTPR` contra el `distChosen/MedTR`
real calculado.

---

## 5. Hallazgos — Debilidades de estrategia (lo que limita el win-rate)

### 5.1 [ALTA] Señal "cerca del nivel" demasiado permisiva (Motor A)
El escaneo de OB/FVG/sweep recorre hasta `InpSMCLookback` (90) velas buscando **cualquier** nivel
no mitigado y marca el factor como cumplido si el precio actual está "cerca":
```mql5
if(!mitigated && l1 <= gHi && c1 >= gLo) { obFvgBull = true; ... }
```
El problema: cualquier barra cuyo *low* toque el techo del FVG y cierre por encima del piso lo
marca. Como la mayoría de los precios están por encima de la mayoría de los FVGs alcistas
históricos, **este factor casi siempre puntúa**, inyectando señales de baja calidad. Lo mismo para
Order Blocks y sweeps.

**Impacto:** baja el win-rate porque entra en "zonas" lejanas a la reacción real del precio.
**Mejora (ver §6.1):** considerar **solo el nivel no mitigado MÁS RECIENTE** y exigir que la vela
de señal respete ese nivel como soporte/resistencia (mecha dentro + cierre fuera), no "cualquiera".

### 5.2 [ALTA] Techo de ganancia fijo en 2.2R (Motor A)
El TP de servidor está clavado en `InpServerTP_R_Major = 2.2`. Una vez en TP2 (1.6R) se cierra el
50% y el resto va a 2.2R. Es decir: **los ganadores grandes se cortan sistemáticamente**. En SMC,
cuando la estructura se rompe a favor, el movimiento suele extenderse; matar el 50% restante en
2.2R limita el R promedio ganador y obliga a necesitar win-rates altos para ser rentable.

**Mejora (ver §6.2):** tras el cierre parcial, en lugar de TP servidor fijo, usar **trailing
apretado que deje correr** (lock-in cada X×MedTR) para capturar extensiones sin regalar lo ganado.

### 5.3 [MEDIA] BOS definido de forma muy laxa
```mql5
for(int k=1;k<=lim;k++) if(sh1>0 && rates[k].close > sh1) bosBull = true;
```
Cualquier cierre por encima de un swing high de los últimos 12 bars cuenta como BOS. No exige que
sea la ruptura de estructura *más reciente* ni confirmación de vela. Aporta un punto casi gratis y
favorece señales en tendencias ya agotadas.
**Mejora:** BOS solo si el cierre rompe el **último** swing relevante y la vela confirma (cierre
fuerte en dirección).

### 5.4 [MEDIA] Entrada a precio de mercado 1 vela después de la señal
La señal se forma sobre la vela cerrada `[1]` y la ejecución ocurre en la siguiente evaluación
(OnTimer/OnTick). En M5 eso son hasta 10–60s de retraso; el precio puede haber avanzado, empeorando
el R:R real vs el calculado y aumentando SL-hits.
**Mejora:** opción de **confirmación de vela** (entrar solo si la vela siguiente rompe el alto/bajo
de la vela de señal) para filtrar falsas rupturas, o entrada límite en el nivel.

### 5.5 [ALTA para Motor B] R:R desfavorable del motor sintético
SL = `MedTR × 4.5` (×1.15 en 150) pero la salida en spike exige solo `≥ 0.8R`
(`InpSynthMinSpikeCloseR`). R:R de la operación ≈ 0.8 / 4.5 = **0.18**. Para ser +EV necesita
win-rate altísimo o spikes muy grandes. Además estos símbolos (`SpikeUp150`…) son típicos de
**Deriv (Boom/Crash)**, no de Vantage → en Vantage `ResolveBrokerSymbol` probablemente devuelva
`""` y el motor quede inactivo (lo cual, paradójicamente, puede estar *ayudando* a no destruir
capital).
**Corrección de la auditoría original:** antes se calculó R:R = 0.8/4.5 ≈ 0.18. Eso era un error:
R se define por la distancia del SL, así que la relación es 0.8R ganado por 1R arriesgado (≈0.8:1,
equilibrio ≈56% de aciertos). El problema real sigue siendo que el umbral de spike y la entrada
con 3/4 factores son muy permisivos.
**Mejora:** validar en Vantage si los símbolos existen; recalibrar SL (`InpSynthMaxSLMult`) y
subir `InpSynthMinScore` / `InpSynthMinSpikeCloseR` según backtest.
**Hallazgo adicional:** `InpSynthMinScore = 3` de 4 factores (no mencionado antes): combinado con
`CATCH_SPIKE`, habilita entradas en casi cualquier vela tranquila.

### 5.6 [MENOR] `momBull/momBear` acopla VP con RSI de forma redundante
Las condiciones de momentum dan el punto si `(hist1>=hist2 && RSI∈[40,72])` **o** `(precio cerca de VAL/VAH && RSI<=72)`. El segundo OR es muy permisivo y suele cumplirse, inflando el score.
**Mejora:** requerir MACD-histograma **y** RSI en zona, y que el precio esté realmente en el
borde del value area, no solo "cerca ± 0.8×MedTR".

---

## 6. Plan priorizado para SUBIR la efectividad (testeable)

Cada mejora se implementa como **input nuevo, apagado por defecto** (modo compatibilidad con v7)
para que puedas activarla y medirla aisladamente en Strategy Tester usando el `SMC_v700_Journal_*.csv`.

| # | Mejora | Input nuevo | Esperado | Riesgo |
|---|--------|-------------|----------|--------|
| 6.1 | **Solo nivel SMC más reciente + reacción real** (fix §5.1) | — | ↑ win-rate | Bajo | **Pendiente** |
| 6.2 | **Trailing "let runners" tras parcial** (fix §5.2) | — | ↑ R promedio ganador | Bajo–Medio | **Pendiente** |
| 6.3 | **Confirmación de vela** antes de ejecutar (fix §5.4) | — | ↓ falsas entradas | Bajo | **Pendiente** |
| 6.4 | **BOS estricto** (cierre de la última vela + cuerpo a favor) (fix §5.3) | `InpStrictBOS` | ↑ calidad de estructura | Bajo | **Implementado (OFF por defecto)** |
| 6.4b | **OTE estricto 0.618–0.786** (fix de §5 / §2 de la auditoría) | `InpUseStrictOTE` | ↓ entradas en retrocesos profundos | Bajo | **Implementado (OFF por defecto)** |
| 6.5 | **Motor B**: time-stop, SL y umbral de salida | `InpSynthSafetyMaxHoldMin`, `InpSynthMaxSLMult`, `InpSynthMinSpikeCloseR` | evita drenaje | Bajo | **Solo parámetros existentes; no cambiado por defecto** |
| 6.6 | Filtro RR real usando SL estructural calculado (fix §4.3) | — | evita trades < MinRR real | Bajo | **Pendiente** |

**Metodología de validación recomendada:**
1. Backtest 3–6 meses, M5/M15, DJ30 + XAUUSD+, spread real de Vantage.
2. Activar **una** mejora a la vez; comparar contra baseline v7 con el CSV (win-rate, PF, max DD,
   avg win / avg loss, %BE).
3. Combinar solo las que mejoren PF y mantengan DD controlado.
4. Walk-forward: entrenar en 2/3, validar en 1/3.

---

## 7. Otras observaciones de operación

- **Arranque en OFF:** `InpStartAuto=false` → el bot inicia en modo OF y requiere pulsar AUTO.
  Correcto como red de seguridad; documentarlo para no "no operar" por error.
- **Tope diario / cooldowns:** bien diseñados (meta 5%, pérdida 3%, cooldown post-SL 15 min,
  pausa 1h tras 2 SL seguidos). Son los verdaderos protectores de capital.
- **Journal CSV con MFE/MAE:** excelente para auditoría. Úsalo para medir cuánto "regalas" al
  cortar en 2.2R (compara MFE vs close R).
- **Noticias USD nativas MT5:** buen filtro; confirma que el calendario esté habilitado en el
  terminal y que la zona horaria del servidor coincida con la lógica de `ServerToColombiaOffsetSec`.

---

## 7b. Estado de verificación (honesto)

- **Compilación:** NO verificada. El entorno de este agente no tiene MetaEditor/MQL5. Antes de usar
  el EA, compílalo en MetaEditor y revisa warnings.
- **Backtest:** NO realizado. Las cifras de la §2 son estimaciones analíticas, no resultados.
- **Código:** los módulos `.mqh` son extracciones textuales por rango de líneas del archivo original
  (sin reescritura); los cambios de lógica son solo los marcados `[v7.1]`.

## 8. Roadmap de desarrollo en este repo

1. **Fase 0 — Base:** EA modular (extracción fiel) + fix §4.1 + flags 6.4/6.4b. Compilar y validar.
2. **Fase 1 — Efectividad (Motor A):** implementar 6.1, 6.3, 6.4 y validar en tester.
3. **Fase 2 — Salidas:** implementar 6.2 (let runners) y medir avg-win.
4. **Fase 3 — Motor B:** 6.5, o desactivación si no hay símbolos en Vantage.
5. **Fase 4 — Instrumentación:** panel de métricas en vivo (win-rate, PF, DD) leyendo el CSV.

> Todos los cambios de estrategia quedan **gated por input** para no romper el comportamiento
> actual hasta que estén validados. El objetivo es pasar de ~35% a un perfil en el que
> `win-rate × avg_win > (1−win-rate) × avg_loss` con margen y DD acotado.
