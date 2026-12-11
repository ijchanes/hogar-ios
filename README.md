# Hogar — app nativa para iOS

App SwiftUI (iOS 17+) para los HA de Terralta y Marbella. Empezó el 2026-10-22 a pedido del dueño ("opción 4": nativa
de verdad, no un envoltorio web). Distribución: Apple Developer Program → instalación directa y TestFlight.

## Cómo funciona
- **Sin entidades escritas en la app.** Al conectarse baja `/local/hogar-app/manifest.json` de cada HA, que genera
  `stacks/ha_dashboards/hogar_app.py` con las mismas fuentes del dashboard Hogar (`hogar_sitios.SITES`, `energia.SITES`,
  la distribución de `hogar_vistas` y el resumen del Homelab). Cambiar una pieza = `python3 hogar_app.py` (sin recompilar)
- **API WebSocket de HA** propia (`Core/Conexion.swift`, sin dependencias): `subscribe_entities` (estados en vivo),
  `call_service`, `render_template` (fichas del Homelab: las mismas plantillas Jinja del dashboard),
  `recorder/statistics_during_period` (gráficos con Swift Charts) y `recorder/statistic_during_period` (kWh de hoy)
- **Sesión:** usuario y contraseña de HA por el login flow nativo (`Core/Auth.swift`, client_id `https://hogar.terralta.app/`);
  el refresh token queda en el llavero, por sitio
- **Red:** prueba la IP local (`10.10.31.6` / `10.10.71.6`, 2,5 s) y si no responde usa Cloudflare
  (`haos.globalhomelab.com` / `haos-marbella.globalhomelab.com`), que exige el **certificado de cliente** (mTLS):
  se importa una vez en Ajustes (`appdata/cloudflare-mtls/iphone-ignacio.p12` + su contraseña) y queda en el llavero
- **Íconos:** la fuente Material Design Icons 7.4.47 (la misma de HA) + `mdi.json` (nombre → código)

## Paridad con el web (v0.3, sprints 3-4)
- La app **dibuja las mismas tarjetas del Hogar web**: `stacks/ha_dashboards/hogar_app_vistas.py` traduce todas las vistas
  y pop-ups (con sus acciones, visibilidad y anchos) a `vistas.json`; `Vistas/Render.swift` las dibuja en nativo.
  Cambia el web → cambia la app, sin recompilar. Cobertura: `PARIDAD.md` (`python3 hogar_app_vistas.py paridad`)
- **Motor JS** (`Core/MotorJS.swift`, JavaScriptCore + moment): ejecuta los `js`/`lib` de hogar-fichas con un `hass`
  equivalente (estados en vivo + `callWS`), así los valores calculados son los del web. Los JS triviales
  (`hass.states['X']?.state`) se leen en vivo sin JS
- **Detalle universal** (`Vistas/Detalle.swift`): toda entidad abre su gráfico 1 h · 24 h · 7 d · 30 d (o su registro)
  y sus controles por dominio; las fichas con `hogar_detalle` abren sus pestañas del web
- Inicio nativo: saludo, fecha, familia (foto, en casa o fuera y desde cuándo), clima con pronóstico de 5 días

## v1.69.1 (2026-12-11) — Consumo del A/C en su panel
- El panel del A/C (tocar el A/C en cualquier parte) muestra el reparto de la unidad exterior Hoy / Mes entre Master, Living y «Unidad sola», con la pieza del panel destacada: ya no hay que ir a Energía › Consumos.
- Colores del reparto (Master salía gris) y el gráfico de potencia ya no queda girando si la consulta vuelve vacía: reintenta y, si no hay datos, lo dice.

## v1.69.0 (2026-12-11) — Local primero y A/C por pieza
- Control local primero (pedido del dueño): los termostatos Netatmo de Terralta reciben la consigna y el apagado por HomeKit (local) cuando están disponibles; los programas (Programa, Ausente, Antiheladas, Turbo) siguen por la nube y además devuelven el termostato local a su programa. Sin el local, todo por la nube como antes. Manifiesto `local_primero`.
- Energía › Consumos › Aire acondicionado: tarjeta «Por pieza» con el total de la unidad exterior repartido entre Master y Living (W ahora, %, $ o kWh de la ventana) y la «Unidad sola». Manifiesto: `partes` del equipo.

## v1.68.0 (2026-12-11) — A/C locales (wind free)
- Los A/C de Terralta pasaron a LocalThings (control local, sin la nube de Samsung): el wind free dejó de ser un «preset» del equipo y es un interruptor propio. El widget del A/C lo lee del estado de HA y la tarjeta «Cambios» del clima suma el historial de ese interruptor (los cambios de wind free siguen apareciendo con quién los hizo). En el pop-up de la pieza el wind free es una ficha «Wind free» aparte.

## v1.67.0 (2026-12-10) — Encabezado de Luces
- Propuesta B del lienzo «Luces · encabezado»: el encabezado de Luces es la tarjeta «Ahora» de Uso de luces (`LucesAhora`, compartida con Consumos › Iluminación): n/total, W, barra y cápsulas por pieza (abren la pieza) y pie «N de M piezas · $ este mes · Apagar todas» ($ = kWh de Powercalc del mes × precio actual).

## v1.66.1 (2026-12-10) — Cuadro de la pared
- Cápsula con día, mes y año de la foto (cuadro-vivo nombra `AAAA-MM-DD_<id>.jpg`; sin fecha, el año). Deslizar a los lados avanza/retrocede; tocar despierta. El reporte de la pared (`script.hogar_pared_estado`) falla en silencio (`servicio(…, silencioso: true)`): al reiniciar HA aparecía «not found».

## v1.66.0 (2026-12-10) — Flujo «Riel»
- Flujo del Homelab rediseñado (propuesta A con la animación de la B): Red (W, abajo V) → UPS → **Escritorio** (UPS − NAS) → ORICO, íconos sobre un riel con un punto que corre; ramas sin cajas, con divisores. Manifiesto: `flujo.esc_w`/`nav_esc` (las versiones viejas los ignoran). GPU después de la CPU en el Pulso (solo manifiesto).

## v1.65.4 (2026-12-10) — Consumo real del NAS en el flujo
- La caja ORICO del Flujo muestra el **consumo real del NAS** (enchufe Meross «Nas» del Home Office, `flujo.nas_total`) con «CPU 15 W» como segunda línea. Mientras el enchufe marque < 1 W (el NAS aún no está conectado a él) sigue como antes: W de la CPU y «CPU · °C».

## v1.65.3 (2026-12-10) — Flujo del Homelab más compacto, sin texto suelto
- Fuera el «107 W del Home Office» suelto del encabezado: esos W (lo que toma el UPS: NAS + Mac Studio + monitores) van como segunda línea de la caja **Red**. La caja del ORICO dice «CPU · 72 °C» bajo sus W (son de la CPU: el NAS completo no tiene medidor propio). Cajas del flujo y ramas más chicas (ícono 16, menos relleno, 84 de ancho).

## v1.65.2 (2026-12-10) — Estado del homelab en una fila
- «Todo bien · Respaldos al día» pasa de héroe con cifra grande a **una sola fila** (ícono, estado y detalle; ~mitad de alto). Con problemas: ámbar/rojo con chevron, y tocar abre los avisos como antes. Los dos sitios.

## v1.65.1 (2026-12-10) — GPU en el Pulso del ORICO
- «Pulso del ORICO» suma un quinto anillo **GPU** (uso de la iGPU Intel, `sensor.nas_gpu_uso`) y, bajo el nombre, **quién la está usando** (FileFlows, Plex, Immich…; `sensor.nas_gpu_proceso`, oculto en reposo). Tocar el bloque abre Homelab › NAS › Host, con el gráfico de la GPU. Manifiesto: `pulso[].s` (opcional).

## v1.65.0 (2026-12-10) — Homelab integrado
- El Homelab de Terralta deja las tarjetas por servidor y cuenta una sola historia (propuesta aprobada por el dueño, lienzo «Homelab · propuesta»): **Flujo** animado Red → UPS → ORICO → Home Assistant · Contenedores · Discos (cada nodo lleva a su detalle), **Pulso del ORICO** (CPU, RAM/ARC, temperatura del CPU y del Home Office + CPU de hoy), **Almacenamiento** (los 3 pools con % y lo libre), **Ruta del respaldo** (Snapshots → Réplica → Respaldo de HA → Drive, con «Anoche completa» o «Revisar»), **Esta noche** (los trabajos programados con su hora; de madrugada marca el que corre) y **Marbella** (HA y UniFi por el sondeo de servicios, el MS-01 «en camino»).
- El MS-01 salió del Homelab de Terralta: vive en Marbella.
- iPhone en una columna; la pared en tres. Datos: manifiesto `homelab_vivo` (`hogar_app.homelab_vivo`). QA: `./mac.sh qa terralta HomelabQA`.

## v1.56.0 (2026-12-07) — Tableros: editar sobre el dibujo, jerarquía nueva
- Evaluación del dueño: tablero 8/10, jerarquía 6/10, editor 1/10 («parece un listado de texto más que un editor bien hecho»).
  Elegido: «sobre el dibujo»; jerarquía con líneas de árbol, menos filas, «sin identificar» claro y editar ahí mismo.
- ✏️ ya no abre una lista: entra en **modo edición en la misma pantalla** (`EdicionTablero` en `TableroEdicion.swift`; borrador,
  Cancelar / Guardar, «…» = copiar a Energía de HA, volver al original).
  - **Tableros**: los rieles a todo el ancho; mantener un módulo y moverlo (soltar sobre otro = queda antes; sobre «+» = al final del
    riel). Un automático que queda a la derecha de un diferencial pasa a colgar de él (`ubicarModulo`). «+» del riel = agregar módulo.
  - Tocar un módulo → **tarjeta abajo** (`TarjetaEdicion`): nombre, tipo (menú), calibre en fichas, N.º y ancho, «Protegido por»,
    sus **equipos como fichas** que se arrastran a otro automático, «+ Equipo» (sensor W → equipo con su kWh), medidor, Borrar,
    «Más campos» (la ficha completa de antes).
  - **Jerarquía**: mantener una fila (o una ficha de automático) y soltarla sobre otra = colgarla de esa.
  - Gesto propio (`LongPress → Drag` en el espacio «tableros», marcos por `MarcoKey`), sin `.draggable` del sistema.
- **Jerarquía**: líneas de árbol (`guiasArbol`), cada diferencial como bloque azul con sus automáticos en fichas (número + W; tocar
  abre sus equipos debajo), barra partida medido / **sin identificar** (gris, con la cifra) en vez de una fila más; abierta por
  omisión (plegar en los tableros escondía el B42, que cuelga de Escalera).
- QA: `./mac.sh qa terralta TableroQA` (mueve el 15 sobre el 17 y la luz del Living del 1 al 2; no guarda). DEBUG:
  `HOGAR_DET=tablero-editar[:<id>]`, `tablero-editar-j…` (edición en la jerarquía), `tablero-jerarquia`.

## v1.55.3 (2026-12-07) — Tableros: no se cae al mantener apretado
- Reporte de TestFlight del dueño («Caída por dejar apretado», 1.55.2): trap dentro de SwiftUI desde el gesto (Gestures → UIKit →
  SwiftUI), sin código de la app en la pila. Las filas del editor combinaban `.draggable` + `.dropDestination` + `.contextMenu` +
  `.swipeActions` sobre un `NavigationLink` en `List`. Se sacan el arrastre de las filas y de los rieles; queda Mover. El editor se
  rediseña aparte (evaluación del dueño: tablero 8/10, jerarquía 6/10, editor 1/10).
- QA nuevo: `./mac.sh qa terralta TableroQA` (abre el editor y mantiene apretada una fila).

## v1.55.2 (2026-12-07) — Tableros: arrastrar y soltar, colores por tipo
- Dueño: «bug de navegación: edito válvulas desde el diferencial, al regresar parpadea y vuelve a la ventana anterior»; «diferenciales /
  breakers / medición diferenciados por color y orden (los breakers cuelgan de diferenciales)»; «podría ser drag and drop más que
  editar campos».
- Arreglo: el editor abierto desde «Editar» de una ficha volvía a empujar ese nodo cada vez que se regresaba a la lista (`.task`
  sin guardia); ahora lo hace una sola vez.
- Colores por tipo en la Jerarquía, el editor y los rieles (`TableroVista.colorTipo`): diferencial azul, automático gris, medidor
  verde, contactor naranja, respaldo violeta, equipo turquesa, tablero/empalme ámbar; cápsula `CapsulaTipo` («DIF 40A», «16», «MED»).
  Hijos ordenados por tipo (`ArbolT.hijosOrdenados`): contactor, diferenciales, automáticos por número, medidores, equipos. Los
  diferenciales con nombre genérico muestran «protege 1–3».
- **Arrastrar y soltar**: en la jerarquía del editor, mantener un nodo y soltarlo sobre otro = colgarlo de ese (`puedeColgar`; los
  módulos que cambian de tablero van a un riel del nuevo); en la ficha de un tablero, «Posiciones» con los rieles arrastrables
  (`RielArrastrable`: soltar sobre un módulo = queda antes; sobre «+» = al final del riel).

## v1.55.1 (2026-12-07) — Tableros: mover un equipo de circuito
- Dueño: «moví el calefón del circuito del HO al de emergencia; eso no lo puedo hacer desde la app (o no entendí cómo)».
- La ficha de cualquier nodo (tocar un módulo o una fila) tiene **Editar** (administrador) → abre el editor directo en ese nodo.
- En el editor: «Conectado a … **Mover…**» (antes «Aguas arriba»), deslizar = **Mover** / Borrar, y el menú contextual «Mover a
  otro circuito o tablero…».
- 🚨 Arreglo: la vista leía `hogar_tableros` antes de que la conexión estuviera lista y, si fallaba, mostraba la semilla; editar y
  guardar ahí pisaba lo guardado. Ahora reintenta y el ✏️/Editar esperan a saber qué hay en HA (`Casa.leerTableros`).
- DEBUG: `HOGAR_DET=tablero-editar:<id>`.

## v1.55.0 (2026-12-07) — Tableros editables y jerárquicos
- Pedido del dueño: «tiene bastantes inconsistencias; dame la posibilidad de editar nombre, posiciones, tableros… como lo tiene Home
  Assistant: jerárquicamente desde el empalme a los dispositivos que van reportando aguas abajo». Decisiones: se guarda en HA y se
  comparte; se sincroniza Energía de HA; el B42 de Terralta parte del tablero ACTUAL (foto); Marbella queda con el propuesto y el
  dueño lo ajusta; «mantener la vista de tablero que ya teníamos».
- Todo sale de un árbol (`Core/Tableros.swift`, `ArbolT`): Empalme → tableros → diferenciales → automáticos → equipos. Semilla en el
  manifiesto (`tablero.arbol`, `stacks/ha_dashboards/tablero_arbol.py`); lo editado vive en `frontend/system_data` «hogar_tableros».
  Valor de un nodo = su medidor (y «sin identificar» = medidor − lo medido debajo) o la suma de lo medido debajo (≈); los «grupos»
  (sumas Powercalc, consumo base) no suman: solo ordenan Energía de HA.
- `TableroVista`: pestañas **Tableros** (la vista de siempre, riel por riel, mismo orden) | **Jerarquía** (lista plegable con barra
  y W de cada nivel, diferenciales con los automáticos que protegen). Tocar cualquier módulo o fila abre `NodoHoja` (protección, uso
  del calibre, alimentado desde, lo de debajo, sensores).
- ✏️ (solo administrador) → `TableroEditor`: árbol completo con buscador; por nodo nombre, tipo, aguas arriba, orden, protección,
  número, ancho, riel y posición (◀ ▶ con el riel en chico), rieles del tablero, sensores W/kWh (sugiere el kWh), «Agregar a Energía
  de HA», notas; agregar dentro, borrar (lo de debajo sube), volver al diseño original. Guardar escribe en HA y (opcional) pone el
  `included_in_stat` de cada dispositivo de Energía de HA = el ancestro con kWh más cercano; agrega los nodos marcados. La primera
  vez respalda las preferencias en `system_data` «hogar_tableros_energia_previa».
- DEBUG: `HOGAR_DET=tablero-editar`, `tablero-jerarquia`, `tablero-nodo:<id>`; `HOGAR_ABAJO=1`.

## v1.54.0 (2026-12-06) — Empalme: historia, peaks y alerta de umbral
- Pedido del dueño: «no tengo una manera fácil de ver el empalme… al tocarlo un detalle con los peaks, filtro por minutos, hora,
  día, mes; y si pasamos de un umbral, en el inicio y como push». Propuesta aprobada (umbrales 80 %/2 min y 95 %/30 s, push en los dos).
- **`EmpalmeVista`** (tocar el Empalme en «Ruta de la energía», Terralta y Marbella; o la ficha del Inicio): en vivo W · A · V con la
  barra de capacidad y las marcas de los umbrales; Potencia | Corriente | Tensión × Min | Hora | Día | Mes | Año con ◀ ▶ (Min = historial
  por minuto, 30 días; el resto = estadísticas mín/prom/máx, banda + línea, la capacidad y el umbral alto en Corriente); fichas Peak
  hoy · mes · año (Mínima en Tensión) con su hora; tensión mín/máx del período; **Mayores peaks** con «¿quién?» (equipos medidos del
  manifiesto `energia2.equipos` en ese momento: 5 min si fue en los últimos 10 días, si no la hora); **Avisos** con − / + de los umbrales.
- **Ficha «Empalme alto / al límite»** en el Ahora mientras `input_select.empalme_nivel` ≠ Normal (ámbar / rojo, arriba de todo).
- HA: `stacks/ha_automations/empalme_alerta.py` (los dos sitios, categoría de avisos «Empalme al límite»); manifiesto `energia2.voltaje`,
  `alerta`, `equipos` (`hogar_app.energia_nativa`). DEBUG: `HOGAR_HOJA=empalme`, `HOGAR_FILTRO=min`, `HOGAR_DET=quien`, `HOGAR_ABAJO=1`.

## v1.49.1 (2026-12-05) — Sin ventanas fantasma al cambiar de sitio
- `cargarUbicPlano` vacía ubicaciones, giros, tamaños y ventanas editadas que el sitio no trae (antes las ventanas agregadas
  en Terralta —Sala de estar, Baño Antonia, Baño Visitas— se dibujaban flotando sobre el plano de Marbella).

## v1.49.0 (2026-12-05) — Casa en vivo (antes Ronda)
- Pedido del dueño: «no la quiero para qué falta para salir sino como un visualizador de estado»; propuesta «Casa en vivo»
  (artifact), opción A elegida + capas + línea de tiempo + reposo del iPad (`CasaEnVivo.swift`).
- Capas sobre el plano: **Ahora** (luces, clima, ducha, lavado), **Clima** (temperatura, escala fija 18–27 °C), **Aire**
  (humedad; CO₂ escrito solo ≥ 800 ppm), **Energía** (`plano.potencia` → `sensor.hogar_potencia_*`, ≥ 5 W; un sensor
  compartido cuenta una vez), **Presencia** (ahora / hace N min) y **Seguridad** (abiertas, alertas). Piezas técnicas fuera
  de Clima y Aire. Tres fichas por capa.
- Cabecera: «Todo en orden» o «N para mirar» (abiertas + alertas); el mismo chip en el plano del Inicio, pantalla completa y la
  ficha de Ahora («Casa en vivo», sube solo con alertas).
- **Últimas 24 h**: cinta por media hora (luces encendidas; puntos celestes = ducha), arrastrar repinta el plano como estaba
  (luces, A/C, duchas, ventanas); −1 h · Reproducir (24 h en ~16 s) · Ahora. **Lo que cambió** en la última hora (logbook).
- Sale la lista «Apagar» y el «Apagar todo» (queda en Modo casa › Antes de salir).
- Pared: **reposo «La casa»** por omisión (plano capa Ahora sin nombres + hora chica, se corre cada minuto); Ajustes › Pared ›
  En reposo: La casa | Reloj.

## v1.48.1 (2026-12-05) — Marbella: tarifa plana, la carga parte al enchufar
- Vista previa del VIARIS: «Parte al enchufar · Tarifa plana» (antes «22:00», el horario de Terralta). Con el cargador activo,
  `al_enchufar` del manifiesto oculta el botón «Horario» (no hay hora de todos los días; «Programar» sigue para ocasiones especiales).

## v1.48.0 (2026-12-05) — Wallbox de Marbella con la estructura de Terralta
- Auto › Wallbox en Marbella (VIARIS por conectar, `CargadorPrevioVista`): el mismo orden que `WallboxPanel` —estado con la ⓘ,
  fichas Potencia · Corriente · Sesión, filas Límite · Horario · OCPP, Máximo del cargador, Potencia 6 h y kWh por día— con «—»
  y gráficos vacíos hasta que el VIARIS hable OCPP con HA Marbella; título «Wallbox» como Terralta (antes una sola fila).
- Energía › **Wallbox** también en Marbella (antes solo Terralta): la misma `WallboxVista`, con «Sin cargas todavía» en Año y la
  vista previa en «Cargador en vivo».

