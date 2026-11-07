# Paridad Hogar web ↔ app iOS

Generado 2026-11-05 11:24 con `python3 hogar_app_vistas.py paridad`.
La app dibuja las MISMAS tarjetas del web (vistas.json); lo «sin soporte» se ve en la app como un aviso.

## Terralta: 14 vistas · 43 pop-ups · 1169 tarjetas · 2 sin soporte · 462 entidades

| Vista / pop-up | Tarjetas | Tipos | Sin soporte |
|---|---|---|---|
| vista inicio | 63 | ficha 39, cab 8, nativo 5, grid 5, act 2 | — |
| vista energia-plus | 53 | graf 36, cab 4, hf 3, ficha 3, tabs 2 | — |
| vista energia-plus-wallbox | 36 | graf 26, hf 3, cab 2, tabs 2, secciones 1 | — |
| vista energia-plus-infra | 21 | graf 13, hf 5, secciones 1, cab 1, tabs 1 | — |
| vista homelab | 15 | ficha 9, cab 2, hf 2, secciones 1, nativo 1 | — |
| vista homelab-nas | 52 | ficha 30, graf 10, cab 4, tabs 3, hf 2 | — |
| vista homelab-discos | 46 | graf 36, cab 3, hf 3, ficha 3, secciones 1 | — |
| vista homelab-haos | 17 | ficha 9, cab 3, secciones 1, graf 1, grid 1 | — |
| vista homelab-energia | 13 | ficha 8, cab 2, graf 2, secciones 1 | — |
| vista docker | 143 | graf 111, ficha 25, cab 4, hf 2, secciones 1 | — |
| vista noc | 62 | graf 32, ficha 15, log 9, cab 3, hf 2 | — |
| vista habitaciones | 4 | cab 2, nativo 2 | — |
| vista energia | 29 | graf 10, ficha 7, cab 4, secciones 1, grid 1 | — |
| vista seguridad | 50 | tile 22, act 10, cam 6, cab 5, ficha 4 | — |
| pop-up #input_number.hogar_orden_living | 27 | tile 11, grid 5, ficha 4, cab 3, act 2 | — |
| pop-up #input_number.hogar_orden_master | 43 | tile 18, ficha 9, grid 6, cab 4, act 3 | — |
| pop-up #input_number.hogar_orden_cocina | 25 | tile 12, ficha 4, grid 4, cab 2, pila 1 | — |
| pop-up #input_number.hogar_orden_logia | 14 | tile 5, grid 4, cab 2, pila 1, chips 1 | — |
| pop-up #input_number.hogar_orden_antonia | 22 | tile 9, grid 5, ficha 3, cab 3, pila 1 | — |
| pop-up #input_number.hogar_orden_home_office | 20 | tile 6, ficha 5, grid 4, cab 2, pila 1 | — |
| pop-up #input_number.hogar_orden_salita | 15 | tile 6, grid 4, cab 2, pila 1, chips 1 | — |
| pop-up #input_number.hogar_orden_hall | 16 | tile 7, grid 3, ficha 2, pila 1, chips 1 | — |
| pop-up #input_number.hogar_orden_visitas | 17 | tile 8, grid 4, cab 2, pila 1, chips 1 | — |
| pop-up #input_number.hogar_orden_bano_visitas | 13 | grid 4, tile 4, cab 2, pila 1, chips 1 | — |
| pop-up #input_number.hogar_orden_terraza | 13 | grid 4, tile 4, cab 2, pila 1, chips 1 | — |
| pop-up #input_number.hogar_orden_estacionamientos | 16 | cab 3, grid 3, tile 3, ficha 2, cam 2 | — |
| pop-up #popup_luces | 75 | tile 49, grid 13, cab 12, pila 1 | — |
| pop-up #popup_musica | 13 | media 7, cab 2, pila 1, auto 1, ficha 1 | — |
| pop-up #popup_orden | 8 | nd 2, pila 1, auto 1, grid 1, ficha 1 | action |
| pop-up #popup_clima_casa | 4 | pila 1, grid 1, botones 1, graf 1 | — |
| pop-up #popup_ventanas | 4 | pila 1, auto 1, ficha 1, md 1 | — |
| pop-up #popup_alarma | 3 | pila 1, tile 1, md 1 | — |
| pop-up #popup_energia | 9 | ficha 3, grid 2, pila 1, hf 1, graf 1 | — |
| pop-up #popup_homelab | 16 | ficha 9, grid 4, tile 2, pila 1 | — |
| pop-up #popup_mas | 19 | ficha 14, cab 2, grid 2, pila 1 | — |
| pop-up #popup_config | 1 | pila 1 | — |
| pop-up #popup_sonando | 5 | pila 1, cab 1, auto 1, media 1, ficha 1 | — |
| pop-up #popup_movimiento | 3 | pila 1, auto 1, ficha 1 | — |
| pop-up #popup_baterias | 3 | pila 1, auto 1, ficha 1 | — |
| pop-up #popup_energia_piezas | 6 | hf 2, pila 1, tabs 1, grid 1, tile 1 | — |
| pop-up #popup_alertas | 3 | pila 1, nativo 1, md 1 | — |
| pop-up #sensor.hogar_potencia_living | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_master | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_cocina | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_logia | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_antonia | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_home_office | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_sala_de_estar | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_hall | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_visitas | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_bano_visitas | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_terraza | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_estacionamientos | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #popup_aire | 4 | pila 1, auto 1, tile 1, md 1 | — |
| pop-up #popup_calefaccion | 4 | pila 1, auto 1, tile 1, md 1 | — |
| pop-up #popup_wallbox | 17 | graf 8, hf 2, tile 2, tabs 2, pila 1 | — |
| pop-up #popup_clima | 7 | tile 4, pila 1, grid 1, md 1 | — |

