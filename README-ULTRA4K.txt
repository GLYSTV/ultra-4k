# ULTRA4K PREMIUM

Aplicación Android / Android TV / Google TV con interfaz premium en negro, verde biche y blanco.

## Archivos principales
- `index.html`: renovación visual integral premium; mantiene la lógica, navegación, listas, favoritos, historial, perfiles, ajustes y controles existentes.
- `capacitor.config.json`: nombre ULTRA4K y `appId` com.ultra4k.app (antes com.glystv.app: al cambiarlo Android lo trata como una app nueva; hay que instalarla una vez y desinstalar la anterior).
- `build-ultra4k.sh`: genera el proyecto Android y conserva los motores de reproducción integrados.
- `patch_tv.py`: registra la etiqueta y el launcher de Android TV / Google TV.
- `glystv-res.zip`, `icon.png`, `banner.png`, `banner-hd.png`: recursos gráficos de la aplicación y launcher.
- `.github/workflows/build.yml`: compilación automática de APK mediante GitHub Actions.

## Funciones conservadas según el código del proyecto
- Inicio de sesión por servidor y carga manual de listas M3U.
- TV en vivo, películas, series, categorías y búsqueda.
- Favoritos, historial, continuar viendo y perfiles.
- Configuración, modo infantil y bloqueo de contenido mediante PIN.
- Control remoto con foco visible para navegación Android TV / Google TV.
- Reproductor ExoPlayer (Media3 + FFmpeg) y VLC (libVLC), con selección automática o manual del motor.
- Opciones de audio, subtítulos, relación de aspecto, velocidad, saltos y reanudación disponibles según el reproductor.

## Compilar
1. Sube los archivos del proyecto conservando sus rutas al repositorio GitHub.
2. Ejecuta el workflow `Build ULTRA4K Android` desde Actions o realiza un push a `main`.
3. Descarga el APK generado en la publicación `apk-<número de ejecución>`.

Nota: esta entrega actualiza el diseño visual y documentación; no reemplaza servicios del proveedor, credenciales, URLs ni contenido de las listas. La compilación final debe ejecutarse en GitHub Actions para verificar el entorno Android completo.

## Novedades (v22)
- Foco/selección visible con el control: el elemento enfocado se pinta en verde lima claro con texto oscuro y aro blanco (antes quedaba negro sobre negro).
- Buscadores siempre visibles en modo TV: "Buscar carpeta…" arriba de las categorías y "Buscar…" arriba del contenido. OK sobre el campo abre el teclado; ABAJO vuelve a la lista. Menú/Amarillo salta al buscador.
- Actualización automática: la app consulta la última publicación de GitHub (tag `apk-N`), y si N es mayor que su número de compilación ofrece descargar e instalar el APK. También hay "Actualizar aplicación → Buscar" en Ajustes.
- Seguridad: index.html va cifrado dentro del APK (tools/protect.mjs), sin backups de Android, sin menú contextual/atajos de inspección, y el APK de actualización solo se descarga de GitHub y debe ser de la misma app.

## Pasos únicos para que las actualizaciones funcionen
1. Crear UNA llave de firma y guardarla (si la pierdes, nadie podrá actualizar sin desinstalar):
   keytool -genkeypair -v -keystore ultra4k.jks -alias ultra4k -keyalg RSA -keysize 2048 -validity 36500
2. En GitHub → Settings → Secrets and variables → Actions, crear:
   KEYSTORE_BASE64 (base64 -w0 ultra4k.jks), KEYSTORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD
3. Ejecutar el workflow. Cada ejecución sube un número (apk-N); la app instalada avisa cuando exista uno mayor.
4. La primera vez, quien tenga instalada una versión anterior (firmada con otra llave) debe desinstalarla una vez.
5. En el equipo, Android pedirá activar "Instalar apps desconocidas" para ULTRA4K la primera vez que se actualice.
Compilación local: BUILD_NUMBER=<n> KEYSTORE_FILE=... KEYSTORE_PASSWORD=... KEY_ALIAS=... KEY_PASSWORD=... bash build-ultra4k.sh  (salida: dist/ULTRA4K.apk)

