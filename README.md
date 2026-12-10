# Aurora Bridge — prototipo 0.2

Cliente iPhone independiente y puente Windows para transferir y previsualizar vídeos. No es un port oficial de Wallpaper Engine, no se vincula mediante su protocolo y no cambia el fondo de iOS. No reproduce escenas, páginas web ni paquetes de Workshop. No convierte a Live Photos en esta versión.

## Estado

La versión 0.2 incorpora interfaz oscura con botones azules, pestañas Fondos / Playlist / Añadir, miniaturas, nombres de vídeos, detección Bonjour del puente y emparejamiento mediante PIN de cuatro dígitos. Las playlists se guardan y reproducen en orden dentro de la app. La instalación y reproducción en un iPhone 14 con iOS 27.2.1 requieren prueba en el dispositivo. El IPA necesita firma local antes de instalarse.

Compilación 0.2 para iPhone y simulador: https://github.com/DevEZPhoenix/aurora-bridge-ios/actions/runs/48460397737 . IPA verificado como ZIP válido, ejecutable arm64 y versión interna 0.2.0. Ocho pruebas del puente pasaron en Windows y macOS. La detección Bonjour entre el PC y el iPhone y la reproducción real requieren validación en tus dispositivos.

## Generar el IPA desde Windows

1. Sube el contenido de esta carpeta, incluida `.github`, a un repositorio tuyo de GitHub. No subas tu colección de fondos ni credenciales.
2. En **Actions → Build iPhone IPA → Run workflow**, ejecuta la compilación. Utiliza un ejecutor macOS de GitHub; comprueba la disponibilidad y cuota de Actions de tu cuenta.
3. Cuando termine correctamente, descarga el artefacto `AuroraBridge-unsigned-ipa` y extrae `AuroraBridge-unsigned.ipa`.
4. Ese IPA aún necesita firma. Instala AltStore Classic usando AltServer para Windows según su guía oficial: https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
5. En AltStore Classic, importa el IPA desde **My Apps → +**. La firma se realiza con tu cuenta de Apple. Introduce las credenciales únicamente en el programa de instalación; no las añadas al proyecto ni a GitHub.
6. Habilita el modo de desarrollador y confía en el perfil cuando iOS lo solicite. Con cuenta gratuita, renueva la firma antes de siete días desde su emisión. La caducidad no se programa en el código de Aurora Bridge.

Las versiones de AltServer y iOS pueden cambiar. Su instalación y firma en iOS 27.2.1 aún no se han probado aquí.

## Conectar Windows con el iPhone

Necesitas Python 3.11 o posterior. Para habilitar la detección automática, instala la dependencia opcional. En PowerShell, desde esta carpeta:

También puedes hacer doble clic en `bridge/Instalar-deteccion.cmd` una vez y después en `bridge/Iniciar.cmd`. Este último abre el selector de carpeta y muestra el PIN. Mantén la ventana abierta mientras transfieres vídeos.

```powershell
py -3 -m pip install -r bridge/requirements.txt
powershell -NoProfile -ExecutionPolicy Bypass -File bridge/Start-Bridge.ps1
```

El iniciador permite elegir una carpeta y la conexión de red del PC. La opción Bypass solo se aplica a este proceso, no cambia la política permanente de Windows. También puedes iniciar el puente manualmente, sin el selector:

```powershell
ipconfig
py -3.13 bridge/bridge.py --folder "C:\ruta\a\tus\videos" --host 192.168.1.20
```

Sustituye la carpeta y la IPv4 por las tuyas. Usa `py -3` si tienes otra versión compatible. Elige una carpeta que contenga únicamente los vídeos que deseas compartir. También puedes elegir una carpeta de contenido de Wallpaper Engine: solo aparecerán los archivos MP4, MOV o M4V encontrados; los fondos de escenas no se convierten automáticamente.

El puente muestra una dirección y un PIN aleatorio de cuatro dígitos, válido por diez minutos. Conecta ambos dispositivos a la misma Wi-Fi privada y permite Python en el firewall para esa red si Windows lo solicita. En el iPhone: **Añadir → Vincular con el PC → selecciona el equipo → escribe el PIN → Vincular equipo**. Si no aparece, usa **Añadir PC por dirección IP** e introduce la dirección completa que muestra el puente. El PIN corresponde a Aurora Bridge, no al menú móvil de Wallpaper Engine.

Descarga un vídeo y ábrelo en **Fondos**. Mantén pulsada una miniatura para compartir, eliminar o añadir a Playlist. En **Playlist**, marca los vídeos en el orden deseado y pulsa Reproducir. La secuencia se repite dentro de la app. También puedes importar archivos sin conectar el PC.

Se recomienda H.264 o HEVC; la extensión por sí sola no garantiza que el códec sea compatible. Máximo 1 GB por vídeo. El reproductor comienza silenciado y reproduce en bucle mientras la app está abierta.

## Red y datos

El puente sirve solo los formatos de vídeo indicados y no implementa subidas. El PIN se intercambia por un token aleatorio; cinco PIN incorrectos en un minuto bloquean temporalmente nuevos intentos. Usa HTTP sin cifrado para transferencias locales: úsalo solo en una red privada de confianza, sin abrir puertos del router. La app limita la dirección introducida a una IPv4 privada. El permiso ATS permite HTTP; no hay servicios externos configurados en la app. El token se mantiene en memoria y no se guarda en las preferencias. Los vídeos descargados permanecen en el almacenamiento de la app hasta borrarlos o desinstalarla. Detén el puente con Ctrl+C cuando termines. Si caducó el PIN o quieres revocar la sesión actual, reinicia el puente.

## Pruebas

```powershell
py -3.13 -m unittest discover -s bridge -v
```

Ocho pruebas comprueban autenticación, catálogo, transferencia exacta, actualización de archivos, rechazo de rutas ajenas al protocolo, emparejamiento, caducidad y limitación de intentos. Los datos de prueba no son un vídeo real. Las pruebas no validan el reproductor iOS ni sustituyen la prueba en el iPhone. El flujo de GitHub también compila para simulador y captura la interfaz; la vista del PIN utiliza un PC ficticio solo en Debug para revisar el diseño. Esa captura no demuestra una conexión real.

## Siguiente hito

Compilar, instalar, transferir un vídeo H.264 real y verificar reproducción, permisos de red y renovación de firma en el iPhone del usuario. La conversión a Live Photo y la interoperabilidad con Wallpaper Engine requieren trabajo adicional.
