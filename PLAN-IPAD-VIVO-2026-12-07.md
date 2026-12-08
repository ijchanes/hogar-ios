# iPad de la pared «vivo» — 2026-12-07

Ideas aprobadas por el dueño (todas menos «modo visita» y «desafío de consumo»). Se hacen por fases, cada una con
capturas del simulador iPad antes de TestFlight.

| # | Idea | Fase | Estado |
|---|---|---|---|
| 7 | Halo del borde: verde tenue / ámbar con algo en Atención / rojo que pulsa (humo, CO, fuga, UPS en batería, alarma) | 1 · 1.57.0 | hecho |
| 6 | Noche oscura: 23:30 → amanecer, reposo en rojo tenue con alarma, puerta y personas | 1 · 1.57.0 | hecho |
| 5 | Reloj de la energía: anillo 24 h con el kWh de la red por hora (en los dos reposos) | 1 · 1.57.0 | hecho |
| 4 | Cuadro vivo: foto de Immich «este día otros años» en el reposo (estilo por omisión) | 2 · 1.58.0 | hecho: servicio `cuadro-vivo` (stacks/hogar-push) → /media/cuadro de HA; la app lee por media_source |
| 8 | Llegada: foto + minutos al entrar al anillo de 25 km, se va al llegar | 2 · 1.58.0 | hecho en la app (coordenadas de person.*, sin cambios en HA) |
| 14 | Bitácora de Marbella: qué pasó con la casa cerrada (cortes, humedad, deshumidificador, puerta) | 2 · 1.59.0 | hecho: primer día tras abrir, en el Inicio del iPhone y en la pared (DEBUG `-bitacoraDebug YES`) |
| 1 | Plano que respira: tinte por presencia y ventana abierta con A/C | 3 · 1.60.0 | hecho en `tintePlano` (pared e iPhone); el consumo ya es la capa Energía de Casa en vivo |
| 2 | Rastro del día: deslizador 24 h sobre el plano (presencia y luces) | 3 · 1.60.0 | hecho: la línea de 24 h de Casa en vivo suma la presencia (verde ahora, huella 30 min) |
| 3 | El otro sitio en miniatura en la esquina del plano | 3 · 1.60.0 | hecho con el Lector de los widgets (manifiesto + estados); no se ve en el simulador (sin refresh token del otro sitio) |
| 9 | Gestos: dos dedos abajo apaga la pieza, arriba la deja en «leer» | 4 · 1.60.0 | hecho en el plano del Inicio y la pared (80 %, 3000 K) |
| 11 | Pregúntale a la casa | 4 · 1.60.0 | hecho: agente `conversation.casa_gpu_mac` de HA (Ollama del Mac, datos de la casa en el prompt); voz = dictado del teclado; ~18 s por respuesta |
| 12 | Tarjeta del mes vs. el año anterior, compartible | 4 · 1.60.0 | hecho: días 1–7; luz por estadística (año anterior por boletas), gas/agua por boletas prorrateadas cuando cubren el mes |

Capturas DEBUG: `DISPOSITIVO=ipad ARGS="-reposoDebug plano|reloj|noche" ./mac.sh simulador`.

DEBUG llegada: `ARGS="-reposoDebug cuadro -llegadaDebug Antonia"`.

## También en el iPhone (pedido del dueño, 7-dic)
Lo que sirva fuera de la pared se hace también en el iPhone, en la misma versión:
- **Reloj de la energía (5):** tarjeta en Energía del iPhone (anillo 24 h) — pendiente de 1.57 → va en 1.58.0
- **Llegadas (8):** cápsula arriba del Inicio del iPhone con quien viene llegando — 1.58.0
- **Cuadro vivo (4):** fondo opcional de la cabecera del Inicio con la foto de este día — 1.58.0
- Halo (7) y noche oscura (6): solo pared (en el iPhone ya está la tarjeta de Atención y el modo oscuro)
- Fases 3 y 4 (plano, rastro, Marbella mini, gestos, pregúntale, tarjeta del mes): a los dos desde el diseño

## Correcciones del dueño (7-dic, noche)
- 1.60.1: halo 12/18 pt; el otro sitio en franja bajo el plano; historial de preguntas por sitio con hora; error real a la vista
- 1.60.2: preguntas con Claude Haiku (`conversation.casa_claude`, 1–4 s); respaldo Qwen/Assist
- 1.60.3: tarjeta del mes y anillo de 24 h fuera del Inicio → sección **Resumen** del menú («insights»; lo nuevo de ese tipo va ahí, no al landing)

## Correcciones del dueño (8-dic, tarde) — 1.64.0
- «Resumen» pasa a llamarse **Insights** (el dueño no la encontraba); en el menú lateral de la pared va segunda, tras Casa
- Ascensor del plano: pozo negro a ras de piso, sin muros (ruido visual)
- Título del plano = nombre de la casa: **Terralta / Bahía Bonita** (`Sitio.titulo`), antes «Casa»
- Brillo del reposo con fotos: `pared.brillo.fotos` es el techo; escala con los lux de la pieza (cámara; sin ella, elevación del sol)
  entre 6 % y el techo, y sube +25 % (hasta el brillo de día) con alguien en el Master (`binary_sensor.presencia_pieza_master`) o
  movimiento frente a la cámara