## v1.47.2 (2026-12-05) — Subpiezas, tiras LED en su muro, lavado en lavanda
- Tiras LED de la casa = tramo del muro más cercano en coordenadas del plano (`tramoMuro`): giran con la casa y quedan
  pegadas a su muro (antes una cápsula con un ángulo aparte quedaba cruzada al girar). DEBUG `-planoGiro N`.
- La maqueta de una pieza es solo la pieza (`equiposPlano(conHijas: false)`): el Master ya no muestra baño y clóset; cada
  subpieza (baños del Master, de Antonia, de Visitas y del Home Office; clóset del Master) tiene la suya.
- Lavadora, secadora o lavavajillas en ciclo: piso lavanda (gana al calor del calefón en la Logia; la ducha manda en su baño).

## v1.47.1 (2026-12-05) — Repaso visual del plano simple
- Ancla de cada pieza = punto bien adentro del polígono (`Recinto.polo`): el nombre del Hall y los íconos del Master ya no
  caen sobre un muro ni lejos de la pieza. Un solo estilo: de lejos, los íconos bajo el nombre; acercado, dentro del botón.
- Botones de pieza: ninguno se esconde (antes el de la pieza chica desaparecía si chocaba: no se podía entrar al baño o la
  cocina); se corre hacia abajo.
- Tiras LED a lo largo de su muro también en la vista de la casa.
- Cada pieza muestra solo lo suyo: el Master no hereda la ducha de su baño. Walk-in closet = subpieza `walkin` del Master
  (hogar_sitios + plano.json), como el baño.
- Calor también con el agua caliente: `plano.calor` del manifiesto (señales de quema de caldera, su agua y calefón → Logia).

## v1.47.0 (2026-12-05) — Plano simple: luces + efectos de cada pieza
- Pedido del dueño («keep it simple: eliminemos los dispositivos, dejemos las luces y en efecto de color los equipos de calor,
  frío y purificación»; «duchas también»; «agrega las 5 categorías, mientras más sutil mejor»).
- Fuera del plano todos los equipos dibujados (TV, refri, Sonos…): se borraron `VolumenPlano`, `ModeloEquipo` y los estilos
  vidrio/símbolo; Ubicar queda para mover y fijar luces (sin girar ni tamaño). La lista de fichas bajo la maqueta sigue.
- Piso de la pieza = su clima (`Casa.efectosPlano`): frío azul (A/C enfriando), calor rojo (A/C en calor, termostato con
  calefacción, caldera o calefón quemando), purificación verde agua (purificador encendido), ducha celeste vapor
  (`binary_sensor.ducha_*`; gana en su baño). Sin clima, el ámbar de las luces como antes; una ventana abierta ya no tiñe el piso
  (se ve coral en su muro).
- Racimo de íconos chicos en el rincón del fondo de cada pieza (landing, pantalla completa y maqueta): clima, música (parlante
  sonando), TV, lavado (lavadora/secadora/lavavajillas en ciclo), presencia (sensor de la pieza) y alerta (detector de humo/CO/agua
  de su área o la puerta principal abierta > 2 min; además borde rojo de la pieza). DEBUG `-planoClimaDemo pieza:frio+musica,…`.

## v1.46.3 (2026-12-05) — Equipos fuera de su pieza, Ubicar a pantalla completa
- Un lugar guardado fuera de la pieza del equipo (arrastrado fuera de la casa o a la vecina) se ignora y vuelve al reparto
  automático (`RepartoPlano.dentro`): reaparece el Sonos de la terraza (guardado en [962, 1408]) y los del baño de Antonia que
  estaban en la sala. Al arrastrar en Ubicar el equipo ya no sale de su pieza.
- Ubicar abre la pieza a pantalla completa (Listo / ⋯ arriba), con zoom por pellizco o +/− y el fondo se arrastra para moverse.
  Tamaño del equipo con flechas (la lupa queda para el zoom).

## v1.46.2 (2026-12-05) — Plano en vivo al desplazarse, lo activo siempre, botón en todas las piezas
- Se revierte la «imagen congelada» de 1.46.0 (al desplazarse acercado se veía cortado y luego dibujaba): el plano vuelve a
  redibujarse cuadro a cuadro; la capa no tiene animaciones propias (`.transaction`), así no deja fantasmas.
- Lo encendido se ve a cualquier zoom: luces prendidas y equipos activos (refri, secadora, A/C, TV, servidor…); acercado se
  suman las luces apagadas.
- Un botón por pieza (también las sin nombre en el plano: baño del Master, etc.); tocar el piso acerca y centra esa pieza
  (si ya está acercado, no aleja).

## v1.46.1 (2026-12-05) — Corredera del comedor sin caja
- La corredera Living–Comedor (`binary_sensor.corredera_comedor`) ya no lleva caja/pin en la maqueta: es la puerta dibujada en
  su muro (abierta o cerrada), de madera también en la maqueta de la pieza.

## v1.46.0 (2026-12-05) — Zoom sin fantasmas, nombres como botón, tamaño y fijar en Ubicar
- Pantalla completa: durante un pellizco, arrastre o animación el plano se mueve como una sola imagen (plano, luces y nombres
  juntos: sin fantasmas ni cosas que quedan en otro lugar) y al soltar se redibuja nítido en el mismo sitio (`PlanoRender`
  Equatable a zoom de base + `scaleEffect`/`offset`). Arreglado el salto al soltar el arrastre con el pellizco en curso.
- Ningún toque cuenta durante un gesto ni 0,35 s después (ya no se prenden luces al hacer zoom).
- Acercado solo quedan las luces (tocar = prender/apagar, zona de toque 48×40) y el nombre de cada pieza como botón para
  abrirla, junto a su muro de adelante; tocar el piso acercado ya no abre nada (abría la pieza del lado). Sin equipos.
- Ubicar (maqueta de pieza): tocar un equipo lo selecciona; barra con Girar · − % + (50–200 %) · Fijar (candado: no se mueve,
  gira ni cambia de tamaño). El botón de girar la vista se esconde mientras se ubica. Se guarda en «hogar_plano» (`tam`, `fijo`).

## v1.45.0 (2026-12-05) — Equipos de vidrio y zoom natural
- Equipos de la maqueta en «vidrio» (el material de los muros, translúcidos con aristas claras; color y brillo en el piso solo
  encendidos; lámparas = pie fino + globo). Elegido por el dueño sobre «símbolo» (huella en el piso + ícono de HA);
  DEBUG `-planoEquipo vidrio|simbolo|0` (0 = modelos 1.43).
- Pantalla completa: el plano se redibuja a la escala del zoom (sin agrandar imagen); pellizco anclado bajo los dedos; los
  equipos y la luz de cada foco aparecen con el zoom en el mismo plano (ya no salta a la maqueta). Tocar una pieza de lejos la
  acerca; acercada, abre su ficha; tocar una luz o enchufe la alterna; doble toque acerca o vuelve.
- Corredera Living–Comedor dibujada en madera (dueño).

## v1.44.2 (2026-12-05) — Giro suave y sin cosas apiladas
- Giro animado y continuo (0,7–0,8 s) en la casa (`PlanoIso` Animatable) y en la maqueta de la pieza (`Girable`); antes saltaba 90°.
- Una luz del piso o una lámpara que cae casi sobre un equipo se corre hacia el centro de la pieza; las luces planas se dibujan
  antes que los volúmenes; las tiras LED van a lo largo de su muro (antes a −28° fijo, cruzaban la TV).
- Plano Terralta: puerta del baño del Master en el muro hacia la TV (t26, `plano.json`).

## v1.44.1 (2026-12-05) — Zoom de la casa a la pieza
- Pantalla completa: tocar, doble toque o pellizcar hacia adentro sobre una pieza acerca el plano hasta ella y abre su maqueta
  en el mismo lugar (`PiezasPlanoKey` reporta el rectángulo de cada pieza); «Toda la casa» o pellizcar hacia afuera vuelve.
- Maqueta de pieza más alta en el iPad (640 pt). DEBUG `-planoCompleto <pieza>`.

## v1.44.0 (2026-12-05) — Plano: luces en el piso (A + C) y el plano como corazón del iPad
- Maqueta de pieza: muros cortados a ~1 m; las luces de techo como huella en el piso (anillo + halo con tope), sin conos ni
  focos flotando; tinte leve de la pieza. Lámparas de pie siguen en 3D. `-planoLuz A|B|C|AC|0` (DEBUG) o `plano.luz` en UserDefaults.
- Vista de la casa: muros a media altura; la luz se lee por pieza (tinte según cuántas luces hay, con tope) — `Casa.tintePlano`.
- iPad (pared): el plano arriba y grande (600 pt) antes de «Ahora».
- Pantalla completa (`PlanoCompleto`, botón ⤢ en «Casa», también en iPhone): pellizcar, arrastrar, doble toque para acercarse
  ahí o volver, girar 90° (`PlanoIso.giro`), tocar una pieza abre su maqueta; pendientes en cápsulas abajo. DEBUG `-planoCompleto`.

## v1.43.0 (2026-12-04) — Plano de Terralta corregido y equipos con modelo
- Dueño: «no interpretaste las plantas… las duchas aparecen como un cubo, termina lo que no terminaste de dibujar». `plano.json` corregido con el dueño (su norte = izquierda de la lámina; «oeste» = abajo): puerta principal abajo del palier con el hall abierto al Living (pilares), a la Cocina, la Sala de estar y el Comedor de diario; Master = antesala desde el hall (muro del baño al frente, **corredera del walk-in** a la derecha, dormitorio libre a la izquierda) y baño desde la antesala; ventana del baño en el muro oeste; Baño 5 abre al hall; Home Office desde la logia y Baño 4 hacia el Home Office.
- **Correderas de piso a techo** (`PlanoIso.correderaPiso`): la Living–Comedor (con sensor) es vidrio en dos hojas, cerrada cubriendo el vano y abierta apilada a un lado (antes: línea coral en el piso y el muro cortado); un vano `corredera` con `z` desde 0 (walk-in) se dibuja igual, de madera.
- **Modelos para todo lo que era cubo**: ducha (plato, mampara, regadera; agua y vapor en uso), espejo, encimera, horno, artefactos, lavavajillas, hub de alarma, NAS, servidor, UPS, rack de red, NVR, Roomba, impresora, Wallbox y cargador; el freezer (copo) como refri.
- DEBUG: `MANIFIESTO=manifest-prueba.json` (lo sube `hogar_app.py --prueba`) y `-planoFiltro todo|equipos|…`.

## v1.42.0 (2026-12-04) — Muros más altos y ventanas editables
- Dueño: «dame mayor altura en los muros y posibilidad de editar las ventanas para que reflejen la realidad; atrás de la lavadora hay un muro y una ventana alta». Muros ~1,7× más altos en la pieza (y 15 → 21 en la vista general); A/C, calefón y placas a una altura proporcional al muro.
- **Editar ventanas y puertas** (en «Ubicar», solo administrador): lápiz sobre cada una → tipo (corredera, abatible, puerta), altura (baja, normal, alta, piso a techo), muro, posición, ancho, nombre; borrar o «volver a como venía en el plano». «⋯ → Agregar ventana o puerta» en cualquier muro de la pieza (sin sensor: cerrada). Se guarda en HA (`hogar_plano` → `ventanas`, por `id` del plano), común a todos.
- `plano.json`: cada vano con `id` fijo y `z` opcional ([antepecho, dintel]); la ventana de la Logia de Terralta, alta.

## v1.41.0 (2026-12-04) — Girar la maqueta
- Dueño: «el calefón queda por fuera o rotado… salvo que pueda rotar el modelo para verlo». Los equipos vuelven a mirar siempre hacia el interior de su pieza (desde su muro real; antes se forzaba que miraran al observador y los del muro de adelante quedaban «por fuera»). Botón de giro (arriba a la derecha de la maqueta): rota la vista 90° alrededor de la pieza, con muros, ventanas, luces y equipos; lo que está en los muros de adelante pasa al fondo y se ve de frente. Ubicar y el toque para girar un equipo funcionan en cualquier vista. DEBUG: `-planoVista N`.

## v1.40.0 (2026-12-04) — Equipos con diseño y giro (lámina 6)
- Dueño: «los cubos y rectángulos patéticos, pensé que ibas a usar algo con más diseño» y «poder rotar los artefactos para que queden orientados a las paredes». Modelos de la lámina 6 (`ModeloEquipo`): TV con panel, pantalla y pie (brilla encendida), A/C split con aleta y luz (aire al andar), lavadora/secadora con panel, perilla y puerta de vidrio (agua verde / calor naranja), refri de dos puertas con manillas, calefón con visor (llama), parlante con rejilla (morado sonando), purificador cilíndrico con anillo de luz; termostato y extractor = placa con su disco.
- **Giro**: cada equipo mira hacia afuera del muro del fondo más cercano (de frente al observador); en «Ubicar», un toque sin arrastrar lo gira 90° al siguiente muro (de espaldas se ve su dorso). Se guarda en HA (`frontend/system_data` «hogar_plano» → `giro`, junto a `ubic`).
- Sin ubicación propia, los equipos fijos se reparten junto a los muros del fondo (antes podían quedar de espaldas).
- Lavadora/secadora cuentan como activas con su ciclo en palabras («Secando», «Lavando»).

## v1.39.0 (2026-12-04) — A/C: «Ventana abierta» a la vista
- Dueño: «en el widget no salía ventana abierta». HA tiene un estado nuevo del A/C, `ventana` (apagado en Smart porque hay una ventana abierta; en el Master cuentan la del dormitorio y la del baño). El widget lo muestra «Ventana · abierta» en turquesa y el detalle del A/C, su aviso. Antes salía «Apagado» igual que si se hubiera apagado a mano.

## v1.38.0 (2026-12-04) — Luces en el techo
- Dueño: «pensé que las luces iban a quedar en un techo tipo modelo 3D». Focos y tiras LED cuelgan del techo (a la altura de los muros); encendidos, un cono de luz baja hasta el piso (más ancho con más brillo); apagados, una línea punteada tenue marca dónde caen. Las lámparas de pie o de mesa siguen en el piso. Ubicar guarda el punto del piso bajo el foco.

## v1.37.0 (2026-12-04) — Equipos fijos como maqueta
- **Opción A «Volúmenes»** (elegida por el dueño): en la vista por pieza, lo que no se mueve deja de ser pin y se dibuja como volumen isométrico según su tipo (clase y ícono de HA): TV = pantalla parada (brilla encendida), A/C = equipo en lo alto del muro (con aire al andar), parlante = caja (morada sonando), purificador/deshumidificador = cilindro, lavadora/secadora/lavavajillas = cubo con su ojo (verde lavando), refri = caja alta, calefón/caldera = caja en el muro (llama al calentar), termostato/extractor = placa en el muro, lo demás = cubo. Tocar, mantener y Ubicar igual que antes.

## v1.36.0 (2026-12-04) — Ventanas, puertas y luces modeladas en el plano
Incluye la 1.35.0 (la subida a Apple falló por un timeout).
- **Todas las ventanas de los planos** (Terralta 13, Marbella 9; `plano.json` → `ventanas`) como vidrio en su muro, en la vista general (Ronda, Casa) y en la de cada pieza: celeste cerrada, coral abierta; corredera con parante al medio, abatible con la «V» de su bisagra. Sin sensor = cerrada. Ya no son pines.
- **Todas las puertas**: con sensor, hoja a todo el alto (madera cerrada, coral abierta, con manilla); sin sensor, vano abierto neutro (marco punteado). Las dudosas llevan `revisar` en `plano.json`.
- **Luces modeladas (opción B)**: según su ícono de HA, foco de techo (disco), lámpara (pie y pantalla) o tira LED (barra); encendida en ámbar con su luz en el piso, que crece con el brillo.
- DEBUG: argumento `-planoPieza <id>` abre esa pieza en el plano (capturas).

## v1.35.0 (2026-12-04) — Pared más liviana y auto sin foto
Propuestas del lienzo «iPad pared · propuestas», elegidas por el dueño:
- **Cabecera del iPad en una línea** (~64 pt en vez de ~140): hora y fecha · personas en cápsulas (la cara abre su presencia con el «hace N h») · afuera, adentro y la batería del iPad en cápsulas.
- **Energía en la columna derecha = la tarjeta «Ahora» horizontal** de la portada de Energía (~120 pt en vez del árbol de ~360): ahora entran la alarma completa y los Flujos sin desplazar. Tocarla abre el flujo completo.
- **Interior de los círculos del flujo claro en modo claro** (oscuro en modo oscuro), también en la portada de Energía.
- **Tarjeta del auto sin foto** (iPhone e iPad, modo claro y oscuro): la carga como anillo con el % adentro, los km grandes y el estado; la foto queda en el detalle del auto.

## v1.34.1 (2026-12-04) — Widgets para la familia
- Los widgets y la Live Activity leen cada sensor con `GET /api/states/<id>` en vez de `POST /api/template`, que HA reserva a los administradores: **los widgets de Antonia y Francisca quedaban sin datos** y HA anotaba «Login attempt failed» desde sus iPhone en cada actualización. Los cálculos de la plantilla (top 3 de consumos, piezas por humedad, gasto del deshumidificador) se hacen en el teléfono.
- Prueba de punta a punta solo en Debug: `HOGAR_PRUEBA_LECTOR=<refresh token de un usuario no administrador>` corre todas las lecturas del `Lector` y las escribe en la consola (`Hogar/Core/PruebaLector.swift`). Probado con «Pared»: todas con datos.

## v1.34.0 (2026-12-04) — Selector por tipo en la pieza
- Sobre la maqueta de cada pieza (todas, los dos sitios), cápsulas **Activo · Luces · Clima · Aberturas · Equipos · Todo** con su cuenta (solo los tipos que la pieza tiene): la maqueta y las fichas muestran solo ese tipo. Abre en **Activo** (lo encendido o abierto) si hay algo; si no, en Todo; al ubicar, Todo.
- La maqueta de la pieza sigue el modo claro (antes, oscura fija).

## v1.33.0 (2026-12-04) — La pieza en maqueta
- La vista de una pieza pasa a la **maqueta isométrica** de la general (propuesta A elegida): la pieza en grande con sus vecinas atenuadas y recortadas, muros con caras, la corredera abierta sin muro y marcada en coral; cada equipo es un **pin** parado en su lugar con su ícono de HA (ámbar encendido, coral abierto, brillo en el piso de las luces). Tocar = lo obvio, mantener = su tarjeta. Ubicar arrastra los pines sobre el piso (con grilla).
- Debajo, fichas en dos columnas agrupadas por lo que pasa: **Abierto** y **Luces y equipos** (teñidas como el resto de la app).

## v1.32.0 (2026-12-04) — Living y Comedor separados, íconos de HA y grilla al ubicar
- **Living y Comedor son piezas separadas** en los dos sitios (área «comedor» nueva en HA; en el plano, recintos propios). Terralta: la **corredera** entre las dos salas (`plano.puertas` con su sensor) dibuja el muro entero cerrada y hasta la mitad abierta, no cuenta como pendiente en Ronda y su botón va en ese tramo de muro. Marbella: sin muro entre las dos (tramo siempre abierto).
- Plano y pieza usan el **ícono de cada equipo en HA** (el elegido con «Cambiar ícono» o el de su clase), no ampolletas genéricas.
- Ubicar: **ajustar a grilla** (cápsula «Grilla» / «Libre», recordada), puntos de la grilla en el plano mientras se ubica.

## v1.31.0 (2026-12-04) — La casa en el plano en el inicio
- Bloque **«Casa (plano)»** en el Inicio del iPhone (bajo «Ahora», ordenable en Personalizar) y en la pared (columna principal, bajo «Ahora»): el plano con los pendientes de Ronda y su cuenta; el encabezado abre Ronda, una pieza abre su vista con los equipos (en la pared, en el panel lateral).
- El plano y la pieza siguen el modo claro/oscuro y se funden con su tarjeta (antes, fondo negro fijo).

## v1.30.0 (2026-12-04) — Ubicar los equipos en el plano
- En la pieza del plano, **Ubicar** (solo administrador): cada equipo con su nombre, se arrastra a su lugar y «Listo» lo guarda en HA (`frontend/system_data` «hogar_plano» → `ubic`), común a todos los teléfonos y al iPad; «…» → volver al reparto automático o descartar. Lo no ubicado sigue con el reparto automático. QA: `PlanoQA/testUbicarArrastra` (arrastra, guarda y se verifica en HA).

## v1.29.1 (2026-12-04) — Crash del iPad de la pared
- Abrir una pieza desde Ronda en la pared botaba la app (EXC_BREAKPOINT: `@Environment(Navegador.self)` sin valor en la vista empujada): el `Navegador` de las hojas de la pared va ahora fuera de su `NavigationStack` (Ronda, Ventanas, Música, Estación, Presencia, Avisos, Auto).