## Marbella: 9 vistas · 33 pop-ups · 688 tarjetas · 2 sin soporte · 289 entidades

| Vista / pop-up | Tarjetas | Tipos | Sin soporte |
|---|---|---|---|
| vista inicio | 52 | ficha 28, cab 8, nativo 5, grid 5, act 2 | — |
| vista energia-plus | 34 | graf 20, cab 4, hf 3, fechas 2, secciones 1 | — |
| vista energia-plus-infra | 21 | graf 17, secciones 1, cab 1, hf 1, tabs 1 | — |
| vista homelab | 20 | ficha 10, cab 4, graf 2, secciones 1, grid 1 | — |
| vista homelab-energia | 13 | ficha 8, cab 2, graf 2, secciones 1 | — |
| vista noc | 31 | graf 16, ficha 5, log 5, cab 2, hf 2 | — |
| vista habitaciones | 4 | cab 2, nativo 2 | — |
| vista energia | 27 | graf 9, ficha 6, cab 4, secciones 1, grid 1 | — |
| vista seguridad | 68 | tile 31, act 20, cab 5, cam 5, ficha 4 | — |
| pop-up #input_number.hogar_orden_living | 25 | tile 10, ficha 5, grid 4, act 2, cab 2 | — |
| pop-up #input_number.hogar_orden_master | 30 | tile 12, ficha 7, grid 4, act 3, cab 2 | — |
| pop-up #input_number.hogar_orden_antonia | 22 | ficha 6, tile 6, grid 4, act 2, cab 2 | — |
| pop-up #input_number.hogar_orden_visitas | 21 | tile 7, ficha 5, grid 4, cab 2, pila 1 | — |
| pop-up #input_number.hogar_orden_cocina | 25 | tile 8, ficha 5, act 4, grid 4, cab 2 | — |
| pop-up #input_number.hogar_orden_hall | 21 | tile 8, ficha 4, grid 4, cab 2, pila 1 | — |
| pop-up #input_number.hogar_orden_logia | 19 | tile 6, grid 4, ficha 3, act 2, cab 2 | — |
| pop-up #input_number.hogar_orden_terraza | 26 | tile 9, ficha 6, grid 4, act 3, cab 2 | — |
| pop-up #input_number.hogar_orden_bodega | 6 | pila 1, chips 1, ficha 1, act 1, cab 1 | — |
| pop-up #popup_luces | 53 | tile 35, grid 9, cab 8, pila 1 | — |
| pop-up #popup_musica | 6 | media 3, pila 1, cab 1, grid 1 | — |
| pop-up #popup_orden | 8 | nd 2, pila 1, auto 1, grid 1, ficha 1 | action |
| pop-up #popup_clima_casa | 4 | pila 1, grid 1, botones 1, graf 1 | — |
| pop-up #popup_ventanas | 4 | pila 1, auto 1, ficha 1, md 1 | — |
| pop-up #popup_alarma | 3 | pila 1, tile 1, md 1 | — |
| pop-up #popup_energia | 9 | ficha 3, grid 2, pila 1, hf 1, graf 1 | — |
| pop-up #popup_homelab | 13 | ficha 6, grid 4, tile 2, pila 1 | — |
| pop-up #popup_mas | 18 | ficha 13, cab 2, grid 2, pila 1 | — |
| pop-up #popup_config | 1 | pila 1 | — |
| pop-up #popup_sonando | 5 | pila 1, cab 1, auto 1, media 1, ficha 1 | — |
| pop-up #popup_movimiento | 3 | pila 1, auto 1, ficha 1 | — |
| pop-up #popup_baterias | 3 | pila 1, auto 1, ficha 1 | — |
| pop-up #popup_energia_piezas | 6 | hf 2, pila 1, tabs 1, grid 1, tile 1 | — |
| pop-up #popup_alertas | 3 | pila 1, nativo 1, md 1 | — |
| pop-up #sensor.hogar_potencia_living | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_master | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_antonia | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_visitas | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_cocina | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_hall | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_logia | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #sensor.hogar_potencia_terraza | 10 | hf 3, pila 2, graf 2, tabs 1, grid 1 | — |
| pop-up #popup_calefaccion | 4 | pila 1, auto 1, tile 1, md 1 | — |

## Tipos soportados

| Nodo | En la app |
|---|---|
| `fechas` | Selector de período (Hoy · Semana · Mes · Año) |
| `cab` | Encabezado (con navegación y sub-botones) |
| `grid` | Grilla |
| `pila` | Pila vertical |
| `ficha` | Ficha mushroom (plantillas en HA) |
| `chips` | Chips |
| `tile` | Tile con controles |
| `hf` | hogar-fichas (barras, dona, columnas, flujo, estado, unifi, KPI; JS en JavaScriptCore) |
| `graf` | Gráfico (Swift Charts, estadísticas del recorder) |
| `tabs` | Pestañas |
| `periodo` | Gráfico con rango |
| `md` | Markdown (plantilla) |
| `log` | Registro |
| `act` | Actividad |
| `sel` | Selector |
| `media` | Reproductor |
| `cam` | Cámara |
| `botones` | Botones |
| `auto` | auto-entities (plantilla Jinja) |
| `secciones` | Secciones del inicio |
| `nativo` | Tarjeta nativa de la app |