## Novedades traídas de GLYSTV-PRO
- Opciones del reproductor → "Buffer": Rápido / Normal / Estable. Se guarda y se aplica en la siguiente reproducción.
  Ultra 2/20 s (32 MB), Normal 15/50 s (40 MB), Estable 20/60 s (48 MB, respeta el tope de memoria). Sin búfer hacia atrás.
- Reproductor: si el decodificador por hardware falla, prueba otro automáticamente (HEVC, VP9, AV1…).
- Inicio de sesión: botón "↔ Mover QR" para poner el QR a la izquierda o a la derecha (se recuerda).
- Películas y Series: al escribir 2 o más letras en la lupa se busca en TODO el catálogo, no solo en la carpeta abierta.
  Al borrar el texto o cerrar la lupa se vuelve a la carpeta que estaba abierta.

## Novedades (v23 — estabilidad y seguridad)
- Tiempo máximo en las peticiones (login, canales, películas/series y buscador de actualizaciones): si el servidor no responde ya no se queda cargando; muestra un aviso.
- PIN: ahora se guarda con SHA-256 (antes un hash muy simple). Los PIN ya creados siguen funcionando y se convierten solos la primera vez que se usan. Nota: un PIN de 4 números protege contra niños, no contra alguien con acceso técnico al equipo.
- Limpieza del repositorio: se quitaron archivos que la compilación no usa (build-android.sh, build-glystv.sh, README-GLYSTVULTRA.txt y las fuentes repetidas de la raíz; la compilación usa la carpeta fonts/).

## Novedades (v24 — MPV como tercer reproductor)
- Cadena automática: ExoPlayer → VLC → MPV (libmpv). Si ExoPlayer no puede, abre VLC; si VLC tampoco, abre MPV con el mismo contenido.
- Ajustes → Motor de reproducción: Automático · VLC · MPV · ExoPlayer (se elige a mano).
- MPV se carga por reflexión: si no está en la APK, la app sigue funcionando con ExoPlayer y VLC.
- Controles en MPV: OK pausa, izquierda/derecha ±10 s, arriba audio, abajo subtítulos, MENÚ aspecto.
- Requisitos: minSdk 26 (Android 8.0+) y Android SDK 36 (el workflow lo instala). La APK crece.
- Respaldo de compilación: si compilar con MPV falla, el script restaura los archivos de Gradle y compila sin MPV (ExoPlayer + VLC); al final dice si la APK incluye MPV o no.
- Limitación: cuando se abre MPV, no sigue la cola de capítulos (siguiente episodio); es el último respaldo.


CAMBIOS DE PANTALLA COMPLETA Y MARCA PREMIUM
- Android: MainActivity activa modo inmersivo al abrir y al recuperar el foco; oculta hora, señal, batería y navegación del sistema.
- Interfaz: marca ULTRA4K con acabado metálico plateado/verde, relieve visual y leyenda PREMIUM de cinco estrellas.
- El nombre de paquete, la lógica IPTV, los reproductores y el flujo de compilación se conservan.

## Novedades (v23)
- Paleta: se eliminaron los tonos morado, gris azulado y blanco puro. Todo (intro, login, inicio, listas, pestañas, botones del reproductor web y nativo ExoPlayer/VLC, tema de Android y splash) usa negro-verde, verde biche y crema lima.
- Sesión: si hay datos guardados ("Recordarme"), al volver a la app NO se muestra el login; el intro se mantiene hasta entrar solo. Un fallo de internet ya no borra los datos guardados (solo se borran si la clave es incorrecta).
- Íconos: icon.png, banner.png, banner-hd.png y los íconos del launcher (glystv-res.zip) se rehicieron en negro-verde con "ULTRA" crema y "4K" verde biche, igual que la app. Fondo del ícono adaptativo: #07100A.