## v1.29.0 (2026-12-04) — Pieza en el plano
- Desde Ronda, tocar una pieza del plano (o el nombre de su tarjeta) la abre **en grande desde arriba** (`PiezaPlanoView`), con sus baños y walk-in y cada equipo como botón en su lugar: ventanas y puertas en los muros exteriores, luces hacia el centro, el resto junto a los muros (`RepartoPlano`; F2: ubicación propia en `plano.ubic`). Tocar = prender/apagar (luces, interruptores, extractor, música, purificador) o su tarjeta; mantener = su tarjeta. Abajo, la lista con los nombres limpios y «Tarjeta completa» de la pieza.
- Marbella con su planta (Edificio Icono A-106) y el clóset Datacenter en los dos sitios; los nombres del plano solo si caben; ventanas con nombre limpio («Ventana», «Ventana · Baño principal»).

## v1.28.0 (2026-12-04) — Ronda sobre el plano de la casa
- **Ronda** (ficha en «Ahora», sube de 21:00 a 02:00 si hay algo; también en la pared): el plano isométrico de Terralta (`PlanoIso`, planta as-built en `stacks/ha_dashboards/plano.json` → manifiesto `plano`) tiñe cada pieza con algo encendido (ámbar) o abierto (coral) y le pone su cuenta; abajo la lista por pieza con los nombres limpios del manifiesto (luz «Bar», ventana «Ventana», TV «The Frame»), «Apagar» por fila, por pieza y «Apagar todo» (luces, TV, música, interruptores; el A/C desde su fila; las ventanas solo se avisan). Tocar una pieza del plano filtra la lista.

## v1.27.2 (2026-12-04) — Flujo flotante y paneles del iPad que se cierran
- Tocar «Ahora» (Terralta) abre **Flujo como hoja flotante** (`FlujoHoja`, altura justa, X y arrastre), no una sección; en el iPad, tarjeta centrada; la tarjeta Energía de la pared abre lo mismo. Marbella sigue abriendo Respaldo.
- Flujo: la línea al Wallbox es continua (quieta sin cargar, cometas al cargar), en los dos sitios.
- iPad de la pared: el panel lateral derecho lleva **siempre** su barra con la X (antes solo con «Atrás») y se cierra deslizando la barra a la derecha.

## v1.27.1 (2026-12-04) — «Ahora»: Depto ← Empalme → Wallbox
- La tarjeta «Ahora» de Terralta muestra solo lo relevante: Depto, Empalme y Wallbox (la Bodega, ~28 W, queda en Flujo). La línea al Wallbox es continua (quieta sin cargar, con cometas al cargar); antes iba en arco punteado.

## v1.27.0 (2026-12-04) — Flujo corregido y en verde, íconos nuevos, Wallbox en lima, flujo en el iPad
- Flujo y «Ahora»: el auto cuelga del **empalme** (no de la bodega; en «Ahora» en arco sobre la Bodega), la Bodega es solo lo suyo; líneas de la red en **verde** en los dos sitios (ámbar solo en el corte de Marbella).
- Íconos de trazo nuevos (artifact «Íconos del flujo»): torre de celosía, edificio de departamentos, bodega con estantería y el **Wallbox** (opción B) en vez del auto; todos verdes. La batería del Q6 es el **borde** del nodo (opción B, sin anillo separado), igual el anillo del empalme.
- Sección Wallbox en **lima** #C6E443 (claro #8FB31A), antes violeta; también en el web (energia.py).
- iPad: Flujo con ancho tope (ya no se corta) y tarjeta **Energía** con el flujo en la columna derecha del inicio de la pared.
- Live Activity del Wallbox: barra verde gruesa con el % (marca del 80 % y hora a la que llega), también en la isla expandida.
- Infraestructura: Home Office menta #00C7BE, Bodega #1B7F3E (el verde pálido no se distinguía).

## v1.26.5 (2026-12-03) — Consumo en cada nodo de «Ahora», luces en vivo y dos arreglos
- «Ahora»: cada nodo con su cifra (Depto, Bodega, Casa, Apex; Auto = kW cargando o % de batería). El auto deja la foto (se veía chica) y va en trazo como los demás, con su anillo de batería.
- Consumos › Iluminación: tarjeta «Ahora» en vivo (W de las luces encendidas, n/total, barra y cápsulas por habitación); bombilla encendida en cada habitación y W por luz al abrirla. Manifiesto `luces_uso[].luces[].w`.
- Bug: Iluminación quedaba en gris (cargando) para siempre si la primera consulta volvía vacía → carga explícita con reintentos.
- Bug: las cápsulas de ciclos de Consumos (Ropa) y del cargador previo ensanchaban la hoja → saltan de línea (`Flujo`).

## v1.26.4 (2026-12-02) — «Ahora» fija arriba de las pestañas; medidor en el empalme
- La tarjeta «Ahora» va bajo el título Energía, arriba de las pestañas, en todas. El medidor del empalme es un anillo en su nodo (verde · amarillo · naranjo) con los kW bajo el nombre (propuesta 3); sin cápsula en la cabecera.

## v1.26.3 (2026-12-02) — Auditoría «sin texto suelto», toda la app
- ~40 textos: explicaciones a la ⓘ (InfoBoton/NotaInfo) en respaldo, uso, cargador, pared, iluminación, SIEM, Docker, clima, gestión, boletas; datos escritos como frase → cápsulas (Pildora/ChipDato nuevo): ciclos de consumo, identificado/sin medir, mín/máx de hoy, 7 días tado, Exos en reposo, entrada AC, tope, mantención, bloqueo por fuga. Se quedan los mensajes de diálogos de confirmación, el login y los estados vacíos.

## v1.26.2 (2026-12-02) — Menos texto en «Ahora»
- El «kW · A de capacidad» pasa a una cápsula-medidor (se llena con el uso, verde · amarillo · naranjo); la carga del Apex y del auto, anillos en sus nodos; el «A de 63/40» sale de los nombres (lo dibuja el anillo).

## v1.26.1 (2026-12-02) — Navegador de periodos en Uso de luces; Empalme igual en los dos sitios
- Uso de luces con ◀ periodo ▶ (meses, días y años anteriores), como el resto de Energía.
- Marbella: «Red» pasa a «Empalme» con anillo de A de 40; escala común verde < 50 % · amarillo < 80 % · naranjo (Idioma.colorEmpalme).

## v1.26.0 (2026-12-02) — Flujo en los dos sitios, «Ahora» y uso de luces
- Tarjeta **«Ahora»** arriba del Depto en los dos sitios (U1): flujo en una línea con la fuente al centro; Marbella abre Respaldo,
  Terralta abre **Flujo** (empalme con anillo de A usados, Depto, Bodega y el auto con su carga, animado al cargar).
- Flujo de Marbella reordenado: nodos iguales, textos en dos líneas que ninguna línea cruza, el Q6 con anillo de carga.
- Consumos › **Iluminación**: uso de luces por habitación (Día · Mes · Año): costo, kWh y horas de luz, columnas apiladas, detalle
  por luz. Horas desde el 2-dic-2026 (`ha_automations/luces_uso.py`); mientras no acumulan, gráfico en kWh.

## v1.25.1 (2026-12-02) — Flujo sin la foto del Apex
- El Apex en el flujo es un nodo redondo como los demás (ícono de batería + anillo de carga); la foto queda en Equipo.

## v1.25.0 (2026-12-02) — Respaldo con su pantalla (Flujo · Uso · Equipo)
- Energía vuelve a las mismas cinco pestañas en los dos sitios; en Marbella, tarjeta viva del respaldo arriba del Depto (ámbar en
  un corte) que abre **Respaldo**: Flujo, **Uso** (disponibilidad con barra de días, cortes, carga, salud; Mes · Año) y Equipo.
- Flujo: el Apex como ficha vertical (foto entera + barra de carga), ya no recortado por el círculo.

## v1.24.5 (2026-12-02) — Flujo en su pestaña, ícono Anillo
- Energía › **Flujo** (Marbella): ruta de la energía estilo Homey (propuesta A elegida): nodos con foto del Apex + B500K (anillo de
  carga) y del Q6, íconos de línea propios, tubos curvos y cometas en el sentido de la energía. Sale de Respaldo y del Depto.
- Ícono nuevo de la app: **Anillo** (propuesta 4; fuente en `diseno/icono-anillo.svg`).
- 1.24.4: humedad del Inicio en rojo si el deshumidificador falla; sección del VIARIS en vista previa (Auto › Cargador).
- QA: `mac.sh qa-rapido` (pantallas del cambio, dos sitios, ~2–3 min) y `publicar [rapido|completo]`.

## v1.24.3 (2026-12-02) — Texto del programa de carga del iPad
- La hoja del iPad de la pared describe el programa real de HA (banda 45–60 %, sin Punta, calibración mensual).

## v1.24.2 · build 2612021610 (2026-12-02) — Respaldo con foto y ruta animada, iPad de la pared
- Nota: el commit 876227b («1.22.0») incluye también los cambios 1.24.0–1.24.2 de Antigravity que estaban sin commitear (navegador
  de periodos de Energía, Consumos, pared, Casa); la versión real es 1.24.2 y este build sumó lo de abajo.
- Respaldo (Marbella): tarjeta del Apex 300 + B500K con su foto, carga, kWh y la marca del tope; **ruta animada** de la energía (red, Apex o generador → ATS → casa, y el auto en la bodega); también en Energía → Depto cuando el Apex esté conectado.
- Cuidar la batería: tope de carga (80 % por defecto, también con el generador), **«Carga máxima (100 %)»** y la **mantención** cada 90 días (100 % → 30 % → tope), con iniciar o cancelar.
- iPad de la pared: batería en el inicio, hoja completa del iPad (batería, carga, pantalla, entorno, equipo) y animaciones más livianas en el iPad Pro 2019.

## v1.21.0 (2026-11-29) — Wallbox local: límite según la casa, tiempo, conexión y fin de carga

## v1.18.0 (2026-11-28) — Respaldo con baterías (Marbella)
Energía suma la pestaña **Respaldo**: el Apex 300 + B500K con la batería por módulo, el flujo red → Apex → red del closet y
cuánto alcanza si se corta la luz. En un corte muestra **hasta cuándo alcanza** sobre la noche y el día y lo que el plan de
cargas cortó; con el generador, cuánto va a la casa y cuánto a la batería, y qué se puede usar. El detalle del Apex tiene la
salida AC, el modo de carga y el plan automático. En el Inicio, una cápsula avisa el corte con la batería y las horas que
quedan. Hasta que llegue el Apex es una vista previa con datos de ejemplo.

## v1.16.1 (2026-11-27) — Consigna con decimal en los widgets A/C
La cápsula «→ 21,5°» (y el umbral y el «equipo a …») muestran el decimal cuando lo hay; antes se redondeaba a entero.

## v1.16.0 (2026-11-27) — El widget avisa la pausa del escalonado
Si alguien cambia a mano el ventilador, la temperatura o el preset del Master, el escalonado se pausa 60 min: el chip
«Smart» pasa a **«⏸ 41:56»** en ámbar (cuenta sola hasta que vuelve), en el widget chico y en el mediano
(`resumen.aires[i][5]` = `input_datetime.clima_escalonado_pausa`). El motivo del Master en la app también lo dice.

## v1.15.0 (2026-11-27) — Widget mediano de los dos A/C
**«Aire acondicionado · casa»** (mediano): Master y Living lado a lado (temperatura, cápsula, barra y estado; tocar cada mitad
abre su detalle) y arriba **la única unidad exterior** (un compresor para los dos: W y «compresor»/«en reposo») con la
temperatura de afuera (`resumen.aire_unidad_w`). En los chicos la ficha de W pasa a decir «consumo» (es su parte de la unidad
exterior, no un compresor propio). Widget Energía: el rubro que más consume lleva su ícono (A/C, calefacción, cocina, frío…)
en vez del enchufe.

## v1.14.0 (2026-11-27) — Widgets de los A/C
Un widget pequeño por equipo (**A/C Living** y **A/C Master**, se elige al editarlo), pensado para el lugar de los autos:
ícono teñido por lo que hace (frío, wind free, ventilador, pausa, apagado) y chip **Smart/Manual**; la temperatura de la
pieza con la cápsula de hacia dónde va (**→ 21°** enfriando, **⚡23°** = umbral al que el programa lo prende si está
apagado); barra 18–28 °C dibujada (consigna azul, umbral naranja, tramo que falta); fichas de estado y W del compresor
(apagado: la temperatura de afuera). También en la pantalla bloqueada. Tocarlo abre su `ClimaDetalle` (`hogar://clima/…`).
Datos: `sensor.clima_ac_<k>_estado` + el climate (manifiesto `resumen.aires` / `exterior`).

## v1.13.4 (2026-11-27) — «En qué se fue» también en Depto
El gráfico apilado por rubro de Total pasa a una vista común (`EnQueSeFue`) y se suma a Energía › Depto, sobre
«Potencia del depto», **sin el auto ni lo de fuera** (la bodega: se descuenta del sin medir pero no se dibuja); su
total cuadra con la cifra del Depto. Total queda igual (con Auto).

## v1.13.3 (2026-11-26) — Mes contra el mismo mes del año anterior
En Mes, bajo «Mes anterior a la fecha», la fila «nov 2025 a la fecha» con su ▲/▼ (Depto, Total, Wallbox, Infra y
Consumos; `Lapso.mismoMesAnioAnterior`). Aparece solo si hay datos desde el inicio de ese mes (el Shelly del empalme
tiene historia completa desde oct-2025).

## v1.13.2 (2026-11-26) — Total compara con las boletas
Pedido del dueño («¿no habíamos cargado los datos de Enel?»): en Energía › Total, si HA no tiene el periodo anterior
completo (la luz tiene historia desde mediados de 2025), «Año anterior a la fecha» sale de las boletas (`HistoriaBoletas`,
luz = el empalme entero) con «· boletas», y el % compara boletas contra boletas. Depto sigue «sin historial completo»:
la boleta no separa el departamento.

## v1.13.1 (2026-11-26) — Cielo «horizonte»
La 1.13.0 le pareció «muy infantil» al dueño (luna de dibujo, estrellas con halo). Entre dos estilos sobrios eligió
**horizonte**: sin astros, el color del cielo según la elevación del sol (`sun.sun`): noche azul profundo, crepúsculo
azul → malva → naranjo (−6…6°), día celeste; estrellas diminutas sin halo, nubes como bruma, lluvia fina.
Depuración: `ELEV=<grados> CIELO=<condición> NOCHE=0|1 ./mac.sh simulador`.

## v1.13.0 (2026-11-26) — Cielo de la cabecera rehecho
Pedido del dueño («esto es horrible — quiero uno que haga blend pero que sea hermoso»): `FondoCielo` con velo de color
del cielo que se funde con el fondo (noche índigo, día azul, nublado pizarra, lluvia acero), luna creciente con halo y
estrellas que titilan (+ estrella fugaz cada 25 s), sol con bloom y rayos lentos, nubes con volumen en dos capas, lluvia.
La temperatura sigue suelta a la derecha (decisión del dueño). Depuración: `CIELO=<condición> NOCHE=0|1 ./mac.sh simulador`.

## v1.12.1 (2026-11-26) — Widgets sin texto suelto
Ronda 2 aprobada (lienzo, tablero «Ronda 2»): todo dato secundario en una ficha (`FichaWidget`): Energía con Hoy · Mes ·
lo que más consume, el pico en una cápsula sobre su punto, «ahora» como punto final, sin horas ni leyendas, y la franja
del Always On con borde punteado; Humedad con la cifra y la pieza en una ficha teñida y el deshumidificador en su ficha
(gasto del mes + estado o ciclos/litros de hoy); sin hora a la vista (reloj naranjo si es vieja). Arreglo: la copia del
resumen sin `base` ya no sirve (el widget 1.12.0 guardó el manifiesto viejo por 24 h).

## v1.12.0 (2026-11-26) — Widgets con el lenguaje de la app
Propuestas aprobadas por el dueño (lienzo «Widgets Hogar · propuestas»): **Energía** = curva con área (como Clima) y el
Always On (`sensor.consumo_base_<sitio>_noche`) como franja gris al pie, sin texto; fichas con el color del rubro.
**Humedad** = pistas con la escala completa (verde → ámbar en el techo → rojo en 75) y la marca del techo; el estado del
deshumidificador solo si trabaja o pide algo; «Hoy N ciclos · L» y el gasto del mes. **Auto** = ficha teñida: ícono de lo
que se mide, barra con la marca de la alerta (Q6 40 %, Edge 20 %), fichas km y estado. Vistas en `Compartido/WidgetsVistas.swift`;
galería de depuración `WIDGETS=1|autos APARIENCIA=dark ./mac.sh simulador`. Manifiesto: `resumen.base`, `deshum_ciclos`,
`deshum_litros` y el color en `consumos` (caché `resumen8`).

## v1.11.1 (2026-11-26) — Energía más rápida
- Las sumas de Energía (`suma`, `vol`, `aguaM3`, `deptoClp`, la luz de `reparto`, `porDia`) usan series acumuladas por equipo en caché (`Acumulado`, búsqueda binaria) en vez de recorrer los ~2.100 días+horas de cada equipo en cada llamada; el orden de las categorías calcula un valor por categoría; la historia por boletas se arma una vez al día (`ConsumosDatos.boletas`). Mismas cifras (verificado en el simulador y QA).

## v1.11.0 (2026-11-26) — Año por boletas
- **Energía → Consumos → Año** abre con «2026 vs 2025 · boletas»: lo pagado a la fecha en luz, gas y agua (cada boleta repartida por días entre sus lecturas) contra el año anterior a la misma fecha, por servicio (con kWh / m³) y por mes (barras de los dos años; Total · Luz · Gas · Agua). Después de la última boleta, la luz medida y el gas y el agua al ritmo de su última boleta. Las boletas viajan en el manifiesto (`consumos.boletas`, de `ha_dashboards/boletas.json`).

## v1.10.0 (2026-11-26) — Artefactos de la cocina
- La ficha «Artefactos» de la Cocina (hervidor, tostador, airfryer y microondas, reconocidos en el medidor) abre Consumos → Cocina completo, con la potencia en vivo del grupo arriba y el detalle por equipo. Una categoría puede declarar qué ficha la abre (`abre`).

## v1.9.2 (2026-11-26) — Totales del año corregidos
- El Año de Energía (Depto, Total, Consumos) podía salir casi al doble: si la pestaña Energía y la de Consumos cargaban los datos a la vez —o se tiraba para actualizar mientras cargaba— los días de enero del año pasado al mes anterior se sumaban dos veces. Ahora solo escribe la última carga. Los datos de Home Assistant estaban bien.

## v1.9.1
- **Cuentas del ciclo pasan a Consumos** (al final, después de «Sin medir»): traen gas y agua, y la de luz es la del empalme completo, así que no van en el Depto. Filas más cortas: el servicio, lo que va del ciclo, cuándo cierra y la diferencia con la boleta anterior («≈ anterior» si es menos de 1 %).

## v1.9.0 (2026-11-25) — «Sin medir» por dentro
- Energía → Depto → Sin medir muestra qué hay adentro: piso permanente, ráfagas (hervidor, microondas…) y uso difuso, con su perfil por hora.
- «Qué medir primero»: lo que más pesa en $/mes y con qué medidor se cierra.
- Pistas: lo que sube el consumo sin medir cuando algo está activo, con su confianza.
- «Tu base, contra el medidor»: cada estimación de Powercalc comparada con lo que ve el medidor (o con una prueba directa), y las que se corrigieron.

## v1.8.1 (2026-11-25) — Energía en orden natural
- Las pestañas de Energía van en orden natural: Depto, Wallbox, Total, Consumos (Infra al final).
- El selector Día · Mes · Año es más compacto y queda centrado bajo las pestañas.

## v1.8.0 (2026-11-25) — Día · Mes · Año en toda Energía
- **Selector Día · Mes · Año** bajo las pestañas de Energía, el mismo para las cinco (se recuerda).
- Cada pestaña abre con la cifra del periodo, la comparación con el anterior a la misma altura (ayer a esta hora, mes
  anterior a la fecha, año anterior a la fecha), las columnas del periodo y su proyección: **cierre del día, fin de mes y
  fin de año** (Wallbox ya tiene su proyección anual).
- Wallbox en Año: mes a mes; Total: «En qué se fue» sigue al periodo; Depto: el gasto del periodo con los W de ahora al lado.
- Sin historial completo del periodo anterior no se compara (en vez de un % engañoso); fin de año «≈» cuando se proyecta al
  ritmo de 30 días por falta de historia.

## v1.7.2 (2026-11-25) — Wallbox con intención
- **Wallbox** en un violeta con más carácter y degradados; cada carga muestra su **perfil hora a hora** (cuánto duró y a
  qué potencia) en vez de una barra plana.
- Potencia y kWh por día del cargador con el estilo aprobado (encabezado teñido, total en cápsula, grilla tenue).
- Títulos de grupo de Energía con el ícono en su círculo teñido.

