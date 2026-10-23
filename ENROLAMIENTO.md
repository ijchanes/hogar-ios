# Presencia por geocerca — enrolar a la familia

## Cómo funciona
1. La app vigila una **región circular** alrededor de cada casa (centro y radio de `zone.home` de cada HA; mínimo 150 m).
2. Al cruzar el límite, **iOS despierta la app en segundo plano** —también si se cerró a la fuerza (comportamiento de iOS
   desde 7.1 para el monitoreo de regiones)— y la app llama al script `hogar_app_presencia` del HA de esa casa (`persona`, `dentro`, `lat`/`lon` y
   `precision`); el script reemite un evento que actualiza el tracker de plantilla (desde 2026-10-23: `device_tracker.see`
   está obsoleta y un usuario no administrador no puede disparar eventos directo).
3. HA actualiza **`device_tracker.hogar_app_<persona>`** (plantilla con disparador, `ha_dashboards/hogar_paquete.py`) (Ignacio → `device_tracker.hogar_app_ignacio`).
4. La autenticación es la sesión de la app (refresh token en el llavero, por sitio) y, fuera de casa, el certificado mTLS
   importado en la app. **No hay URL de webhook**: un webhook es una contraseña en la URL y el manifiesto de la app es
   público en `/local/`, así que se descartó a propósito.

La persona se reconoce sola: la app busca la `person.*` cuyo `user_id` es el usuario con que se inició sesión
(hoy las tres personas tienen usuario: Ignacio, Antonia y Francisca).

## Enrolar un teléfono (una vez por persona)
1. **Instalar la app**: con la cuenta pagada, por TestFlight (invitación por correo); con la gratuita, desde Xcode con el
   teléfono por cable (vence cada 7 días).
2. **Iniciar sesión** con el usuario de HA de esa persona (no con el de Ignacio: la geocerca reportaría a Ignacio).
3. **Ajustes de la app → Presencia → «Avisar llegada y salida»** y aceptar la ubicación **«Siempre»** con
   **Ubicación exacta** activada. Si iOS solo da «Al usar la app», cambiarlo en Ajustes de iOS → Hogar → Ubicación.
4. **Fuera de casa** (para que la salida y la llegada lleguen también por datos móviles): importar en la app
   un certificado de cliente de Cloudflare propio de ese teléfono. Existen `iPhone Ignacio 2026`, `Mac Ignacio`,
   `iPhone Antonia 2026` y `iPhone Francisca 2026` (`appdata/cloudflare-mtls/iphone-<nombre>.p12`); para cada teléfono nuevo se emite uno (procedimiento en
   `stacks/.claude/rules/cloudflare.md`: CSR local → API de Cloudflare → `.p12` con PBE-SHA1-3DES). No hace falta un
   `.mobileconfig`: la app guarda el `.p12` en su propio llavero (un perfil solo serviría para Safari).
5. Probar: Ajustes de la app → Presencia muestra «Casas vigiladas: 2» (o 1) y, tras salir y volver, el último aviso.
   En HA: `device_tracker.hogar_app_<persona>` cambia a `not_home` / `home`.

## Usar el rastreador en HA (decisión pendiente del dueño)
- **Personas**: para que la presencia de la familia lo considere, agregar `device_tracker.hogar_app_<persona>` a su
  `person.*` (HA → Ajustes → Personas). Hoy Antonia y Francisca dependen solo del Wi-Fi (`detection_time` 600 s): la
  geocerca adelanta la llegada unos minutos y marca la salida aunque el teléfono siga conectado al borde del Wi-Fi.
  No se agregó solo porque cambia la lógica de presencia (alarma por casa vacía, `sensor.personas_en_casa`).
- **Pre-enfriado** (`ha_automations/clima_terralta.py`): usa el Proximity «Terralta» sobre `device_tracker.iphone_de_ignacio`
  (GPS de la app Companion). Para usar también la geocerca de la app, sumar el tracker nuevo al Proximity.

## Límites conocidos
- iOS entrega el cruce cuando está seguro: típicamente entre segundos y un par de minutos, y necesita ~150–200 m de
  desplazamiento. En **modo de bajo consumo** o con la app de ubicación desactivada no hay eventos.
- Si la persona cierra sesión en la app, se deja de reportar (no hay token).
- Es complementario a la app Companion de HA (que sigue con sus avisos y su GPS); no la reemplaza.
