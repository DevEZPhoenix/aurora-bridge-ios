# Aurora Bridge — prototipo 0.1

Cliente iPhone independiente y puente Windows para transferir y previsualizar vídeos. No es un port oficial de Wallpaper Engine, no se vincula mediante su protocolo y no cambia el fondo de iOS. No reproduce escenas, páginas web ni paquetes de Workshop. No convierte a Live Photos en esta versión.

## Estado

Compilación Release para iPhone completada correctamente en GitHub Actions: https://github.com/DevEZPhoenix/aurora-bridge-ios/actions/runs/48458452415 . El IPA generado contiene un ejecutable arm64 y requiere firma local antes de instalarlo. Las cuatro pruebas del puente pasaron en Windows y en el ejecutor macOS. La instalación y reproducción en un iPhone 14 con iOS 27.2.1 todavía no se han probado.

## Generar el IPA desde Windows

1. Sube el contenido de esta carpeta, incluida `.github`, a un repositorio tuyo de GitHub. No subas tu colección de fondos ni credenciales.
2. En **Actions → Build iPhone IPA → Run workflow**, ejecuta la compilación. Utiliza un ejecutor macOS de GitHub; comprueba la disponibilidad y cuota de Actions de tu cuenta.
3. Cuando termine correctamente, descarga el artefacto `AuroraBridge-unsigned-ipa` y extrae `AuroraBridge-unsigned.ipa`.
4. Ese IPA aún necesita firma. Instala AltStore Classic usando AltServer para Windows según su guía oficial: https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
5. En AltStore Classic, importa el IPA desde **My Apps → +**. La firma se realiza con tu cuenta de Apple. Introduce las credenciales únicamente en el programa de instalación; no las añadas al proyecto ni a GitHub.
6. Habilita el modo de desarrollador y confía en el perfil cuando iOS lo solicite. Con cuenta gratuita, renueva la firma antes de siete días desde su emisión. La caducidad no se programa en el código de Aurora Bridge.

Las versiones de AltServer y iOS pueden cambiar. Su instalación y firma en iOS 27.2.1 aún no se han probado aquí.

## Conectar Windows con el iPhone

Necesitas Python 3.11 o posterior. En PowerShell, desde esta carpeta:

```powershell
ipconfig
py -3.13 bridge/bridge.py --folder "C:\ruta\a\tus\videos" --host 192.168.1.20
```

Sustituye la carpeta y la IPv4 por las tuyas. Usa `py -3` si tienes otra versión compatible. Elige una carpeta que contenga únicamente los vídeos que deseas compartir. También puedes elegir una carpeta de contenido de Wallpaper Engine: solo aparecerán los archivos MP4, MOV o M4V encontrados; los fondos de escenas no se convierten automáticamente.

El puente muestra una dirección y un código aleatorio, que cambia al reiniciarlo. Introduce ambos en **Mi PC** dentro de Aurora Bridge. Conecta ambos dispositivos a la misma Wi-Fi privada y permite Python en el firewall para esa red si Windows lo solicita. Descarga un vídeo y ábrelo en **Mi biblioteca**. También puedes importarlo desde Archivos sin usar el puente. Desliza una fila para borrar una descarga; el reproductor permite compartir el archivo.

Se recomienda H.264 o HEVC; la extensión por sí sola no garantiza que el códec sea compatible. Máximo 1 GB por vídeo. El reproductor comienza silenciado y reproduce en bucle mientras la app está abierta.

## Red y datos

El puente sirve solo los formatos de vídeo indicados, exige un código en cada solicitud y no implementa subidas. Usa HTTP sin cifrado para transferencias locales: úsalo solo en una red privada de confianza, sin abrir puertos del router. La app limita la dirección introducida a una IPv4 privada. El permiso ATS permite HTTP; no hay servicios externos configurados en la app. El código se mantiene en memoria y no se guarda en las preferencias. Los vídeos descargados permanecen en el almacenamiento de la app hasta borrarlos o desinstalarla. Detén el puente con Ctrl+C cuando termines.

## Pruebas

```powershell
py -3.13 -m unittest discover -s bridge -v
```

Comprueba autenticación, catálogo, transferencia exacta, actualización de archivos y rechazo de rutas ajenas al protocolo. Los datos de prueba no son un vídeo real. Las pruebas no validan el reproductor iOS ni sustituyen la compilación con Xcode y la prueba en el iPhone.

## Siguiente hito

Compilar, instalar, transferir un vídeo H.264 real y verificar reproducción, permisos de red y renovación de firma en el iPhone del usuario. La conversión a Live Photo y la interoperabilidad con Wallpaper Engine requieren trabajo adicional.