## v1.7.1 (2026-11-25) — Gráficos con el mismo estilo
- Gráficos de Energía, Homelab, Habitaciones y Wallbox con el estilo aprobado: línea gruesa con área degradada,
  barras redondeadas, eje a la derecha con grilla tenue y encabezado con ícono teñido (el total en una cápsula).

## v1.7.0 (2026-11-25) — Un mismo lenguaje en toda la app
- **Toda la app con el diseño de Clima y Auto:** las fichas de dato van teñidas con su color (Inicio, Energía, Clima,
  Homelab, Seguridad, Wallbox, Dispositivos, Docker) y los encabezados de sección llevan el ícono en un círculo teñido.
  El color depende del tema y es el mismo en todas partes: energía ámbar, temperatura naranjo, agua turquesa, salud
  verde, seguridad rojo, servidores índigo.
- Cifra de apertura más grande con su ícono; barras más gruesas con riel teñido (CPU, RAM, temperaturas).
- Filas con círculos teñidos en Movimiento, Baterías (verde, ámbar o rojo), Docker, Más y Gestión; la música tiñe de
  morado lo que está sonando; las categorías de Dispositivos van teñidas (rojo si tienen problemas).

## v1.6.0 (2026-11-25) — Auto rediseñado
- **Sección Auto completa con el lenguaje de Clima:** cabecera con estado y ubicación, cifra grande de batería o
  bencina con la autonomía al lado y una barra con la marca de la alerta.
- Fichas del mismo tamaño y teñidas, el gráfico de consumo aprobado dentro de la tarjeta, y el gráfico de nivel y el
  mapa de recorridos con el mismo estilo.

## v1.5.5 (2026-11-24) — Consumo con el diseño de Clima
- **Consumo** (Q6 y Edge) rediseñado con el lenguaje del panel de Clima: tarjeta con ícono y estado («Mejor que tu
  promedio», «En tu promedio», «Sobre tu promedio»), cifra de los últimos 200 km con tu promedio al lado, barra de rango
  verde → naranjo, tendencia en color y cada viaje coloreado según cómo le fue.
- Fichas de viaje todas del mismo tamaño y teñidas; abajo, viajes, km recorridos y el mejor viaje.

## v1.5.4 (2026-11-24) — Consumo por viaje y reserva del Edge
- **Un solo gráfico de consumo** (en «Consumo del viaje» y en «Consumo de larga duración»): cada viaje es un punto (más
  grande y más marcado = más km) y la línea es el consumo de los últimos 150 km; toca un punto para ver el viaje.
  Reemplaza las barras de colores y la nube de la tendencia.
- **«Bencina en reserva»** del Edge salta con la misma autonomía con que el auto prende su luz de reserva (~80 km), no con
  un porcentaje; se apaga al cargar (sobre 130 km).

## v1.5.3 (2026-11-24) — Viajes del Edge
- El **Ford Edge** ya guarda sus viajes (km/L, verde = mejor que el promedio) en «Consumo del viaje», como el Q6. Se cargaron
  la ida y la vuelta del 24-nov.
- Un viaje aparece en la lista cuando el auto lleva 10 min estacionado (antes, recién al empezar el siguiente).

## v1.5.2 (2026-11-24) — Sin Plantas
- Se retiró la sección **Plantas** (vista, ficha del Inicio, riegos, botones en los avisos y categoría en Dispositivos): sus
  sensores vivían en los Homey, que quedaron apagados.

## v1.5.1 (2026-11-24) — Docker: versión fija
- Los contenedores que Watchtower no actualiza a propósito (versión fija) llevan un **punto gris**: no cuentan como pendientes
  ni ofrecen «Actualizar».

## v1.5.0 (2026-11-24) — Gestión de Docker
- Homelab → **Contenedores** abre la gestión de Docker: en marcha, CPU y RAM, filtro, contenedores por stack y un punto por
  imagen (**verde al día · ámbar con actualización**).
- Al tocar uno: datos, **Reiniciar · Detener/Iniciar · Actualizar** (administrador, con confirmación) y las últimas líneas del
  log. Los gráficos de antes siguen al final.

## v1.4.1 (2026-11-24) — QA de Clima (pedido del dueño: «¿hiciste un QA funcional y visual?»)
- Tocar la tarjeta entera de un A/C o termostato abre su panel (antes solo el ícono); las filas del gas de la caldera (Marbella)
  abrían con `nav?.entidad` sin navegador en Clima: no hacían nada.
- Clima › «Detalle» (reemplaza «Uso»/«Deshum.»): selector A/C Living · A/C Master · Calefacción (+ Deshumidificador) con el panel
  completo; Smart/Manual de los dos A/C.
- Panel con la estructura del deshumidificador: modo arriba, una tarjeta principal (estado, motivo, temperatura, barra, potencia,
  fichas, costos), color del equipo también en reposo, franjas moradas y área tenue en «¿Cumple?». «Living Living» y «Hall (manda…)».
- QA funcional: target `HogarUITests` (XCUITest) + `./mac.sh qa [sitio] [Clase/test]`: toca como una persona y deja capturas en `qa/`.

## v1.4.0 (2026-11-24) — Clima 10/10
- `ClimaDetalle` (Vistas/ClimaDetalle.swift): un panel por equipo de clima (manifiesto `clima.equipos`), al nivel del deshumidificador:
  aviso con su arreglo (unidad exterior apagada, pausa por ventana, sin señal), estado con verbo y motivo de HA
  (`sensor.clima_ac_<x>_estado`, `sensor.calefaccion_<sitio>_estado`), temperatura que decide con barra consigna/umbral, Smart/Manual
  (A/C Living y Master), control y ajustes, potencia en vivo (unidad exterior / llama de la caldera), fichas de hoy → `EquipoDetalle`
  hora/día/mes/año, Mes · Fin de mes · Fin de año (estacional con el año pasado), «¿Cumple?» (pieza vs consigna con franjas de
  encendido y exterior) y aprendizaje (modelo térmico / uso típico).
- Se abre tocando el A/C o un termostato en cualquier parte (`DetalleInteligente`) y desde el ícono con chevron de las filas de Clima.
- Calefacción: un equipo por casa (la caldera) con selector de circuito; Marbella con «Calefacción · casa» (programa / apagar todas).

## v1.3.0 (2026-11-24) — Llegada programada
- **«Abrir para llegar a las…»** en la hoja de la casa (casa cerrada, solo administrador): calefacción con lo que tarda la casa en calentar, A/C 30 min antes (Terralta), alarma desarmada 5 min antes si vienes en camino; la píldora dice «Llega 16:30»; «Cancelar llegada»
- **Anillos de 80 y 25 km** en la geocerca (solo Ignacio): al entrar, hora de llegada por Apple Maps → HA pregunta «¿Abro la casa?» o adelanta la llegada
- **Calefacción**: «Calentar la casa: X» con los calentamientos medidos (Clima) y, en cada termostato, calentamientos medidos, último y cuánto tarda en subir 3 °C

## v1.2.5 (2026-11-24) — Infra: año proyectado
- **Energía › Infra**: la tercera cifra pasa de «12 meses» (suma real, que con medidores desde may-2026 daba solo ~7 meses) a **«Año proyectado»** = ritmo de los últimos 30 días × 365/30, como Consumos y la Energía+ web; con 12 meses de historia pasa a lo real de 365 días. Un cambio de consumo se nota en días, no en un año
- **Promedio/mes por parte**, como el web: solo meses cerrados en que cada medidor midió el mes entero (sin su primer mes parcial)

## v1.2.4 (2026-11-23) — Puertas y ventanas en pausa
- **Detalle de cada puerta o ventana** (`AperturaDetalle`): estado y desde cuándo, **pausa** (interruptor bypass de Ajax: no dispara la alarma, no cuenta como abierta ni avisa con la casa cerrada) y aperturas de 7 días. Lo abren Seguridad, las piezas, «Abiertas» del Inicio (ahora tocables), la hoja de la casa y `nav.entidad` de cualquier sensor de apertura
- **Cerrar la casa con algo abierto avisa antes** («Cerrar la casa igual» / «Revisar»), con cada puerta/ventana tocable; las que están en pausa van aparte
- Casa cerrada: cada desvío del vigilante abre lo suyo (puertas/ventanas, luces, alarma, agua)
- Contadores sin las aperturas en pausa (ficha del Inicio, `sensor.hogar_ventanas_abiertas`, vigilante)

## v1.2.3 (2026-11-22) — El total del mes, a la vista
- **Consumos**: «Total del mes» (antes «Este mes · depto») = electricidad + **auto** + gas + agua, con lo que incluye escrito junto
  a la cifra. El auto entra como un trozo más de la dona (lavanda; en el mes pesa ~15 %, no la deforma), dentro de Electricidad
  en «Por servicio» y como fila propia (→ Wallbox); se fue la línea «Además, el auto»
- **Total**: arriba la tarjeta **«Total del mes · empalme»** con Departamento + Bodega + Auto = Total ($ y %, cada línea abre su
  detalle) y Hoy · Promedio/día · Fin de mes; debajo «Empalme · ahora» (potencia y uso de los 63 A). Bodega = sus equipos fuera
  del medidor del depto; Departamento = electricidad del mes sin el auto − bodega

## v1.2.2 (2026-11-22) — Botones con aire, Energía tocable, «Electricidad»
- **Botones con más margen en toda la app** (pedido del dueño: «se ven apretados»): `.botonVidrio()` usa el estilo propio
  `EstiloVidrio` (cápsula de vidrio interactivo, 18×10 pt en tamaño normal, respeta `.controlSize` y el rol destructivo) en vez
  de `.glass`/`.glassProminent`; las pestañas `SelectorVidrio` y las cápsulas/chips con más relleno. Arregla además una recursión
  infinita del respaldo iOS < 26 de la 1.2.0
- **Energía: todo abre un detalle** (regla del drill-down): la cifra grande de Depto (potencia del depto), Total (empalme), Wallbox
  (todas las cargas) e Infra (su rubro); las `MiniCifra` (Hoy → kWh de hoy, Electricidad · mes → Consumos, Standby, Auto · mes →
  Wallbox); cada rama del empalme (su medidor; el auto → panel del Wallbox); cada parte de Infra (su equipo de Consumos); cada carga
  del auto (`SesionCargaHoja`: kWh por hora, duración, precio) y «Todas las cargas»; «Sin medir» (`SinMedirHoja`: $ del mes, día a
  día, W ahora y los equipos aún sin medidor). En la dona, los trozos sin rubro también abren (Sin medir, Gas, Agua → Duchas,
  Electricidad → Depto)
- **Total**: la barra de ramas ocupa el % de uso del empalme (A ÷ 63 A) sobre un riel vacío, no el ancho entero
- **«Electricidad», no «luz»** cuando se habla de energía (Consumos, Depto, cuentas, duchas; en HA: fichas, cuentas y
  `sensor.hogar_luz_mes` = «Hogar electricidad mes»). Quedan «luz» para iluminación/lux y «corte de luz» en los avisos de la UPS
- **Wallbox en lavanda `#A39BD1`** (el rosado `#FF2D92` «quema la vista»): app (`Idioma.auto`) y `energia.C["wallbox"]`

## v1.2.1 (2026-11-22) — Energía: los datos del sitio que se está viendo
- La 1.2.0 cargaba los datos de Consumos una sola vez para las cinco pestañas y **no los volvía a cargar al cambiar de
  casa**: en Terralta se veían la luz y los equipos de Marbella ($33.736, 66 % sin medir, sin Infraestructura). Ahora
  `ConsumosDatos` recuerda su sitio y se recarga al cambiarlo (y descarta una carga que termina después del cambio)

## v1.2.0 (2026-11-22) — Toda Energía en el idioma de Consumos; vidrio en toda la app
- **Depto, Total, Wallbox e Infra nativas** (`EnergiaNativa.swift`), con la forma de Consumos: cifra grande (`Heroe`) +
  barra de partes en los colores de los rubros + tres `MiniCifra` + filas `FilaDato` (círculo de color, cifra, %, barra).
  Depto = ahora por rubro (W) + tarifa + cuentas del ciclo + potencia; Total = empalme, uso de 63 A, ramas e historial $
  apilado por rubro + Sin medir + Auto (Hoy / 30 días); Wallbox = auto del mes, últimas cargas, control y cargador en vivo;
  Infra = mes, promedio, 12 meses, partes y costo por mes. Datos: los mismos `ConsumosDatos` (una carga) y `energia2` del
  manifiesto (`hogar_app.energia_nativa`)
- **Vidrio en toda la app**: los 34 selectores segmentados → `SelectorVidrio` (genérico) y los botones `bordered` /
  `borderedProminent` → `.botonVidrio()` (`.glass` / `.glassProminent`). Quedan con el control del sistema los dos de íconos
  de modos de clima

## v1.1.0 (2026-11-22) — Energía en un idioma
- **Consumos abre con la dona del mes** («Por uso» por rubro con «Sin medir» incluido · «Por servicio» Luz · Gas · Agua). El
  total = luz del medidor sin el auto (`energia:costo_casa`, el mismo «Luz · este mes» del Depto) + gas + agua; el auto va
  en una línea aparte («Además, el auto: $…»). Tocar un trozo o la leyenda abre el rubro
- **Fila de cada rubro**: $ del mes y % del total, barra de su peso, gasto por día de 30 días en su color y $/día · W ahora;
  las proyecciones quedan en el detalle. Fila «Sin medir» al final (ⓘ)
- **Un color por rubro en toda la app** (colores de `consumos.json`: Consumos, Total, la Distribución y los detalles);
  Infraestructura verde. Total apila los mismos rubros de Consumos + «Sin medir» (sin «Red UniFi / Home Office / Consumo base»)
- **Arreglos**: las flechas contra el mes anterior comparaban 22 días con 5 (la app cargaba 35 días; ahora desde el inicio
  del mes anterior); «Fin de año» → «12 meses» (era el ritmo de 30 días × 12); Infra «Ahora 0 W» (las fichas con JS ahora
  suscriben los sensores que leen)
- **Pestañas con efecto vidrio** (`SelectorVidrio`): Energía, las vistas con pestañas y la dona
- «Depto» en los dos sitios (Marbella decía «Casa»); «Depto 398 W · 95 % identificado» en la Distribución

## v1.0.24 (2026-11-22) — Casa de Apple sin habitaciones repetidas
- «Ordenar Casa de Apple» junta las habitaciones equivalentes (`alias` de casa.json: nombre corto de la pieza, área de HA; p. ej.
  «Antonia» y «Dormitorio Antonia», «Comedor» en «Living y comedor»): renombra la que ya existe al nombre de Hogar, mueve allí
  todo lo de las otras (también lo que no viene de HA) y borra las vacías. Nombres comparados sin mayúsculas ni tildes

## v1.0.23 (2026-11-22) — Donas completas
- Dona de `hogar-fichas` (consumo por habitación, por pieza, luces…): lo que el total tiene y los medidores no se llama **«Sin medir»**
  y va ordenado con el resto (antes «Sin asignar» se agregaba al final y el límite de 8 filas lo dejaba fuera: un gris enorme sin
  nombre). Dona grande arriba y la lista completa debajo, cada fila con su barra de % (antes usaba media página)

## v1.0.22 (2026-11-22) — «Ordenar Casa de Apple» por número de serie
- Cada accesorio del puente Matter trae como número de serie su entity_id (cortado a 32): `casa.json` lleva `serie` y la app lo busca
  por ahí (`CasaApple.serie`), así funciona aunque ya se haya renombrado o Casa le haya puesto « 2» por un nombre repetido.
  Respaldo: el nombre sin ese sufijo. La tabla cubre todo el puente (flujos en «Flujos», el resto por su área de HA): Marbella 54/54,
  Terralta 74/74. La casa de Marbella en Casa se llama «Bahía Bonita»

## v1.0.21 (2026-11-22) — Calefacción con tado X por la nube (Marbella)
- Manifiesto `tado` (ha_dashboards/hogar_app.py `tado()`): por termostato Matter, su pieza en la integración `tado_x` (válvula %,
  calentando, tiempo calentando hoy, próximo cambio del programa, control manual, pila y conexión del cabezal) y el gas repartido
- Detalle de cada termostato: tarjeta **«Calefacción de la pieza»** (`TadoPiezaTarjeta`): apertura de la válvula grande con su barra,
  llama y kW de gas de la pieza, calentando hoy · gas hoy (kWh) · costo hoy, gráfico Hoy (apertura + gas) | Semana (kWh por día),
  ventana abierta según tado, pila baja / sin conexión, «Ajuste manual hasta…» con **Volver al programa** o el próximo cambio.
  El Termostato X (manda a la caldera) muestra **Caldera**: quemando / bomba sin llama / reposo, llama hoy, gas y costo del día
- Clima › Equipos: **resumen de gas de la calefacción** (`GasCalefaccionResumen`): la caldera y cada pieza con su válvula y kWh de hoy
  (tocar = detalle); los termostatos ya no se repiten por pieza (uno por equipo, con su nombre)
- «Calentando» sale de tado (válvula / `hvac_action`) en piezas, Clima y fichas; la ficha de calefacción dice «Calentando · válvula
  45 % · gas 9,7 kW». Cambiar la temperatura usa el termostato de la nube (respeta la duración del manual de tado; por Matter quedaba sin fin)

## v1.0.20 (2026-11-22) — Volumen de ventiladores
- Detalle de un `fan` con `set_percentage` (bit 1 de `supported_features`): barra de 0–100 % con el paso de `percentage_step`
  (`PorcentajeVentilador`, Detalle.swift). En el SNOOZ del Master de Marbella se llama «Volumen» (su porcentaje es el ruido)

## v1.0.19 (2026-11-21) — Segunda pasada de textos a la ⓘ
- La revisión de la 1.0.14 solo miró textos literales: faltaban los que vienen de variables. Descripción de los programas del
  deshumidificador (ⓘ junto a «Programa»), leyenda del gráfico de tendencia, cargas sin registrar, mantenimiento, riegos y orden
  del auto → ⓘ. Quedan a la vista solo estados y avisos accionables (bloqueo por fuga) y los mensajes de confirmación

## v1.0.18 (2026-11-21)
- Hoja de la casa cerrada con «Ahora»: los mismos desvíos de la ficha del Inicio (o «Todo en orden»); «Cerrando la casa…» los
  primeros 3 min (atributo `cerrando` de sensor.casa_vigilante: el piso se mide a los 2 min y Netatmo tarda en confirmar)

## v1.0.17 (2026-11-21) — Casa: Habitada | Cerrada
- Píldora bajo el nombre de la casa (Inicio) → hoja con lo que hará cerrar/abrir (manifiesto `casa_modo.pasos_*`), avisos «antes de
  salir» (ventanas abiertas, luces) y el botón Cerrar/Abrir la casa (`script.casa_cerrar`/`casa_abrir`, ha_automations/casa_modo.py)
- Con la casa cerrada, ficha del vigilante arriba del Inicio: «todo en orden» o los desvíos de `sensor.casa_vigilante`

## v1.0.16 (2026-11-21)
- Humedad del inicio en dos filas: «Humedad · [estado] · $ mes ›» arriba y la cifra (pieza · programa) con la banda abajo;
  sin cápsulas de piezas ni «parte en 68 %» (pedido del dueño: más compacto)

## v1.0.15 (2026-11-21)
- Humedad del inicio: vuelve la banda apaga–parte y el alto de antes (el gráfico de barras de la 1.0.14 agrandaba la tarjeta);
  cada cápsula de pieza se rellena según su humedad contra la banda, con el color del semáforo (propuesta A del dueño)

## v1.0.14 (2026-11-21) — Menos texto, más gráfico
- **Auditoría de textos (toda la app):** ~30 explicaciones y notas al pie (Ajustes, Gestión, Cargas, Consumos, Plantas,
  Deshumidificador, Seguridad, Pared, Diseño, Dispositivos…) pasan a `NotaInfo` («Más información ⓘ», globo); la nota de cada
  equipo sin medir en Consumos va en su ⓘ; la tarjeta del gas solo con la cifra del ciclo
- **Consumos · Este mes:** sin la línea de cantidades; barra apilada Agua · Electricidad · Gas y una cápsula por tipo (cantidad y $)
- **Humedad del inicio:** gráfico de barras por pieza (revertido en la 1.0.15)
- «% de la casa» (antes «del casa»)

## v1.0.13 (2026-11-21) — Textos detrás de la ⓘ (system-wide)
- Notas explicativas fijas y largas de los pop-ups (> 100 caracteres, sin plantilla; `info: true` de hogar_app_vistas) se dibujan
  como «Cómo funciona ⓘ» con el texto en un globo, como las fórmulas de Consumos
- Selectores (`hogar-deslizador`) con `info`: ⓘ junto al título (modo Familia | Visitas del dormitorio de visitas)

## v1.0.12 (2026-11-21) — Dispositivos por retirar
- Dispositivos: «¿Retirar N sin señal hace más de una semana?» (sensor.hogar_retirar de huerfanos.py, integraciones locales)
  → lista con Retirar (confirma; borra entidades y dispositivo del registro de HA, deja «🛠» en la Actividad)
- «Apagar todas» respeta el modo de la pieza de visitas por valor (`luces_aparte.valor`: input_select «Visitas»)

