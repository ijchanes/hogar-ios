# iPad de la pared «vivo» — 2026-12-07

Ideas aprobadas por el dueño (todas menos «modo visita» y «desafío de consumo»). Se hacen por fases, cada una con
capturas del simulador iPad antes de TestFlight.

| # | Idea | Fase | Estado |
|---|---|---|---|
| 7 | Halo del borde: verde tenue / ámbar con algo en Atención / rojo que pulsa (humo, CO, fuga, UPS en batería, alarma) | 1 · 1.57.0 | hecho |
| 6 | Noche oscura: 23:30 → amanecer, reposo en rojo tenue con alarma, puerta y personas | 1 · 1.57.0 | hecho |
| 5 | Reloj de la energía: anillo 24 h con el kWh de la red por hora (en los dos reposos) | 1 · 1.57.0 | hecho |
| 4 | Cuadro vivo: foto de Immich «este día otros años» en el reposo | 2 | falta clave de API de Immich solo lectura para la app |
| 8 | Llegada: foto + minutos al entrar al anillo de 25 km, se va al abrir la puerta | 2 | usa llegada_programada (anillos 80/25) |
| 14 | Bitácora de Marbella: qué pasó con la casa cerrada (cortes, humedad, deshumidificador, puerta) | 2 | sensor resumen en HA Marbella |
| 1 | Plano que respira: tinte por presencia, consumo y ventana abierta con A/C | 3 | extiende `tintePlano` (Ronda.swift) |
| 2 | Rastro del día: deslizador 24 h sobre el plano (presencia y luces) | 3 | historial de HA |
| 3 | Marbella en miniatura en la esquina del plano de Terralta | 3 | segunda conexión a HA (solo lectura) |
| 9 | Gestos: dos dedos abajo apaga la pieza, arriba la deja en «leer» | 4 | |
| 11 | Pregúntale a la casa: voz → `casa-texto` (stack ia) → respuesta en tarjeta | 4 | clave propia del cliente en LiteLLM |
| 12 | Tarjeta del mes: kWh, gas, A/C vs. mismo mes del año anterior (boletas), compartible | 4 | |

Capturas DEBUG: `DISPOSITIVO=ipad ARGS="-reposoDebug plano|reloj|noche" ./mac.sh simulador`.