## Novedades (v25 — identificación de formato para Media3)
- El reproductor ahora declara MIME HLS para URLs `.m3u8`, DASH para `.mpd` y MPEG-TS para `.ts` o rutas terminadas en `/ts`.
- Los enlaces opacos como `/play/ID` no se fuerzan a un formato: Media3 conserva su detección automática para evitar clasificaciones incorrectas.
- La mejora se aplica al reproductor principal y al reproductor nativo integrado. VLC/MPV conservan sus rutas de respaldo.
- No se cambia el nombre visible, número de paquete ni configuración/secretos de firma.
- MPV sigue siendo opcional: el workflow/script informa si `libmpv.so` quedó dentro del APK.

Nota de validación: el ZIP contiene el código fuente y el workflow de compilación. Para obtener un APK de actualización válido debe ejecutarse GitHub Actions con los cuatro secretos de firma originales de ULTRA4K.


## Novedades (v26 — audio igual que GLYSTV-PRO)
- Problema: algunos canales salían sin voz. Causa: ULTRA4K usaba Media3 1.4.1 + FFmpeg 1.4.1, y si la compilación fallaba el script quitaba el decodificador FFmpeg en silencio.
- Ahora: Media3 1.9.0 (todas las librerías alineadas), FFmpeg 1.9.0+1, libVLC 3.7.6, desugaring y SDK 36 obligatorios, igual que GLYSTV-PRO.
- La compilación FALLA si el APK no trae FFmpeg, VLC y MPV (antes generaba un APK incompleto sin avisar).
- ExoPlayer usa el mismo User-Agent que GLYSTV-PRO (VLC) en lugar de Chrome móvil.
- Si un canal trae audio que ExoPlayer no puede decodificar (se vería mudo sin error), se abre VLC automáticamente.


## Novedades (v27 — formato .m3u8 / .ts con memoria por servidor, traído de GLYSTV-PRO)
- La app recuerda por servidor qué formato funciona mejor en TV en vivo (.m3u8 o .ts) y lo usa primero la próxima vez.
- Se guarda solo cuando el reproductor web logra reproducir un canal, o cuando eliges a mano un formato en Opciones → "Formato de respaldo" (aparece "★ guardado" y un aviso).
- En Android (ExoPlayer nativo) el formato guardado se usa en la vista previa, en pantalla completa y en la cola de canales ▲ ▼. Si falla, siguen los reintentos automáticos de siempre (otro agente, .m3u8, .ts, VLC, MPV).
- Los favoritos, historial y progreso no cambian: el enlace guardado del canal sigue igual; solo cambia el enlace con el que se reproduce.
- No se cambió la lógica de inicio de sesión, el nombre del paquete ni la firma.


## Novedades (v28 — canales sin audio al entrar)
- Problema: en algunos canales el audio no salía la primera vez; había que salir y volver a entrar (entonces abría VLC y sí sonaba).
- Causa: la revisión de audio solo se hacía en pantalla completa; si el problema se detectaba en la vista previa, se ignoraba.
- Ahora: se detecta también en la vista previa y se recuerda; al pasar a pantalla completa se abre VLC solo (sin salir y volver). Además se revisa de nuevo al entrar y a los 2 segundos.
- Cambio en build-ultra4k.sh (NativePlayerPlugin). Hay que compilar de nuevo la APK.


## Novedades (v26 — reconexión de canales en vivo)
- Reproductor integrado (vista previa y pantalla completa): si el servidor corta el canal o se cae la red, reconecta solo (hasta 60 veces, con espera creciente de 1 a 5 s) en vez de quedarse en "Error de reproductor".
- Reproductor ExoPlayer a pantalla completa: ante errores de red en canales en vivo reconecta (hasta 20 veces) antes de pasar a VLC/MPV.