## v1.0.11 (2026-11-21)
- Sin la ficha del deshumidificador en «Ahora» cuando la banda de humedad está visible (vuelve si se oculta la banda)

## v1.0.10 (2026-11-21) — Aire esta noche (CO₂)
- Bloque **«Aire esta noche»** del inicio (tras la humedad): por dormitorio el CO₂ de ahora → proyectado a las 07 h (sensor.co2_noche,
  +45 ppm/h de sueño con la ventana cerrada), ventana abierta/cerrada y la frase «Abre la ventana de Antonia antes de dormir»
- **Chequeo antes de apagar** (21–05 h): «Apagar todas» y los flujos de `co2_chequeo` (Apagar todo / comunes) preguntan
  «¿Ventilar antes de dormir?» si algún dormitorio va a amanecer sobre 1.000 ppm con la ventana cerrada

## v1.0.9 (2026-11-21) — Dormitorio de visitas
- «Apagar todas» (Inicio y Luces) no toca las luces de `luces_aparte` del manifiesto mientras su modo esté on: el dormitorio de
  visitas de Marbella con `input_boolean.visitas_en_casa` (el interruptor «Visitas en casa» está en la pieza Visitas)

## v1.0.8 (2026-11-21) — Humedad en el inicio, Actividad sin «flood» de movimiento, calefacción real
- **Humedad** (bloque nuevo del inicio, tras el auto; solo sitios con deshumidificador): cifra de control, banda apaga–parte
  del programa con marcador, estado en palabras y gasto del mes; chips con las otras piezas. Toca → detalle del deshumidificador
- **Actividad · movimiento:** por área de HA (sin «Presencia pieza X» ni nombres crudos), una fila por visita (≥ 30 min sin
  movimiento en esa área) con su duración; con gente en casa no sale la zona social (living, cocina, comedor:
  `actividad.zona_social` del manifiesto); con la casa vacía sale todo en rojo
- **Calefacción:** `Climatizacion.pideCalor` (Tado X sin hvac_action = modo heat y bajo la consigna); ficha «Calentando»
  con llama solo si la caldera quema (`quemando`), si no «Pide calor»
- **Widget Humedad:** «Parte en 68 %» y el gasto del mes en su propia línea (antes «Espera · 6…» cortado)

## v1.0.7 (2026-11-21) — Deshumidificador: programa según cómo está conectado

- El detalle del deshumidificador de Marbella trae el **programa**: **Desagüe** (en el hall con la manguera), **Depósito**
  (en la pieza de Antonia con el depósito de 6 L: controla solo esa pieza y se pausa con su ventana o la del baño abiertas)
  o **Deshabilitado** (pide confirmación). Se cambia a mano; no depende de quién está en casa.
- La vista muestra los umbrales del programa elegido y una línea con **por qué** está secando o no: en espera hasta
  cierto %, en pausa por una ventana, depósito lleno, apagado de noche con gente, deshabilitado. En el Inicio, la ficha
  pasa a ámbar con «Vaciar el depósito» y a gris si está deshabilitado.
- **Widget Humedad**: la cifra grande es la pieza que controla el equipo (Antonia con el depósito, la más húmeda con el
  desagüe); el estado dice lo mismo que la app («Secando», «Espera · 68 %», «Pausa · ventana», «Vaciar depósito»,
  «Deshabilitado»…) y el ámbar empieza en el techo del programa.
- En el programa Depósito, el deshumidificador apaga a 62 % y enciende a 68 % (antes 60 / 65).
- **Duchas, agua caliente y calefación** (Energía → Consumos): Duchas es una categoría propia. Al tocar Duchas, Agua
  caliente o Calefacción, el gráfico apila **agua · electricidad · gas** (o por equipo) y «Cómo se compone» muestra cada
  parte con su cantidad (litros, kWh, m³) y su %. La ficha **Ducha** de cada baño trae la misma composición de 30 días y
  cada ducha con su gas, agua y luz.
- (Técnico) `ProgramaDeshum` / `ProgramaDeshumCard` (ClimaVista); manifiesto `ahora.deshum_programa`, `deshum_deposito`,
  `deshum_pausa`; el motivo es `sensor.deshumificador_motivo` (frase + `clave`) del paquete de HA.

## v1.0.6 (2026-11-21) — Deshumidificador: rearmar tras una fuga

- Si el sensor de agua junto al deshumidificador de Marbella lo bloquea, la ficha del Inicio lo dice en rojo
  («Bloqueado por fuga») y su detalle trae el botón **Rearmar**: funciona solo con el sensor seco, igual que el botón
  del aviso. El aviso de fuga vuelve a llegar como push con ese botón.
- (Técnico) `BloqueoFugaDeshum` (ClimaVista) en `DeshumidificadorNativoView` y `DeshumidificadorEquipoCard` →
  `script.hogar_app_accion` `REARMAR_DESHUMIFICADOR`; manifiesto `ahora.deshum_bloqueo`.

## v1.0.5 (2026-11-20) — iPad de la pared: todo más grande y todas las secciones

- En el iPad de la pared todo se ve más grande (letra y fichas) y aprovecha la pantalla: las piezas usan todo el ancho y
  Clima va en tres columnas.
- El menú lateral del iPad tiene todas las secciones de la app (Auto, Plantas, Música, Baterías, Dispositivos…), con la
  Casa como inicio.
- (Técnico) `FilaMedidas.k` = 1,2 en la pared + `.dynamicTypeSize(.xxLarge)` en las secciones de `RaizPared`; piezas
  `.anchoCompleto()`; Clima adaptativo 420; `MenuLateralPared` = cajón + `Cajon.catalogo` + Dispositivos.

## v1.0.4 (2026-11-20) — iPad de la pared

- La batería del iPad de la pared ya no aparece en 0 % cuando la app está en segundo plano (iOS no la informa ahí).
- (Técnico) `Pared.reportar` manda `bateria: -1` sin lectura y `sensor.pared_bateria` conserva la última real.

## v1.0.3 (2026-11-20) — Música, Clima y Novedades al día

- **Novedades** más fáciles de leer: cada cambio en su viñeta.
- **Actividad**: ya no aparece vacía al abrirla recién encendida la app.
- La hoja de un sensor muestra su cifra con la unidad («1.010 W»).
- **Música** abre con lo que está sonando; cada parlante con el botón de encendido de los demás equipos.
- **Clima**: los modos del aire acondicionado con íconos (ya no se cortan); el uso del A/C Master en pestañas Real,
  Diferencia y Consumo, y la explicación de Smart y Manual en dos líneas.
- (Técnico) `NovedadesView.vinetas` (sin «(Técnico)», familia solo ≥ 1.0); `ActividadView` recarga al conectar; `DetalleEntidad.texto` con la unidad.

## v1.0.2 (2026-11-20) — Auto con el lenguaje de la app

- **Auto** se ve como el resto de la app: título grande, el selector Q6 | Edge debajo y cada parte en su recuadro.
- Los datos del auto (viaje, batería, motor, neumáticos) van en fichas con la cifra grande, dos por fila.
- **Wallbox**: los botones Pausar, Horario y Cargar ahora quedan del mismo estilo que el resto.
- (Técnico) `EncabezadoSeccion` común; ⚙︎ = Personalizar; `GraficoSensor` saca el rango del título («Potencia · 6 horas»).
- Capturas: `AUTO=q6|edge` elige el auto; con `BLOQUE` se oculta la tarjeta del auto.

## v1.0.1 (2026-11-19) — Avisos que llevan a su detalle

- **Atención**: cada aviso se puede tocar y abre lo suyo (pila baja → Baterías; sensor sin datos → su gráfico; servicio web
  caído → Servicios web; NAS → el NAS; UPS → Homelab; closet → NOC; humo, agua o alarma → Seguridad). Los textos dicen qué:
  «🪫 Pila baja · Pared (0 %)», «🌐 Servicio web caído · HA Marbella», «🌡️ Living sin datos de temperatura».
- **Baterías y Movimiento** vuelven a Más (siguen también en Dispositivos). Baterías abre con cuántas están bajas.
- **NOC** abre con el estado de Internet y lo que pasa por la WAN; sin el subtítulo repetido.
- **Cámaras** todas del mismo tamaño. **Dispositivos** abre con «N con problemas» y las categorías van en la fila de la app.

## v1.0.0 (2026-11-19) — Hogar 1.0: la app de la casa para toda la familia

- **Todo se ve y se toca igual en toda la app**: cada cosa es una fila con su ícono a la izquierda; en las luces y equipos,
  tocar el ícono prende o apaga y tocar el resto abre su ficha.
- **Cada sección abre con lo importante en grande**: cuántas luces hay prendidas, la temperatura de la casa, el consumo de
  ahora, el gasto del mes.
- **Luces**: arriba cuántas hay prendidas y «Apagar todas»; primero las piezas con luz; las apagadas quedan plegadas.
- **Piezas**: cada pieza en una fila con sus luces y un punto que dice cómo está el aire (verde, amarillo o rojo).
- **Favoritos y Flujos** más claros, con nombres cortos.
- Los rangos de tiempo dicen siempre lo mismo: Hora · Hoy · Semana · Mes · Año.
- **Los avisos muestran lo que pasa ahora**: una alerta de la UPS que ya se resolvió (por ejemplo, al mover un cable) se
  limpia sola; los avisos del homelab se pueden limpiar a mano en «Atención» y vuelven solo si pasa algo nuevo.
- **Corrección**: los avisos de «Atención» no llegaban a la app; ahora se ven siempre.
- (Técnico) HA no podía mandar la lista con el emoji 🪫 como JSON: viaja como texto, una línea por aviso (`Dinamica.atencion` + `casa.lineas`).
- (Técnico) Resumen de la pieza en fila; gráficos con el rango fuera del título («Potencia (W) · 6 horas»); cifra de apertura
  en Luces («Heroe») y en Clima (Interior); modo `HOGAR_FAMILIA=1` / `FAMILIA=1 ./mac.sh simulador` para ver la app sin
  administrador.

## v0.82.0 (2026-11-19) — Homelab, NOC y Energía con la misma línea de diseño

- **Título fijo**: Energía no cambia a «Wallbox» ni pierde el título grande en Consumos; el selector va siempre en el mismo lugar
  (`VistaGenerica(titulo:)`).
- **Cifra de apertura** (`Heroe`) en cada pestaña: Homelab «Todo bien / N problemas», Depto «Ahora 1.550 W», Consumos «Este mes»,
  Total el Empalme (cifra redondeada, ícono en círculo), Wallbox «Potencia», Infra «Ahora» (`marcarHeroe`: la primera ficha de la vista).
- **Fichas del NOC/Docker con la cifra arriba** («55,2 °C / UDM-SE temp»; texto = nombre / detalle) y en la fila de `FilaMedidas`;
  acciones con ↗ (`url`). Docker: «5 por actualizar» con la lista debajo.
- **Encabezados**: ícono gris 17 + título en toda sección; subtítulos en `headline`; «UPS del ORICO» y «Home Office» sin mayúsculas chicas.
- **Selectores**: si cada pestaña es un solo gráfico, el selector va chico junto a su título; rangos con un solo vocabulario
  (Hora · Hoy · Semana · Mes · Año, `NombreRango`).

## v0.81.0 (2026-11-19) — Luces en el lenguaje de la app

- Arriba, fichas de dato en fila: «14 prendidas» (⏻ = apagar todas, con confirmación), consumo de las luces y piezas con luz.
  Se va el botón rojo.
- Piezas con luz primero; encabezado de una línea como las secciones («Dormitorio principal · 3 de 6 ›», abre la pieza) y el
  círculo de 34 a la derecha para prender/apagar todas (reemplaza la píldora «Apagar/Prender»).
- Las apagadas, plegadas en «Apagadas» como filas de equipo (2 por fila): el ícono las prende todas, tocar despliega sus luces.

## v0.80.0 (2026-11-19) — un solo lenguaje visual: la fila

- `FilaMedidas` (Componentes.swift) define la pieza base de toda la app: tarjeta de radio 18, margen 12 × 10, círculo de ícono
  34 / glifo 20 (`CirculoFila`), alto 56, 2 por fila (impar al ancho completo). Dos lecturas: **equipo** (nombre / estado, el ícono
  es el ⏻) y **dato** (cifra / nombre). Pared = la misma ×1,3. Fuera de la fila solo quedan chips y tarjetas de contenido.
- Pasan a fila: Favoritos (con nombre corto: sin pieza ni marca ni modelo), Flujos (del alto de los tiles), Inicio › Habitaciones,
  Clima (resumen y piezas a todo el ancho con la curva de 24 h en miniatura), Clima exterior (dato + barra), Plantas, clientes
  Wi-Fi/LAN, hogar-fichas y grillas de fichas de 2 columnas, y Pared › Casa (3 por fila, botón de luces de 56).
- Tiles, fichas, piezas y flujos usan las mismas medidas (antes 32/34/36 de ícono, radio 16/18/22/24, margen 9–16).

## v0.79.2 (2026-11-19) — piezas sin temperatura ni humedad

- Fila de pieza: el punto del aire (siempre) reemplaza a «23,1° 55 %» (están en el bloque Temperatura); la línea dice las luces
  («💡3/7») o «Todo apagado», y la cifra solo fuera de rango (> 26 ° / < 18 ° en piezas habitables, CO₂ > 1500, PM2,5 > 35, humedad > 80 %).
  Los estados siguen como símbolos a la derecha (el dueño prefirió el símbolo al texto).
- Insignias de equipos: los siempre encendidos (Ajax, Roomba, UPS…) solo cuando trabajan (`activo` de su salud); la alarma solo
  disparada y la aspiradora solo limpiando. Antes Cocina mostraba Ajax desarmada y Estar la Roomba en la base.

## v0.79.1 (2026-11-19) — piezas de Habitaciones en fila

- Las fichas de pieza (`FichaPieza`) en fila, 2 por fila: ícono con el punto del aire, nombre, «23,1° 55 % 💡3/7» (si no cabe, cae la
  humedad) y hasta 2 insignias con «+n»; sin la curva de 24 h (está en el bloque Temperatura). Mismo alto que la vecina.
  `HOGAR_TILE=cuadrada` vuelve a las 3 cuadradas.

## v0.79.0 (2026-11-19) — tiles de equipos en fila

- Todo tile de equipo (luces y dispositivos de cada pieza, pestaña Luces, auto-entities de tiles) pasa a fila: círculo del ícono = ⏻
  (encender/apagar), el resto abre la ficha; texto corto («80 W» en vez de «Encendida · 80 W»); los W del círculo naranjo van en el
  texto; el punto de salud sobre el ícono. 2 por fila en el iPhone (en la pared, los que quepan); el impar o uno solo a todo el ancho.
- Siguen cuadrados los tiles con controles debajo (calefacción, A/C). `HOGAR_TILE=cuadrada` (`TILE=cuadrada ./mac.sh simulador`)
  vuelve al formato anterior para comparar.

## v0.78.1 (2026-11-19) — fichas horizontales también en hogar-fichas
- Faltaban las fichas KPI de `hogar-fichas` (Infra, Wallbox y Total de Energía, NOC…: `HogarFichas.fichasKPI`, con
  3+ columnas, también las compactas) y las métricas del deshumidificador (4 en vertical → `Ficha` 2 por fila)

## v0.78.0 (2026-11-19) — fichas horizontales en toda la app
- Pedido del dueño («los tiles cuadrados pierden mucho espacio visual; horizontal y con menos texto»): `Ficha` y
  `FichaNodo` en **fila horizontal** —ícono en círculo a la izquierda, la cifra grande, el nombre chico— **2 por fila** en
  el iPhone (las que quepan en la pared) y, si sobra una, **a todo el ancho** (`GrillaFichas`, `FichaFila`,
  `\.fichaFila`). Aplica a toda grilla web de 3+ fichas (Energía, Cuentas, Homelab, NOC…), al «Ahora», Energía y
  Clima del Inicio, resumen y equipos de cada pieza, Auto, Seguridad, Wallbox y la velocidad de internet. Los tiles con
  botón (luces, interruptores) y las fichas de pieza siguen cuadrados. `HOGAR_FICHA=cuadrada` = formato anterior
- Bug: `FichaNodo.ordenar` pasaba el punto de miles a coma («$190,502»): ahora solo los decimales
- HA (`hogar_tarjetas.cuentas`, `hogar_vistas`): «Luz · −13 %», «Gas · $3.352 al día»; fuera la ficha «por kWh»

## v0.77.0 (2026-11-19) — iPad de la pared: home simple + toda la app en horizontal
- Q&A con el dueño (`PLAN-IPAD-2026-11-19.md`): la pared la usa solo él; el home sigue simple y todo lo demás va detrás
  del **menú lateral plegable** (botón a la izquierda del dock): todas las secciones del menú del iPhone (orden de
  Ajustes → Menú, sin la gestión ni las pestañas de otra sección), selector Terralta/Marbella y Ajustes
- **Panel lateral derecho** (`Vistas/PanelLateral.swift`): todo detalle (pop-up de pieza, `nav.ruta`, `nav.det`,
  `Presentador.hoja`/`nav.entidad`) se abre a la derecha y la sección se angosta a la izquierda → lista + detalle.
  Mecánica: un ancla UIKit en el rectángulo del panel presenta un `HostPanel` «over current context» (los «Listo» con
  `dismiss` lo cierran; la raíz no queda presentando, así sus hojas siguen funcionando). Tocado desde adentro del panel
  se apila con «‹ Atrás» (y «Listo» vuelve atrás); desde afuera lo reemplaza. Se cierra al cambiar de sección, al reposo,
  a los 5 min (vuelta a Casa), con el timbre, al abrir el menú o Ajustes
- **Mosaico** (`Columnas`, `Pila(mosaico:)`): en la pared las secciones de Inicio, Piezas, Luces, Homelab y toda vista
  web (Energía, NOC…) van en 2–3 columnas (ancho mín. 360 pt; `.anchoCompleto()` para selectores y encabezados);
  piezas de Clima y Cámaras en más columnas (`Grilla.cols`). En el iPhone es el mismo VStack de siempre
- **Casa:** franja de datos (consumo ahora + kWh hoy → Energía · Q6 % o wallbox cargando → su detalle · salud del
  homelab desde `sensor.hogar_atencion` → Homelab). Dock: Música sale (no es prioridad), entra **Seguridad**
- Mirando Marbella el iPad no reporta `hogar_pared_estado` (solo existe en Terralta). Para entrar a Marbella hace
  falta el usuario `pared` allá (pendiente: Marbella offline el 19-nov)
- Capturas: `DISPOSITIVO=ipad TAB=<sección> PIEZA=<id> CAJON=1 ./mac.sh simulador haos-bunker <png>` (compilar antes)

## v0.73.0 (2026-11-18) — Casa viva: cuentas, presencia, sueño y modelo térmico
- Energía → Depto: «Cuentas del ciclo» (luz, gas y agua proyectadas); cada una abre `CuentaHoja` (proyección, a la fecha,
  ciclo anterior, avance del ciclo; de dónde sale el número en la ⓘ)
- Presencia: en qué zona de la casa está cada uno (AP del iPhone) y, en la familia completa, el sueño de la casa (anoche y
  promedio de 7 noches)
- Termostatos: tarjeta «Cómo se comporta la pieza» (pérdida de noche, cuánto sube con calefacción, tiempo para la consigna)

## v0.72.0 (2026-11-18) — Duchas y gas más claros
- La ficha «Ducha» abre su propia hoja (`DuchaHoja`): la última ducha o «Duchándose · N min», hoy · 7 · 30 días, barras de
  duración de las últimas 14 y la lista con minutos y costo; cómo se mide y el supuesto del gas, detrás de la ⓘ
- Consumos: las notas de cada equipo pasan a una ⓘ (`InfoBoton`); sin la tarjeta de salud del primer equipo en Agua
  caliente y Calefacción
- El registro de 7 días de una entidad ya no muestra los «Sin respuesta» de cada recarga de HA

## v0.71.0 (2026-11-18) — Presencia desde las caras
- Tocar una cara del Inicio abre su presencia (llegadas y salidas de 7 días)

## v0.64.1 (2026-11-16) — Hojas con fondo sólido
- Las hojas a media altura (detalle de un sensor, avisos, riego, homelab…) ya no usan el vidrio de iOS 26, que dejaba los
  gráficos sobre gris: fondo sólido en todas (`hojaOpaca()`)

## v0.64.0 (2026-11-16) — Gráficos que responden algo
- La hoja de detalle de cualquier sensor deja la línea genérica 1 h · 24 h · 7 d · 30 d y muestra el gráfico según el dato:
  **consumo del viaje** = últimos recorridos (tarjetas horizontales) + barras por viaje contra el promedio; **consumo de larga
  duración / salud / odómetro** = tendencia (un punto por viaje o día y la curva suavizada, variación de 30 días);
  **energía** = barras por hora hoy (con ayer) · por día 30 d · por mes 12 m; **potencia** = lo mismo en kWh más la curva de
  hoy; **temperatura, humedad, CO₂…** = hoy contra ayer y la banda mín–prom–máx de cada día (30 d) y mes (12 m)

## v0.63.0 (2026-11-16) — Cargas del Audi
- Auto → **Cargas**: cada carga (DC, AC pública, Wallbox) se registra sola con el OBD; resumen por día/mes/año (cuántas,
  kWh, $, potencia máxima), lista y hoja con la curva de carga (kW vs %), corrección con la boleta (kWh y total), tipo y
  nota. Precios de referencia editables (Voltex: $495 − 15 %). **Seguir la carga** lee el auto en el cargador para la
  curva. Exportar a CSV desde el botón de compartir

## v0.62.2 (2026-11-16) — Energía más simple
- Energía → Total: fuera la sección «Ahora» (duplicaba la Distribución). Bajo el Empalme de la Distribución en vivo va una
  línea con el tramo, el precio y el gasto de hoy y del mes (toca = gráfico de costo)

## v0.62.1 (2026-11-16) — «Ahora» con el diseño de la Distribución en vivo
- La tarjeta de Energía → Total deja de ser tabla: caja del mes (como la del Empalme) y una caja por consumo con su
  línea, ícono, W ahora, «Hoy · Mes · kWh» y la barra de su parte del gasto del mes; colores de la Distribución (azul, verde)

## v0.62.0 (2026-11-16) — Energía: «Ahora · hoy · mes»
- Energía → Total: las 7 fichas grandes se reemplazan por una tarjeta horizontal: una fila por consumo (Casa, Wallbox) con
  Ahora (W) · Hoy · Mes (kWh y $), fila Total y la barra partida casa | wallbox como la Distribución en vivo. Tocar abre
  sus gráficos. «Energía+» pasa a llamarse «Energía» (la vista) y «Energía · Total» (en Más)

## v0.61.2 (2026-11-16) — Widget del Edge con datos
- El widget del Ford Edge salía «Sin datos»: usaba la copia del resumen guardada (24 h) de antes de las claves del Edge.
  La copia nueva se descarta si le falta el dato que el widget necesita

## v0.61.1 (2026-11-15) — Distribución en vivo en W · A · V
- Energía → Total → **Distribución en vivo** tiene un selector **W · A · V**: corriente y voltaje medidos donde la rama es
  un canal del medidor (Depto) y, en el resto, W ÷ voltaje del empalme. Tocar el empalme o una rama abre el gráfico de la
  magnitud elegida. Reemplaza a la sección «Corriente del empalme», que se quitó

## v0.61.0 (2026-11-15) — Plantas: riego y cuidados
- **Riego según el estado**: el botón grande («La regué» / «Rellené el depósito») aparece solo cuando la planta pide agua o
  está casi seca. «Último riego» y la fila **Riegos** abren el historial: cada riego dice si lo anotaste tú o lo detectó el
  sensor, y el último anotado se puede **deshacer** durante 1 hora. Cada riego anotado queda en la Actividad con quién fue
- **Cuidados**: ficha propia con cada cuidado y el dato de hoy al lado del rango ideal (temperatura, humedad del aire, suelo,
  temporada de abono); lo que pide atención va en naranja y se adelanta en la fila de la tarjeta
- El aviso «pide agua» de la Actividad trae «La regué» y «Ver la planta»; si los avisos de plantas van como push, el push
  trae el mismo botón

## v0.60.2 (2026-11-15) — Widget del Ford Edge
- Widget **Ford Edge ST** (cuadrado, rectangular y circular de la pantalla bloqueada): % de bencina, autonomía y si está en
  marcha; el mismo diseño del de Audi Q6. Lee `edge_*` del resumen del manifiesto

## v0.60.1 (2026-11-15) — Consumos reordenados
- Consumos: **Ropa** (lavadora, secadora y plancha; reemplaza a Lavado, Secado y Planchado), el **lavavajillas en Cocina** y
  «Otros» pasa a llamarse **Dispositivos**. Los ciclos («N ciclos en 30 días · ≈ $ por ciclo») se marcan por equipo
  (`ciclos` del manifiesto), así el lavavajillas los sigue mostrando en Cocina

## v0.60.0 (2026-11-15) — Cargar el auto desde la app
- Tarjeta del auto en el Inicio y panel del Wallbox: con el auto enchufado dice «Enchufado · Programado / En pausa…» y trae
  **«Cargar ahora»** (confirma con el tramo y precio de la tarifa del momento; no espera el horario del Wallbox, que sigue
  para las próximas cargas). Cargando: **«Pausar»** y **«Horario»** (vuelve a la programación)
- Usa `script.hogar_wallbox_cargar` / `_pausar` / `_horario` y `binary_sensor.wallbox_auto_enchufado` del paquete Hogar
  (manifiesto `ahora.wallbox`); cada acción queda en la Actividad
- El aviso de CarPlay que no sale (sin señal en el subterráneo) ya no se pierde: se guarda el último y se reintenta con la
  cola al volver la red (antes el Audi quedaba «Encendido» estacionado)

## v0.59.1 (2026-11-15) — Tiles tocables completos
- Todo tile, ficha y fila responde en toda su superficie (antes solo sobre el texto o el ícono): estilo `.tocable` en lugar de
  `.plain` en toda la app (`Componentes.swift`); el borde de los tiles también abre/ejecuta
- El closet de networking (pieza técnica) ya no entra al promedio, «más cálida» ni «más fría» de Piezas y Clima

## v0.59.0 (2026-11-15) — Piezas y pop-ups personalizables
- Toda pieza y todo pop-up (Luces, Clima, Energía, Alarma…) tiene el botón Personalizar (arriba a la derecha), como las vistas:
  ordenar y ocultar secciones y, dentro de cada sección, ordenar y ocultar sus ítems. Se guarda por sitio y por persona (HA)
- Restablecer devuelve el orden del generador; lo nuevo que aparezca en una pieza queda al final de su grupo

## v0.58.1 (2026-11-15) — «Más» en listas
- Sin grilla: presencia arriba (→ hoja de Presencia), «En la casa» (lo que no está en la barra: Cámaras, Música, Actividad,
  Plantas…), Gestión, Este iPhone y Ayuda. Fuera de «Más» lo que ya vive en otra sección (`Pestanas.fueraDeMas`: Wallbox y
  Energía+ → Energía; NAS, HA, MS-01, Docker → Homelab); siguen en el editor del menú para la barra
- Pilas y Últimas detecciones pasaron a Dispositivos
- Filas tocables en todo su ancho (antes solo sobre el texto)

## v0.58.0 (2026-11-15) — Política de avisos editable
- Más → Seguridad y avisos: un interruptor por categoría (16: sismos y seguridad, cámaras con IA, fugas, corte de luz prolongado y
  breve, baja tensión, refri y freezer, cocina con la casa vacía, resumen del día, lavavajillas, CO₂, Roomba, plantas, homelab,
  clima, otros). Encendido = push a la app; apagado = solo Actividad. Se aplica al instante (`script.hogar_aviso` lee
  `input_boolean.avisos_push_<categoría>`); marca «cambiado» y «Volver a la política original». Manifiesto `avisos`

## v0.57.0 (2026-11-15) — Capa de gestión (app 360)
- «Más» al estilo del «More» de Homey: debajo de la grilla, tres grupos. **La casa**: Dispositivos (todos), y solo para
  administradores Integraciones, Automatizaciones, Seguridad y avisos, Variables, Pantallas, Familia, Respaldos y Servidor y
  habitaciones. **Este iPhone**: Ajustes y Permisos. **Ayuda**: Diagnóstico y Novedades (del manifiesto `novedades`)
- **Dispositivos** (`DispositivosView.swift`): clasificador por tipo sobre el registro de dispositivos de HA (entidad principal por
  aparato; plantas y autos como virtuales; fuera clientes de UniFi y sesiones de Plex). Categorías con cuántos y con problemas
  (sin respuesta, pila ≤ 20 %), lista por habitación con filtros y buscador, tocar = tarjeta completa, mantener = ficha técnica,
  renombrar, mover; selección múltiple para mover a una habitación
- **Capa de gestión** (`Core/Gestion.swift`): áreas, dispositivos, integraciones (recargar), automatizaciones (activar, ejecutar),
  variables (input_*), actualizaciones (instalar), reparaciones, errores del log, respaldos (respaldar ahora), usuarios, recargas y
  reinicio de HA (nunca la VM ni el NAS). Todo cambio queda en la Actividad («🛠 Ignacio: …»)
- **Habitaciones**: crear, renombrar, ícono, mover dispositivos, «Mostrar como pieza» (etiqueta `sin_pieza`), borrar. Un área nueva
  se vuelve pieza sola y renombrar un área renombra su pieza (`hogar_sitios.piezas_de_areas`, ≤ 5 min por el timer `hogar-areas`)
- Capturas: `MAS=1` abre la hoja Más; `TAB=dispositivos` / `TAB=gestion-<servidor|integraciones|automatizaciones|variables|respaldos|familia|habitaciones|permisos|novedades>`

## v0.56.1 (2026-11-15) — Edge
- **Start-stop**: con el motor detenido hace < 5 min (RPM 0, 12,1 V en un semáforo) se sigue leyendo; antes lo daba por apagado y
  soltaba el adaptador a mitad de viaje (`AutoQ6.ultimoMotor`)
- Fichas del Edge: velocidad y consumo del viaje en km/L (decía «kWh · cada 100 km», del Q6); odómetro, consumo, velocidad, 12 V y
  exterior abren su gráfico e historial (`DetalleInteligente`: solo ubicación, en marcha y lectura abren la vista del auto)

## v0.56.0 (2026-11-15) — Plantas
- Vista nativa **Plantas** (`Vistas/PlantasView.swift`, menú «Más» o en una fila): una tarjeta por planta con foto, medidor de humedad
  del suelo con zonas, estado, consejo, último/próximo riego, ritmo de secado, temperatura/aire/batería, curva de 30 días con los
  riegos marcados, «La regué» (`script.planta_regada`) y cuidados por especie. Datos: `sensor.planta_<id>` de `ha_dashboards/plantas.py`
  (manifiesto `plantas`). Ficha en «Ahora» si una pide agua o está muy húmeda; todo `sensor.planta_*` abre su tarjeta (`DetalleInteligente`)

## v0.55.1 (2026-11-15)
- Markdown de las vistas (`MarkdownNodo`) en `VStack`, no `Group`: un `Group` sin hijos no corre su `.task`, así que un markdown que arrancaba vacío nunca se suscribía a su plantilla (hoja «Alertas del NAS» en blanco, lista bajo los mosaicos del NAS). La app dibuja markdown **solo en línea**: nada de `<small>` ni `---` en las plantillas

## v0.7.0 (2026-10-23) — cuenta pagada, widget y Live Activity (sin compilar aún)
- **Apple Developer Program** activo: el Team ID es el mismo del equipo personal (`W4A848659B`); la firma dura 1 año y
  se puede repartir por TestFlight
- **Extensión `HogarWidgets`** (`Widgets/`): widget **«Consumo»** para la pantalla bloqueada (rectangular bajo el reloj:
  los dos deptos en W + gasto de hoy o el auto cargando; en línea; circular con el total) y de inicio (pequeño). Lee por
  REST (`Compartido/Lector.swift`): las entidades salen del `resumen` del manifiesto público, la sesión es el refresh
  token de la app (llavero compartido `$(AppIdentifierPrefix)cl.terralta.hogar` + App Group `group.cl.terralta.hogar`)
  y fuera de casa el certificado mTLS. iOS lo refresca cada ~15–30 min
- **Live Activity «Consumo en vivo»** (Ajustes → Pantalla bloqueada): pantalla bloqueada + Dynamic Island (compacta:
  W de cada depto). La app la actualiza al abrirse; cerrada, solo por push (APNs). Los tokens van a HA Terralta por el
  script `hogar_app_push_token` (reemite el evento `hogar_push_token`) (`tipo`: actividad | inicio | apagada, `token`, `dispositivo`)
- **Servicio `hogar-push`** (homelab, `stacks/hogar-push`, desde 2026-10-23): escucha los dos HA, empuja la Live
  Activity cuando el consumo cambia (≥ 50 W, máx. 1/min; latido cada 5 min) y la renueva antes de las 8 h con el token
  push-to-start. La app observa `activityUpdates` para reportar el token de la actividad renovada
- **Firma por SSH:** llavero `hogar-build` con un certificado Apple Development propio (clave generada por openssl:
  el de Xcode no se puede exportar), vence 2027-10-23. **TestFlight:** `./mac.sh testflight` con la clave de API de
  App Store Connect `34D7M8KL8N` (rol Administrador, que la firma en la nube exige; `.p8` solo en el Mac). La app en
  App Store Connect se llama «Nutella» (`cl.terralta.hogar`); el número de build es la fecha `yyMMddHHmm`

## v0.35.x (2026-11-12)
- **0.35.9:** reenvío de la 0.35.8 (Apple la dejó 1 h en PROCESSING sin error). **0.35.8:** ficha nativa `UpsEnergia` en el Resumen del Homelab (anillo de batería, autonomía y barra de carga del UPS + W del Home Office con barra; nodo `ups_energia` con `app_cfg` desde `noc_terralta.py`), chips teñidos con el color del dato (cifra en negrita, unidad atenuada; `FichaNodo.textoChip`), margen inferior de la pieza abierta con `navigationDestination(isPresented:)` y +36 pt bajo el menú (secciones plegadas de Ambiente ya no quedan tapadas), etiquetas de `Ficha` con `minimumScaleFactor`. ⚠️ El manifiesto con `ups_energia` solo lo dibuja la 0.35.8: con una build vieja la fila del UPS desaparece.
- **0.35.0–0.35.2:** scroll fluido (vidrio barato en `Tarjeta`, fondo ambiental estático), Wallbox rediseñado (fichas compactas, y/y con desfase de año, KPIs 3×3, turquesa), insignias de la ficha de pieza (hasta 3 + «+n»: puerta, ventana, clima, equipos, UV/lluvia/viento), nombre «Casa Viva» e ícono nuevo.
- **0.35.3–0.35.5:** equipos en marcha iluminados con color por función (`ContenidoPieza.colorEquipo`; lavadora/secadora = `input_select`, en `TileNodo` con `ContenidoPieza.estadosEnReposo`), tile «Calefacción» con el layout del A/C (rojo si calienta), `climate` iluminado solo si de verdad enfría o calienta.
- **0.35.6:** chips cuyo texto es una plantilla vacía se esconden (`FichaNodo.oculto`; el `.task` va fuera del `if`), Roomba (`vacuum`) iluminada, «Exterior» de Ahora (`EstacionView.relevante` / `exteriorPronostico`, rosa de 16 vientos).
- **0.35.7:** nodo `tabs` con `plegable` («Ambiente · 24 h»; captura con `PLEGABLE=1`), punto de la ficha de pieza = lo peor de CO₂/PM2,5/humedad (`FichaPieza.colorAire`, `pieza.pm25` del manifiesto).
- ⚠️ `./mac.sh simulador` **no recompila** (correr `compilar` antes) y **no se corre otro `mac.sh` mientras archiva `testflight`** (su `rsync --delete` borra los `.entitlements` generados y el archivado falla). Los pop-ups de HA llegan al instante: lo que necesita código nuevo se publica en HA **después** de que la build esté `COMPLETE`.

## v0.31.0 (2026-11-09)

- **Purificadores por presencia en pieza** (Terralta: Master y Antonia): cada pieza puede traer `presencia` en el manifiesto
  (`binary_sensor.presencia_pieza_master` / `binary_sensor.presencia_pieza_antonia`, alimentados por el AP WiFi del iPhone
  —`U7 - Master` / `U7 - Dormitorios`— más señales de baño y luces). En **Clima → Equipos**, en la vista nativa de la pieza
  y en los chips del pop-up se muestra la señal activa («AP Master (Ignacio)», «AP Dormitorios (Antonia)», «Baño Master»,
  «Sin presencia en la pieza»), el modo (`Auto` / `Noche` / `Manual`) y en **Programa automático** el umbral «Purificador
  sin señal» (`input_number.clima_purificador_espera_min`, 30 min por defecto).

## v0.30.0 (2026-11-08)

- NAS en cinco pestañas: **Host · VMs · Red · Discos · Chasis** (las que traiga el manifiesto).
- Gráficos de red y E/S de disco con **eje logarítmico** (`ylog` del manifiesto, marcas por década): el tráfico normal
  y los picos de respaldo se leen a la vez.

## v0.29.0 (2026-11-08)

- Las lecturas a HA (estadísticas, historial, kWh de hoy, comandos) esperan la conexión hasta 10 s
  (`Casa.conexionLista`): una pantalla abierta junto con la app ya no queda en «Sin datos en este período».
- Homelab: pestañas Red y Disco en NAS, Home Assistant e invitados (vienen de las vistas del NOC; mqtt-publisher).

## v0.28.0 (2026-11-07)

- **Clima rehecha** (`ClimaVista.swift`): arriba casa · humedad · equipos andando; pestañas **Piezas** (tarjetas con
  temperatura grande, humedad, CO₂, curva de 24 h y 🔥/❄️ si la pieza calienta o enfría), **Gráfico** (temperatura /
  humedad / CO₂, 24 h a 5 min o 7 días, tocar = valores de cada pieza a esa hora, leyenda que oculta curvas, lecturas
  fuera de rango descartadas), **Equipos** (A/C con su programa, calefacción, purificadores, extractores) y **Uso**
  (tarjetas propias del sitio). Las estadísticas esperan la conexión (abrir Clima al arrancar ya no queda vacío).
- El A/C se dibuja como un split de muro (SF Symbol `air.conditioner.horizontal` en vez del ventilador «A/C» de MDI), en
  toda la app.
- Living: temperatura del A/C (manifiesto; antes el Netatmo).

## v0.27.0 (2026-11-07)

- **Comandos a HA en orden** (`Conexion.enviar`): HA exige ids crecientes en el orden de llegada; los comandos simultáneos
  salían desordenados y HA rechazaba los atrasados (`id_reuse`), que la app leía como 0. Se notaba en el consumo por
  pieza (TV y purificador del Master en «Sin medidor»), pero afectaba a cualquier pantalla que pide varias cosas a la vez.
- Ficha «Ahora» de aperturas: el valor dice dónde (pieza, «Master · Hall» o «N abiertas») y la etiqueta qué
  («Ventana abierta», «Ventana y puerta»), sin cortes.
- Consumo por pieza: un nombre que queda solo en palabras de la pieza («Home Office» → «Home») pasa a «Enchufe».

## v0.26.0 (2026-11-07)
- **Consumo de una pieza nativo** (`Vistas/ConsumoPieza.swift`; reemplaza el pop-up web `#sensor.hogar_potencia_<pieza>`,
  pedido del dueño: «se desaprovecha la pantalla, textos cortados y de distintos tamaños, nombres repetidos»): arriba
  W ahora · kWh hoy · % de la casa; pestañas **Hoy** (dona + lista con el kWh de hoy de cada equipo) · **Ahora** (W en
  vivo) · **Historial** (potencia 24 h + kWh por día 14 d) · **Casa** (piezas por kWh de hoy; tocar = su consumo).
  Filas iguales: ícono del equipo (el de su dispositivo), nombre sin la pieza ni «Air Purifier»/«Samsung», valor, barra
  y %; «Luces» se despliega; lo no medido = «Sin medidor». Color fijo por equipo en Hoy y Ahora
- La dona por equipo respeta `excluir` (enchufe del aire exterior y potencias Samsung crudas): sin el «Master» repetido

## v0.25.0 (2026-11-07) — pared más liviana para el A12X
- El iPad (A2014) quedó en iPadOS 26.7.1, su última versión: sin jailbreak (Dopamine 3.0 llega a 26.0.1) ni bajada a 18
  (Apple no la firma). El lag viene sobre todo del vidrio de iPadOS 26 → en el iPad: Reducir transparencia y Reducir
  movimiento, equipo dedicado sin otras apps
- Dock sin desenfoque (fondo sólido); cámara de presencia a 3 cuadros/s y caras cada 1,5 s

## v0.24.0 (2026-11-07) — la pared como control, no como app
- Pedido del dueño tras probar la 0.23 en el iPad: «parece una app de uso diario, que eso es el iPhone; tiene que ser un
  control de pared, wife approved». Fuera todo lo técnico (kWh, $, CO₂, pilas, Homelab, NOC, auto, wallbox)
- **Franja fija:** hora grande y fecha · la familia · afuera y adentro. **Casa:** las piezas como botones grandes (5 por
  fila; ámbar con luces prendidas; la ampolleta prende/apaga todas sus luces; la tarjeta abre la pieza a pantalla
  completa) + alarma (con la puerta) y los flujos como botones grandes a la derecha; avisos de `sensor.hogar_atencion`
  en una cápsula solo si hay algo. **Dock:** Casa · Luces · Clima · Cámaras · Música + Ajustes chico
- **Timbre** (`seguridad.timbre`) → despierta el panel y abre la cámara del pallier a pantalla completa (se cierra a los
  90 s). **De noche** (sol bajo el horizonte) el panel pasa a modo oscuro

## v0.23.0 (2026-11-07) — modo pared (iPad Pro 12,9" A2014 en la pared de Terralta)
- La app pasa a **universal** (iPhone + iPad). En el iPad entra sola en **modo pared** (`Core/Pared.swift`,
  `Vistas/PanelPared.swift`; Ajustes → iPad → Panel de pared lo apaga): horizontal y a pantalla completa, **menú lateral**
  con las secciones del menú (mismas preferencias de Ajustes → Menú) e **inicio en 3 columnas** (reloj, familia, alertas,
  Ahora, flujos · resumen, piezas, clima, favoritos · 3 cámaras en vivo, energía, auto, actividad)
- **Pantalla:** nunca se bloquea (`isIdleTimerDisabled`); brillo de día / de noche según `sun.sun`; tras 2 min sin nadie,
  **reposo** (reloj grande sobre negro, brillo 2 %, se corre un poco cada minuto) y pausa del trabajo periódico (cámaras,
  JS); despierta al tocar o por la **cámara frontal** (movimiento en una grilla 32×24 descontando cambios de luz + caras
  con Vision, 5 cuadros/s en baja resolución; nada se guarda). Tras 5 min sin tocar vuelve al inicio y cierra hojas.
  Todo ajustable en Ajustes → iPad → Panel de pared
- **Estado a HA:** cada 5 min y al cambiar carga/pantalla, `script.hogar_pared_estado` → `sensor.pared_bateria`
  (+ carga, pantalla, brillo, cámara, presencia, versión) y `binary_sensor.pared_en_linea`. Un Shelly en la caja de la
  pared corta la carga entre 30 y 80 % (`hogar_paquete.PARED`, se activa al poner su `switch`)
- En el iPad no corren geocerca, Auto Q6, Live Activities ni avisos push; el saludo no lleva nombre. Usuario de HA
  **`pared`** (no admin, solo red local; contraseña en `~/.config/homeassistant/pared-terralta` del LXC)
- Simulador: `DISPOSITIVO=ipad ./mac.sh simulador` (iPad Air 13" = 1366 × 1024 pt, como el 12,9"; la captura sale girada)

## v0.22.0 (2026-11-06) — secciones del Auto movibles y ficha de aperturas
- **Auto → Editar → Secciones**: ordenar y ocultar secciones enteras (Viaje, Recorridos, alto voltaje, 12 V, Ambiente, Carga y autonomía, Wallbox); se guarda en el iPhone (`auto.bloques`, «-» = oculta)
- **Inicio → Ahora**: la ficha de aperturas cuenta puertas y ventanas (antes solo ventanas: «1 abierta» con dos en la lista); dice «1 ventana · 1 puerta»

## v0.21.0 (2026-11-06) — Auto por secciones, como app
- Pedido del dueño («que parezca una app, no solo un dashboard»): la pantalla del Auto deja los mosaicos y pasa a
  **secciones con filas** (ícono en cuadro de color, nombre, segunda línea, valor y chevron; tocar = gráfico):
  **Viaje** (consumo del viaje, histórico, odómetro, velocidad) → Recorridos → **Batería de alto voltaje** (energía, salud,
  temperatura, voltaje) → **Batería de 12 V** (carga, salud, capacidad, corriente, DC/DC, voltaje del sistema) → **Ambiente**
  (temperatura exterior). Secciones y nombres cortos vienen del manifiesto (`SECCIONES_Q6`, `seccion`/`fila`/`sub_fila`
  de `BATERIA_Q6`); con un manifiesto viejo queda la vista de antes
- «Editar» pasa a la barra de navegación: interruptores y orden **por sección**. La elección vive en `auto.fichas`; la de
  `auto.bateria` (v0.20) se conserva y suma odómetro y exterior

## v0.20.1 (2026-11-05) — plan D: todo en el ORICO
- Sin el MS-01 (apagado): el cajón ya no ofrece «MS-01» y «NAS» pasa a llamarse **ORICO**
- Homelab → ORICO con más detalle (del manifiesto, sin código nuevo): potencia frente a su límite de 15 W, RAM disponible y
  ARC, red LAN e IOT por separado (HA va sola por `enp102s0`), **VM, container y Docker** (CPU y RAM de cada uno) y
  **Discos NVMe** (los 7: temperatura en vivo, desgaste, TB escritos, enlace PCIe); el resumen queda HA + ORICO + UPS

## v0.20.0 (2026-11-04) — widget de Energía legible, Actividad sin fantasmas, presencia que sobrevive a reinicios
- **Widget Energía:** las barras no se veían (eje X con índice numérico + `width: .ratio` = ancho 0 en un eje continuo).
  Ahora 24 barras de una hora por categoría, sin eje Y (el «0,0» chocaba con «ahora»): arriba «pico X kW · HH:MM» y esa
  barra en naranja, abajo la hora de inicio, la del medio y «ahora». Las cápsulas solo muestran equipos ≥ 30 W (antes
  salían esperas de 8 W); sin ninguno, «Nada grande encendido · kWh $…»
- **Actividad sin eventos fantasma** (`Casa.limpiar`, en todo `registro()` salvo el detalle de una entidad): al recargarse
  una integración (Ajax) o reiniciar HA las entidades pasan segundos a `unavailable` y vuelven a su estado, y el logbook
  lo anotaba como «Se abrió la ventana» / «Agua abierta». Fuera: unavailable/unknown, la vuelta tras una caída < 10 min
  igual al estado de antes (o sin estado previo conocido), rebotes < 30 s y repeticiones. El web (`hogar-actividad`)
  aplica el mismo criterio
- **Presencia «desde cuándo»** del atributo `desde` de `sensor.presencia_*` (`Entidad.desde`): `last_changed` se
  reinicia con cada reinicio de HA o recarga de plantillas y la app decía «Fuera · hace 5 min»
- Homelab (sin recompilar, del manifiesto/vistas): barra «Temp NVMe» en NAS y MS-01, MS-01 con Discos NVMe por disco
  (temperatura, desgaste, TB escritos, días, enlace), CPU/RAM por invitado y red

## v0.19.4 (2026-11-01)
- **Auto apagado, una lectura y pausa** (`AutoQ6.leerAuto`, pedido del dueño): el OBD tiene 12 V siempre y el gateway
  del Q6 contesta aunque el auto esté apagado (los pedidos despiertan el bus CAN). Al pasar por la bodega la conexión
  pendiente conectaba y la app lo mantenía despierto mientras el iPhone siguiera cerca. Ahora cada vuelta empieza con
  `ATRV` (lo contesta el adaptador, sin tocar el bus): bajo `encendido` (13,0 V, sin DC/DC) y sin CarPlay se hace **una
  lectura** y se suelta el adaptador por `pausa_apagado` (3600 s). Umbral y pausa vienen del manifiesto (`OBD_Q6` de
  `hogar_app.py`); el `ATRV` sube como `ELM:ATRV` → `sensor.audi_q6_v_adaptador` para calibrar. El GPS del viaje parte
  solo con el auto encendido. Cargando en el wallbox el DC/DC está activo: se sigue leyendo

## v0.19.3 (2026-11-01)
- Los cuatro anillos de Audi (`Compartido/AnillosAudi.swift`, forma vectorial que toma el color del texto) como ícono
  del auto: menú/cajón, grupo Auto del Inicio, sobre el nombre en la tarjeta del auto y en el widget Audi Q6. En
  `Icono` se piden con el nombre `AnillosAudi.nombre`

## v0.19.2 (2026-11-01)
- Widgets con menos texto (pedido del dueño: se cortaban). **Humedad**: el deshumidificador en una línea con su ícono
  (W, «espera» o «apagado») y el **gasto del mes** (kWh del mes × tarifa; `deshum_kwh_mes` del manifiesto, solo Marbella);
  sin «prom.» en el chico y en la pantalla bloqueada. **Audi Q6**: el ícono dice el estado y el texto solo el dato
  (`24 min`, `7,2 kW`, «En marcha»). Caché del resumen a `resumen5`
- El consumo del viaje del Audi salía «–»: era el nombre de las entidades en HA (`consumo_del_viaje`), arreglado en HA y
  en `otto-telemetria` (`default_entity_id`), sin cambio en la app

## v0.19.1 (2026-10-31)
- Los widgets nuevos salían sin mes, curva, humedad ni auto: bajaban el manifiesto de la caché de URLSession (HA sirve
  `/local` con `max-age` de 31 días), uno anterior a las claves nuevas. `Lector` lo pide ahora con
  `reloadIgnoringLocalCacheData` (como `Casa.swift`) y su caché del resumen pasa a `resumen4`

## v0.19.0 (2026-10-31) — widgets de energía, humedad, Audi y casa
- **Energía** (mediano, todo el ancho; uno por casa, se elige al editarlo): W ahora, kWh y $ de hoy y del mes, barras
  de las últimas 24 h por media hora (`sensor.hogar_curva_24h` del paquete: 49 muestras de kWh cada 30 min, ~1 KB en
  vez de los 350–800 KB del historial) y los 3 que más consumen ahora (la distribución de Energía, > 5 W)
- **Humedad** (Marbella por defecto; chico, mediano y pantalla bloqueada): la pieza más húmeda (sin baños), el promedio,
  ámbar ≥ 65 % y rojo ≥ 75 %, y el deshumidificador (W, en espera con su meta, o apagado); el mediano, barra por pieza
- **Audi Q6** (chico y pantalla bloqueada): carga y autonomía estimadas, cargando (W del wallbox) / en marcha /
  estacionado hace N; sin ubicación
- **Estado de la casa** (chico y pantalla bloqueada, por casa): alarma, personas, luces encendidas, ventanas, puerta,
  temperatura y humedad
- Entidades nuevas en el `resumen` del manifiesto (`hogar_app.py`); las plantillas se probaron contra los dos HA.
  Sin red muestran la última lectura con la hora en naranja (`CacheWidget`). Caché del resumen pasa a `resumen3`
- Sale «Pregúntale a Hogar» (el dueño se queda con Siri contra Casa)

## v0.14.1 (2026-10-31) — clima integrado al fondo
- El clima de la cabecera deja de ser tarjeta (pedido del dueño: «no un cuadrado estático»): `Vistas/ClimaAmbiente.swift`
  dibuja el cielo de ahora detrás de toda la cabecera (resplandor del sol o la luna, nubes que derivan según la
  nubosidad, lluvia que cae; Canvas animado que se funde con el fondo, en oscuro y claro) y la temperatura suelta a la
  derecha de la familia; tocarla abre la hoja Ahora | Pronóstico. Se probaron tres propuestas (cielo, arco solar,
  horizonte de 24 h) y eligió el cielo
- Depuración: `CIELO=rainy|sunny|…` fuerza la condición, `APARIENCIA=dark|light` el modo del simulador

## v0.14.0 (2026-10-31) — clima, flujos, alarma, luces y piezas
- **Clima exterior** en la cabecera, a la derecha de la familia (`Vistas/ClimaExterior.swift`): tarjeta con el fondo del
  cielo de ahora y símbolos SF a color; al tocarla, hoja con **Ahora** (humedad/rocío, viento con dirección, UV, nubosidad,
  presión, interior; en Marbella, enlace a la estación) y **Pronóstico** (24 h por hora con gráfico de temperatura y
  lluvia, 6 días con rangos tipo Tiempo de iOS). Ya no lleva a la vista Aire; fuera el bloque «tiempo» del Inicio y la
  ficha del pronóstico del «Ahora»
- **Flujos** en filas delgadas de dos columnas (ícono + nombre completo, ✓ al correr), sin «Prender/Apagar»
- **Alarma:** fuera la cápsula verde «Seguridad»; el detalle de la alarma suma la pestaña **Seguridad** (agua,
  detectores, sismógrafo, cámaras, aperturas: `ContenidoSeguridad`)
- **Luces:** cada pieza en un grupo sobre el fondo agrupado, como el Inicio
- **Piezas:** resumen de temperatura (promedio, más cálida/fría y rango 24 h de cada pieza con el valor de ahora) y
  curva de 24 h en cada ficha (una sola consulta de estadísticas); grilla en un grupo
- Depuración: `HOJA=tiempo [DET=pronostico]`, `TAB=aire DETALLE=alarm_control_panel.… DET=seguridad`

## v0.13.0 (2026-10-30) — batería del Audi a elección
- Auto → Batería: botón **Editar** (activar/desactivar y arrastrar para ordenar; se guarda en el iPhone, `auto.bateria`).
  El catálogo viene del manifiesto (`hogar_app.BATERIA_Q6`: tipo valor/rango/salud, subtítulo con ent2), así que sumar
  una ficha no exige recompilar. Nuevas: 12 V completo (corriente, salud, capacidad), DC/DC, voltaje HV, voltaje del
  sistema, diferencia de temperatura. Sin elección se ven las 6 de antes

## v0.12.2 (2026-10-30) — batería del Audi
- Auto: grupo **Batería** (salud = energía máx. contra la de entrega, energía de X kWh, temperatura mín–máx y celdas
  menor–mayor del BMS, diferencia entre celdas, 12 V); el primer grupo queda con exterior, consumo y odómetro. Entidades
  nuevas en el manifiesto (`salud`, `temp_bat_max/min`, `celda_max/min`); el web `/audi-q6` tiene la misma sección

## v0.12.1 (2026-10-30) — lectura del auto sin pausas en segundo plano
- En el auto, con la app en segundo plano, iOS la suspendía y el `Task.sleep(20 s)` entre lecturas se estiraba a ~5 min
  (lecturas OBD y GPS a saltos: ~10 puntos en 7,7 km). La espera ahora se hace con `ATRV` al adaptador cada 2 s: cada
  respuesta BLE despierta la app (bluetooth-central) y siguen llegando las ubicaciones
- Servidor (otto-telemetria): se descartan la energía 0 al despertar el gateway y la velocidad 255 («sin dato»)

## v0.12.0 (2026-10-30) — menú personalizable y preferencias por persona (plan `PLAN-2026-10-30.md`, fase 2)
- **Ajustes → Menú** (`Vistas/Cajon.swift`): cada persona elige qué va en la fila 1 (máx. 5), la fila 2 (máx. 4), «Más»
  u **Ocultos** (no aparece en ninguna parte), arrastrando en una sola lista con separadores. El catálogo son los
  destinos nativos más las vistas del modelo (`vistas.json`) que no son subvistas: una vista nueva aparece en «Más» sin
  recompilar. Valor por defecto = el menú del dueño; para quien no es administrador, sin Homelab ni NOC en las filas
- **Preferencias por persona en HA** (`PrefsUsuario`): el cajón y Personalizar (`Diseno`) se guardan en
  `frontend/set_user_data` clave `hogar_app` de cada HA (siguen al usuario, no al teléfono). Al conectarse se bajan; si
  no hay nada en HA se suben las del teléfono
- **`./mac.sh estado`** (`asc_estado.py`, corre en el Mac): estado del procesamiento de Apple de las últimas cargas. La
  primera subida de 0.12.0 dijo «Upload succeeded» y Apple la rechazó después (**90626**: la descripción de un App
  Intent no puede contener «iPhone»; venía de la v0.11). **Correrlo tras cada `testflight`**
- Depuración: `MENU=1 ./mac.sh simulador` abre el editor (ojo: `simulador` instala el último build, correr `compilar` antes)

## v0.11.0 (2026-10-30) — el iPhone lee el Audi (instalada por devicectl; falta TestFlight)
- **`Core/AutoQ6.swift`**: tubo ELM327 por Bluetooth LE al adaptador `IOS-Vlink` (conexión pendiente + restauración de
  Core Bluetooth: se conecta solo al encender el auto, con la app cerrada). Pedidos del manifiesto (`auto.obd`), respuestas
  crudas a HA por `script.hogar_app_auto` (tipo `obd`); las decodifica stacks/otto-telemetria. GPS del viaje en segundo
  plano mientras el auto está encendido (tipo `gps` → `device_tracker.audi_q6`). 3 vueltas sin respuesta = auto apagado:
  suelta el adaptador 10 min (CarPlay o un cambio significativo de ubicación lo retoman). La primera vez busca el
  adaptador por nombre **con la app abierta** y guarda su UUID
- **`Core/AutoIntents.swift`**: acción «Audi Q6: CarPlay» para automatizaciones de Atajos (al conectar/desconectar CarPlay)
  → `binary_sensor.audi_q6_carplay` / «en marcha» al instante
- Ajustes → «Audi Q6»: interruptor, estado, último envío, «Buscar el adaptador de nuevo». Info.plist: `UIBackgroundModes`
  location + bluetooth-central, `NSBluetoothAlwaysUsageDescription`
- `mac.sh iphone`: el paso de instalación no entraba a la carpeta del proyecto (arreglado). Ojo: el «iPhone» que el Mac ve
  por USB puede ser el Otto (se presenta como iPhone para CarPlay); devicectl instala en el iPhone real por la red

## v0.10.0 (2026-10-29) — Auto (sin compilar aún: el Mac Studio no respondía por SSH)
- **Audi Q6** (`Vistas/AutoView.swift`), espejo de `/audi-q6` del web, **solo Terralta y solo para `auto.usuarios`**
  del manifiesto (hoy Ignacio: la ubicación es del dueño): grupo **«Auto»** en el Inicio (foto, %, km, estado y franja
  «Cargando») que abre la pantalla completa, y **pestaña «Auto»** en la fila 2 del menú en lugar de Wallbox (el panel
  del wallbox va al final de Auto; Wallbox pasa a «Más»). Pantalla: foto sobre su mismo fondo oscuro, carga % y
  autonomía (estimadas con el wallbox cuando el auto está apagado cargando: `sensor.audi_q6_carga_estimada`), sección
  «Cargando» (rayo que late, kW, kWh y km de la sesión, barra animada, cuánto falta para 80 % y 100 %), 6 fichas,
  **mapa de recorridos** (MapKit oscuro, Hoy | 7 días | 30 días desde el historial de `device_tracker.otto_q6`, km y
  viajes) y **gráficos** de carga y autonomía (Swift Charts en escalones, 24 h | 7 d | 30 d)
- **Caída al tocar un botón de un aviso** (0.9.1, «Limpiar» de la Roomba): el delegado de notificaciones usaba las
  versiones `async` (nonisolated) y iOS las completaba fuera del hilo principal → SIGABRT. Ahora usa las de completion
  handler y lo llama en el principal, después de mandar la acción a HA (`Core/Avisos.swift`)
- **Datos del auto con atraso** (2026-10-29 tarde: el Otto va siempre en el USB del Audi y otto-telemetria lee la
  grabación en segundo plano de Car Scanner, que escribe por bloques): con el auto encendido el estado dice de cuándo
  son los datos («Encendido · datos hace 4 min») si pasan de 2 min. Igual en el web
- **Live Activity del wallbox** con el % del auto y «80 % a las HH:MM» (`soc`, `eta80` en `WallboxAtributos.ContentState`,
  opcionales; los calcula `stacks/hogar-push` desde `auto_carga`/`auto_energia` del `resumen` del manifiesto)

## v0.9.1 (2026-10-28)
- **Dispositivos caídos, no entidades** (corrección del dueño: las entidades caídas «siempre hay y es irrelevante»):
  `DispositivosCaídos` = nodo nativo `caidos` (el web lo marca con `app_nativo` en `noc_comun.caidos_lista()`), lee el
  atributo `detalle` de `sensor.hogar_dispositivos_caidos`: qué dispositivo, de qué integración, área y hace cuánto.
  Va bajo la tarjeta de HA del resumen (Terralta) y en la sección Dispositivos (los dos sitios). Antes el markdown del
  web no se veía en la app (su visibilidad dependía de una entidad que la app no suscribía). Sin gráfico de caídos
  (web y app): la sección queda fichas + lista + Historia

## v0.9.0 (2026-10-28)
- **Add-ons de HAOS** (`AddonsLista`): arriba de la subvista `homelab-haos` (adonde lleva «Add-ons» del resumen) y en
  una hoja desde la ficha «Add-ons» de Marbella: nombre, versión instalada → disponible, en marcha / detenido, CPU y RAM
  del contenedor, Reiniciar (con confirmación) / Iniciar. Por `supervisor/api` del WebSocket, cada 15 s, **solo usuarios
  administradores** (a Antonia y Francisca les dice que no tienen permiso)
- **Paleta de climatización** (`Climatizacion` en `Componentes.swift`): ventilación (extractores, purificadores) verde
  `#34C759`, frío azul `#007AFF`, calor rojo `#FF3B30`, apagado gris; según `hvac_action` o el modo. Tiles, Favoritos,
  fichas de Ahora (A/C, Calefacción, purificador, extractor), filas de Habitaciones y termostatos
- **Inicio agrupado**: cada bloque (Ahora, Energía, Clima, Favoritos, Flujos, Habitaciones, Actividad) en una tarjeta
  `secondarySystemGroupedBackground` de esquinas 16 sobre `systemGroupedBackground`, título en negrita y 16 pt entre
  grupos (`.grupo()`; las tarjetas de adentro van en `tertiarySystemGroupedBackground`). `Seccion` se dibuja como grupo
  con `.environment(\.seccionEnGrupo, true)`
- **Fichas de alto fijo** (`Ficha.alto` = 90): toda la grilla mide lo mismo, con o sin subtítulo
- **Seguridad** en «Ahora»: cápsula con escudo, «Seguridad · Desarmada / Armada noche…» y color (verde bien, ámbar
  armando, rojo alerta o sin señal) que abre la hoja de Seguridad (antes un texto azul suelto). La alarma desarmada se
  llama «Desarmada» (antes «Apagada»)
- Capturas: `ABAJO=1 ./mac.sh simulador` abre la vista desplazada al final (`HOGAR_ABAJO`)

## v0.8.3 (2026-10-26, TestFlight)
- Sin «Encendido/Encendida/Prendida» ni «Inactivo/En espera» (como ya no decía «Apagado»): solo queda texto útil
  (brillo, velocidad, «Sonando», temperatura); la ficha sin valor muestra el nombre con más peso; tiles más bajos
- **Contraste encendido/apagado** (`Tarjeta(encendido:)`): encendido = fondo teñido con su color (18 %), apagado =
  `Color.fondoApagado` (casi blanco / casi negro) con borde fino; antes los dos tenían el mismo gris de tarjeta
- **Medidores de potencia como equipos** (encimera, horno, lavavajillas…): los W van en el círculo y el tile se pinta
  encendido desde 5 W (`Casa.consumoW` con el propio sensor)
- Capturas del simulador: con `HOGAR_LLAT` no se piden permisos de notificaciones (el diálogo tapaba la vista)

## v0.8.2 (2026-10-26, TestFlight)
- Consumo en un **círculo chico** (`CirculoConsumo`, 21 pt, arriba a la derecha del tile; en las filas de luz, junto al
  interruptor) en vez del texto; sin «Apagado/Apagada» en tiles, fichas y luces (el gris ya lo dice); fondo gris de lo
  apagado más claro (8 % en vez de 16 %)
- Precisión de cada sensor desde el registro de HA (`dp` de `list_for_display`): CPU con 2 decimales; barras del Homelab
  con los decimales del manifiesto (`dec`)

## v0.8.1 (2026-10-25, TestFlight)
- **Consumo en W de cada equipo funcionando** (pedido del dueño): el manifiesto trae `potencias` (equipo → su sensor de
  W, `ha_dashboards/potencias.py`); `Casa.consumo()` lo agrega en tiles, fichas, luces y la hoja de detalle
  («70 % · 8 W», solo «60 W» si el estado era «Encendido»)
- **Semáforo único**: verde bien, ámbar alerta, rojo alarma (antes naranja); CO₂ en tres niveles (≤ 1.000 / ≤ 1.500)
- `%` (CPU, RAM, disco) sin decimales

## v0.8.0 (2026-10-25)
- **Avisos push propios** (pedido del dueño: «HA solo como backend»): la app pide permiso de notificaciones y registra su
  token de alertas (`hogar_app_push_token`, tipo `alerta` + persona). HA manda todo por `script.hogar_aviso` → evento
  `hogar_aviso` → `stacks/hogar-push` → APNs (topic `cl.terralta.hogar`): título, texto, nivel (pasivo/activo/
  time-sensitive), agrupado por `group` o sitio y reemplazo por `tag`. Mientras ningún teléfono tenga la app registrada,
  hogar-push los reenvía a la app de HA
- **Botones en los avisos** (sismo «Apagar hall», deshumidificador): extensión `HogarAvisos` (Notification Service)
  registra la categoría de cada aviso; el botón llama `script.hogar_app_accion` del HA de origen, que emite el mismo
  `mobile_app_notification_action` de siempre
- **Energía en negro hasta desplazarse:** las vistas se arman con `VStack` y solo las de > 100 nodos (Docker) son
  perezosas (`Pila` + `\.perezoso`): los `LazyVStack` anidados dejaban sin dibujar lo que cambiaba de alto al cargar
- Iluminación (viene del web): solo fichas, con la potencia en vivo

## v0.7.10 (2026-10-25)
- **Tocar el cuerpo = detalle, tocar el ícono = acción** (pedido del dueño: el Sonos no hacía nada al tocarlo): tiles de
  pieza (viene del web: parlantes, interruptores, luces), Favoritos, mosaicos de Luces y filas de parlante. El ícono
  enciende/apaga o hace play/pausa; el resto abre los controles del parlante, la hoja de la luz o la potencia del enchufe
- **Iluminación con peso** (viene del web): kWh y costo del mes, % del depto (Marbella: de la casa), kWh por día y año
  proyectado en kWh y $ (ritmo de 30 días); barras por pieza (tocar = sus luces y su gráfico por día), por luz y hoy,
  con el % de cada una (`pct: true` en el modo barras)

## v0.7.9 (2026-10-25)
- **Energía → por habitación:** tocar una pieza abre su pop-up (el `#this.entity_id` de auto-entities no se sustituía
  y el toque no hacía nada); el pop-up suma la pestaña **Gráfico** (potencia 24 h + kWh por día de 14 días). En las donas,
  «Luces» abre la dona de cada luz (y de ahí su gráfico) y «Sin asignar» el gráfico del total: el último toque siempre
  llega a un gráfico. Lo que se toca dentro de una hoja de detalle abre otra hoja encima (antes no abría nada)
- **Iluminación** en Energía (viene del web): kWh por luz este mes y hoy (de mayor a menor, tocar = gráfico) y por día (30 d)
- **Pantalla negra al volver a una sección** (sobre todo Energía): al cambiar de pestaña, volver de una pantalla o
  cambiar de pestaña interna, el desplazamiento se acota al final real del contenido (`Desplazamiento.acotar`)
- Enlaces `url` del web (Abrir Arcane / Dockge) abren Safari; Docker: tocar «Con actualización» = actualizar ahora
  (botón MQTT → Watchtower), con confirmación
- Homelab: el UPS ya no sale como «Sección 4» en Personalizar

## v0.7.8 (2026-10-24)
- **Live Activity «Wallbox cargando»** (`Compartido/WallboxEnVivo.swift`, `WallboxAtributos`), aparte de «Consumo en
  vivo»: en Ajustes → Pantalla bloqueada cada una se activa por separado (se pueden tener las dos). hogar-push la
  enciende sola por push-to-start cuando el Wallbox pasa de 200 W por 60 s y la termina tras 5 min bajo el umbral con
  el resumen (kWh, km, costo, duración), que queda 30 min. Con la app abierta y el auto cargando la enciende la app.
  Tokens `actividad_wb` / `inicio_wb`, preferencia `wb_si` / `wb_no` por el mismo script `hogar_app_push_token`
- **Tocar otra vez la pestaña activa** del menú inferior: vuelve a la raíz de su navegación y, si ya está ahí, sube al
  comienzo (`Desplazamiento.alComienzo`, por UIKit: el scroll del centro de la pantalla)
- Homelab de Marbella: lista de **dispositivos caídos** con integración, área y hace cuánto (atributo `detalle` de
  `sensor.hogar_dispositivos_caidos`); en Terralta la lista sale del web
- Home Office con el Qingping (temperatura, humedad, CO₂) y «Ambiente · Home Office» en NAS y MS-01 (vienen del web)

## v0.7.7 (2026-10-23)
- Energía: un solo selector Depto | Total | Wallbox | Infra (Marbella: Casa | Total | Infra); Energía+ desde «Más» con las mismas pestañas
- Franja de tarifa compacta (una línea + barra fina), igual que el web
- Fichas de equipos de cada pieza (refri, freezer, horno…) abren su gráfico de consumo
- Distribución en vivo: la rama «resto» (Casa en Marbella) se calcula (antes 0 W); Marbella suma Infraestructura (Datacenter)

## v0.7.6 (2026-10-23)
- **Foto de la casa con lente redondo** (`RecorteCircular`): tras elegirla, pellizcar = zoom y arrastrar = encuadrar
  (la foto siempre cubre el círculo); se guarda lo que se ve en el lente a 512 × 512. El botón del inicio es de 42 pt
  y sin la cápsula de vidrio de iOS 26 (`sinFondoDeVidrio`), que la dejaba chica y con sombra negra
- **Homelab de Marbella en pestañas Servidor | Energía** (`VistaGenerica.pestanas(_:sitio:)`); la tarjeta nativa de
  Home Assistant solo en Servidor
- Lo marcado `solo_web` en los generadores (secciones y tarjetas) no llega a la app: el «Servidor HAOS (baremetal)»
  de Marbella (repetía la tarjeta nativa) y el enlace «Discos y protección de datos ›» del NAS (ya hay pestañas)

## v0.7.5 (2026-10-23)
- **NAS en pestañas Servidor | Discos** (`VistaGenerica.pestanas`: homelab-nas / homelab-discos, segmentado arriba):
  la hoja única era muy larga y el desplazamiento se trababa en el ventilador del chasis
- **Discos gráficos** (`DiscosNodo`, modo «discos» de hogar-fichas): ícono por disco verde (activo) o negro (en
  reposo, por serial desde `exos_discos`), temperatura en ámbar/rojo sobre su umbral, tocar = gráfico; barra de
  reposo de los Exos de 24 h. Reemplazó los gráficos de temperatura y de horas en reposo
- **Protección de datos** (`TareasNodo`, modo «tareas»): Cloud Sync · Snapshots · Servicios en fichas chicas;
  tocar despliega la lista ordenada (problemas primero) con estado y hace cuánto
- Salud del NAS: tres fichas chicas bajo «Servidor CF56-Pro»
- Sin el gesto de tres dedos (no funcionó; pedido del dueño). `historial` ya no recorta los estados a 300

## v0.7.4 (2026-10-23)
- ~~Cambio de casa con tres dedos~~ (retirado en la 0.7.5: no funcionó)
- **Habitaciones compactas:** fichas de 3 por fila (también en el inicio), una línea con temperatura · humedad ·
  💡 prendidas/total; las 12 piezas de Terralta caben en una pantalla
- NOC (web y app): sin gráficos de clientes LAN ni de latencia WAN (la barra de 24 h ya marca la latencia alta)

## v0.7.3 (2026-10-23)
- **Bienvenida al llegar** (geocerca): notificación local en el teléfono de quien llega, «Ignacio, bienvenido a
  Terralta 🏡» / «Antonia, bienvenida a Bahía Bonita 🌊» (Marbella = la casa de la playa), con la temperatura de
  adentro. No se repite si salió hace menos de 15 min (rebote del borde). El permiso se pide al vigilar las casas
- **Luces en mosaicos** de 3 por fila (tocar = encender/apagar, mantener = menú con detalle/brillo, ícono, nombre),
  botón Prender/Apagar por pieza; ~10 luces por pantalla en vez de 5
- **Íconos elegidos se mantienen**: `Casa.icono(_:)` y los tiles usan el ícono del registro antes que el fijo del web
  (la fila de luz siempre dibujaba una ampolleta)
- **Menú:** fila 1 Inicio · Piezas · **Luces** · Energía · Homelab; fila 2 **Seguridad** · Clima · Wallbox · NOC · Más
- **NOC:** tarjeta WAN nativa con la **barra de disponibilidad de 24 h** (48 bloques de 30 min, rojo = caída, ámbar =
  latencia > 85 ms), uptime y latencias, como el web. En el web y la app: CPU y RAM del switch (Terralta), sin
  «Tendencias» ni «Clientes por AP»
- **Plantillas pedidas antes de conectar** quedaban sin suscribir (fichas vacías al abrir la app directo en una vista
  web como el NOC): ahora se anotan y `conectar()` las suscribe

## v0.7.2 (2026-10-23)
- **Reconexión arreglada:** el reintento se cancelaba a sí mismo (`conectar()` cancela `reintento`, que era la tarea
  que lo corría) → «operación cancelada» en bucle con el ícono sin red hasta salir y volver a la app. Una conexión a
  medias se cierra al fallar, para que `activa()` reconecte
- **Presencia sin `device_tracker.see`** (obsoleta en HA 2026.10, se elimina en 2027.5): la geocerca llama al script
  `hogar_app_presencia` → evento → `device_tracker.hogar_app_<persona>` de plantilla (paquete Hogar,
  `stacks/ha_dashboards/hogar_paquete.py`). Mismos `entity_id` de antes
- **Tokens de la Live Activity por el script `hogar_app_push_token`**: `POST /api/events` exige administrador, así que
  los de Antonia y Francisca nunca habrían llegado a hogar-push

## v0.7.1 (2026-10-23)
- Solo iPhone también por target (`TARGETED_DEVICE_FAMILY` "1": XcodeGen ponía "1,2" y App Store Connect exigía las
  orientaciones de iPad)
- `EnVivo.arrancar` observa `Activity.activityUpdates`: la actividad que enciende hogar-push por push-to-start reporta
  su token
- Primera subida a TestFlight

## v0.6.5 (2026-10-23)
- Menú inferior, fila 2: **NOC** (`mdi:server-network`) en lugar de Energía+, que sigue en Energía → «Total» y en «Más»
- Energía: el selector Departamento | Total va al comienzo del contenido (en un `safeAreaInset` arriba montaba el título)
- Margen inferior medido del menú (alto real + aire) en la raíz **y en las pantallas empujadas** (antes solo la raíz)
- **Sensores cada 15 s**: los cambios de `sensor.*` se juntan y se aplican de una vez (`Casa.esperaSensores`); luces,
  interruptores y binary_sensor al instante; tirar para refrescar los aplica ya
- Arranque: dibuja desde la **última copia del manifiesto y las vistas** (Caches, por sitio) mientras conecta; en datos
  móviles sin VPN no prueba la IP local (2,5 s menos); `get_states` de la geocerca en segundo plano
- Pantalla: nada la mantiene encendida (`isIdleTimerDisabled = false` al volver); la cámara en vivo suelta el AVPlayer al cerrar

## v0.6.4 (2026-10-22)
- Arreglo del congelamiento al pasar a **Total + Wallbox**: los resultados del JS (series de energía) se guardaban como
  arreglo crudo de JavaScriptCore y se convertían en cada redibujo, con puntos de id nuevo cada vez (Swift Charts rehacía
  todo). Ahora se convierten una vez al calcular y solo se redibuja si cambian; `Casa.Punto` usa su fecha como id

## v0.6.3 (2026-10-22)
- **Sismógrafo** en Seguridad (los dos sitios): estado en vivo, último evento (PGA, Mercalli, duración), conteo y eventos
  de 30 días; ficha en «Ahora» mientras dura un evento; eventos en la Actividad (categoría seguridad)
- Barras con `ordenar: true` (Reparto del mes de Energía+ → Análisis) de mayor a menor, como el web

## v0.6.2 (2026-10-22)
- «Ahora» de Marbella: **Deshumidificador** (arriba la humedad de la pieza más húmeda; abajo cuántas pasan la meta del
  equipo y si está prendido) y **Estación** (WeatherFlow: temperatura y lo más relevante del momento —rayos, lluvia,
  ráfagas ≥ 30 km/h, UV ≥ 6; si no, humedad y viento—; reemplaza la ficha del pronóstico y abre todas las mediciones)
- «Total» del empalme con el auto cargando (Terralta), como el web
- Actividad: ⚙️ elige qué categorías se ven (presencia, seguridad, aperturas, movimiento, equipos, flujos, avisos). Es la
  misma configuración del web (`input_text.hogar_config_app`), compartida por todos los teléfonos
- Foto de la casa en el botón de cambio de sitio (menú → Agregar foto), guardada solo en el teléfono
- TVs: «Encendida» en la ficha (antes salía la entrada «digital_tv»); entradas con nombre legible y selector solo si hay más de una

## v0.6.1 (2026-10-22)
- **Mantener apretado** cualquier tile, ficha, luz o interruptor = el menú contextual del web: abrir detalle,
  ★ Favoritos, renombrar, cambiar ícono, mover de habitación, Siempre encendido / Crítico (interruptores) y esconder
  (`Vistas/MenuEntidad.swift`; todo va al registro de entidades de HA, igual que el web). Lo escondido se recupera en
  Ajustes → Escondidos. La ★ también está en el detalle de cada entidad
- **Favoritos** del inicio leídos del registro (etiqueta `favorito`): cambian al instante
- Interruptores «Siempre encendido» no se apagan desde la app; los críticos piden confirmación
- **TVs**: botón de encendido y selector de entrada (en el detalle, Música y favoritos); tocar la ficha de una TV la
  prende o apaga (en los parlantes sigue siendo play/pausa)
- **Consumo de una pieza** (pestañas Habitación | Ahora): la dona arma sus equipos desde las áreas de HA como el web
  (`_porAreas`: medidores W del área, luces juntas en «Luces», kWh de hoy por su sensor de energía, «Sin asignar»);
  antes salía «Sin consumo» en todo salvo la pestaña Casa

## v0.6 (2026-10-22)
- **Personalizar** (ícono de controles arriba a la derecha) en Inicio y en todas las vistas del web: reordenar,
  ocultar y volver a mostrar secciones, traer secciones de otras vistas y, dentro de cada sección, reordenar u ocultar
  sus tiles. Se guarda por sitio y vista en el teléfono (`Vistas/Diseno.swift`). **Piezas** guarda su orden en HA
  (`input_number.hogar_orden_*`): igual en el web y en todos los teléfonos
- Rendimiento (~30 % → 0–3 % de CPU en el simulador): cada entidad y plantilla en su propia caja observable (antes un
  cambio de cualquier entidad redibujaba la app), trabajo periódico pausado en pestañas ocultas y en segundo plano, JS
  con estadísticas cada 60 s, sin animaciones infinitas
- Homelab de Marbella: la tarjeta de su HA (equipo físico) como la de la VM 100 de Terralta; cada sitio solo el suyo

## v0.5 (2026-10-22)
- Menú inferior (orden del dueño): fila 1 siempre visible **Inicio · Piezas · Energía · Homelab · Seguridad**; al
  deslizar hacia arriba, fila 2 **Luces · Clima · Wallbox · Energía+ · Más** (en Marbella, Cámaras en vez de Wallbox);
  «Más» abre una hoja con el resto (NOC, Cámaras, Música, Actividad, Movimiento, Baterías, Docker, NAS, MS-01, HA, Ajustes)
- **Clima** = Clima + Aire fusionados (ambiente por pieza, historial Temperatura | Humedad | CO₂, calefacción, A/C con
  modo, preset y ventilador, purificadores con su modo y extractores); la vista web «aire» ya no se exporta a la app
- Fichas y tiles en grillas de 3+ columnas con alto fijo (antes cambiaban de alto según el texto o el estado)
- Inicio: actividad con [Eventos | Avisos] en el mismo lugar (avisos = alertas activas + avisos de 72 h)

## v0.4 (2026-10-22)
- **Menú inferior desplegable** (`Vistas/Navegacion.swift`): 5 accesos (Inicio, Piezas, Energía, Homelab, Seguridad);
  deslizando hacia arriba, la grilla con todas las secciones (Luces, Clima, Aire, Cámaras, Música, Actividad,
  Movimiento, Baterías, Wallbox, Energía+, NOC, Docker, NAS, MS-01, Home Assistant, Ajustes)
- **Geocerca** (`Core/Geocerca.swift`): llegada y salida aunque la app esté cerrada → `device_tracker.hogar_app_<persona>`
  en HA. Enrolar a la familia: `ENROLAMIENTO.md`
- **Energía**: selector Departamento (neto: canal del depto, sin wallbox ni bodega) | Total + Wallbox (Energía+)
- Gráficos: series calculadas (No medido, grupos de varios medidores), selector Hoy · Semana · Mes · Año de las vistas
  de energía, pilas sin cortarse; todo tile del «Ahora» abre su detalle; feed de actividad en el inicio
- Cambio de sitio sin «HA rechazó la sesión» (se descartaba tarde el access token del sitio anterior)

## Pantallas (fase 1)
Inicio («Ahora» + luces prendidas) · Habitaciones (fichas estilo Homey → pieza con luces regulables, termostatos, A/C,
purificador, extractor, enchufes, equipos, aperturas, parlantes y temperatura 24 h) · Energía (tarifa animada,
distribución En vivo | Hoy con Always On aparte, potencia 1 h/24 h/7 d) · Homelab (HA, NAS, MS-01 + UPS; solo Terralta)

## Compilar
Desde el LXC, por SSH al Mac Studio (`10.10.21.163`): `./mac.sh preparar` (una vez), `./mac.sh compilar` (simulador,
revisa errores), `./mac.sh iphone` (instala en el iPhone), `./mac.sh testflight`, `./mac.sh simulador` (capturas; variables TAB, VISTA, PIEZA, DETALLE, SITIO). El proyecto Xcode se genera con
XcodeGen desde `project.yml` (no se versiona el `.xcodeproj`). 

## Próximas fases
Seguridad y cámaras (alarma Ajax, timbre, UniFi Protect) · widgets de pantalla de inicio/bloqueo · Face ID al abrir · notificaciones propias (hoy siguen en la app Companion)
