# Aurora Bridge — prototipo 0.3

Cliente iPhone independiente con conexión directa experimental a Wallpaper Engine de Windows mediante su PIN real. Recibe paquetes y extrae vídeos de los paquetes PKGM0014. No es un producto oficial, no incorpora el motor de escenas de Wallpaper Engine y no cambia el fondo del sistema iOS.

## Estado y pruebas

- La app oficial Android funciona en BlueStacks Android 11: emparejamiento con el PIN real y recepción de un fondo comprobados.
- Un cliente de prueba independiente obtuvo `AuthOK` de Wallpaper Engine 2.8.42 y recibió un paquete de 30.378.356 bytes. La opción Alto rendimiento incluyó un MP4 de 30.142.303 bytes en un paquete PKGM0014.
- La app 0.3 implementa ese intercambio en Swift con Network, Security y CommonCrypto. Las pruebas nativas usan un servidor local sintético y verifican cifrado, fragmentación TCP, dos transferencias seguidas y extracción exacta del vídeo.
- La conexión y reproducción en el iPhone físico todavía requieren validación. La prueba del cliente de Windows no equivale a una prueba del IPA en iOS.
- El puente de vídeos 0.2 permanece como alternativa y sus ocho pruebas siguen pasando.

Compilación 0.3 verificada: https://github.com/DevEZPhoenix/aurora-bridge-ios/actions/runs/48464913125 (commit `4ad5866`). Pasaron las pruebas del puente y del protocolo nativo, y las compilaciones para iPhone y simulador. IPA arm64, versión 0.3.0, mínimo iOS 17. Sideloadly confirmó la instalación en el iPhone conectado con iOS 27.2.1 y un perfil de siete días. La conexión y reproducción en ese iPhone quedan pendientes de la prueba manual.

## Conexión directa con Wallpaper Engine

1. Conecta PC e iPhone a la misma red Wi-Fi privada.
2. En Wallpaper Engine: **Dispositivo → Conectar otro dispositivo**.
3. En Aurora: **Añadir → Vincular con el PC**. Escribe la IPv4 privada del PC (solo la IP, sin puerto) y el PIN que muestra Wallpaper Engine.
4. Tras conectar, en Windows haz clic derecho en un fondo → **Enviar a dispositivo móvil → Aurora iPhone**.
5. Para escenas selecciona **Alto rendimiento**, que prerenderiza el fondo en Windows. Al recibir un vídeo compatible aparecerá en **Fondos**. La conversión puede tardar varios minutos.
6. Mantén Aurora en primer plano durante el envío. Al pasarla a segundo plano la sesión se cierra; para volver a conectar genera un PIN nuevo.

La detección automática del PC por el protocolo oficial todavía no está implementada: utiliza su IPv4. El cliente solicita autorización por PIN en cada sesión y no guarda credenciales de emparejamiento. Wallpaper Engine puede conservar entradas antiguas de Aurora en su lista de dispositivos; puedes retirarlas desde esa lista.

Los paquetes de escenas dinámicas, los formatos distintos de PKGM0014 y los vídeos cuyo códec iOS no admita se conservan para compartir desde la pantalla de conexión. No se ejecutan scripts ni se renderizan escenas. El contenido interactivo (relojes, respuesta al audio, propiedades en tiempo real) se pierde al prerenderizar. Límite de 1 GB por paquete; la extracción necesita espacio adicional para el vídeo.

La conexión directa utiliza TCP 7889 y el cifrado del protocolo móvil observado (RSA-OAEP y AES-CBC). Es interoperabilidad experimental para la red privada del usuario, sin servicio remoto, búsqueda de PIN ni conexión con cuentas de Steam. El código fuente de terceros y los fondos utilizados en la prueba no se distribuyen con el proyecto.

## Generar el IPA desde Windows

1. Sube el contenido de esta carpeta, incluida `.github`, a un repositorio tuyo de GitHub. No subas tu colección de fondos ni credenciales.
2. En **Actions → Build iPhone IPA → Run workflow**, ejecuta la compilación. Utiliza un ejecutor macOS de GitHub; comprueba la disponibilidad y cuota de Actions de tu cuenta.
3. Cuando termine correctamente, descarga el artefacto `AuroraBridge-unsigned-ipa` y extrae `AuroraBridge-unsigned.ipa`.
4. Ese IPA aún necesita firma. Instala AltStore Classic usando AltServer para Windows según su guía oficial: https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows
5. En AltStore Classic, importa el IPA desde **My Apps → +**. La firma se realiza con tu cuenta de Apple. Introduce las credenciales únicamente en el programa de instalación; no las añadas al proyecto ni a GitHub.
6. Habilita el modo de desarrollador y confía en el perfil cuando iOS lo solicite. Con cuenta gratuita, renueva la firma antes de siete días desde su emisión. La caducidad no se programa en el código de Aurora Bridge.

Las versiones de AltServer y iOS pueden cambiar. Su instalación y firma en iOS 27.2.1 aún no se han probado aquí.

## Alternativa: puente de vídeos de Aurora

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

El puente muestra una dirección y un PIN aleatorio de cuatro dígitos, válido por diez minutos. Conecta ambos dispositivos a la misma Wi-Fi privada y permite Python en el firewall para esa red si Windows lo solicita. En el iPhone: **Añadir → Vincular con el PC → Usar el puente de vídeos de Aurora → selecciona el equipo → escribe el PIN → Vincular equipo**. Si no aparece, usa **Añadir PC por dirección IP** e introduce la dirección completa que muestra el puente. El PIN corresponde a Aurora Bridge, no al menú móvil de Wallpaper Engine.

Descarga un vídeo y ábrelo en **Fondos**. Mantén pulsada una miniatura para compartir, eliminar o añadir a Playlist. En **Playlist**, marca los vídeos en el orden deseado y pulsa Reproducir. La secuencia se repite dentro de la app. También puedes importar archivos sin conectar el PC.

Se recomienda H.264 o HEVC; la extensión por sí sola no garantiza que el códec sea compatible. Máximo 1 GB por vídeo. El reproductor comienza silenciado y reproduce en bucle mientras la app está abierta.

## Red y datos

El puente sirve solo los formatos de vídeo indicados y no implementa subidas. El PIN se intercambia por un token aleatorio; cinco PIN incorrectos en un minuto bloquean temporalmente nuevos intentos. Usa HTTP sin cifrado para transferencias locales: úsalo solo en una red privada de confianza, sin abrir puertos del router. La app limita la dirección introducida a una IPv4 privada. El permiso ATS permite HTTP; no hay servicios externos configurados en la app. El token se mantiene en memoria y no se guarda en las preferencias. Los vídeos descargados permanecen en el almacenamiento de la app hasta borrarlos o desinstalarla. Detén el puente con Ctrl+C cuando termines. Si caducó el PIN o quieres revocar la sesión actual, reinicia el puente.

## Pruebas

```powershell
py -3.13 -m unittest discover -s bridge -v
```

Ocho pruebas comprueban autenticación, catálogo, transferencia exacta, actualización de archivos, rechazo de rutas ajenas al protocolo, emparejamiento, caducidad y limitación de intentos. Los datos de prueba no son un vídeo real. Las pruebas no validan el reproductor iOS ni sustituyen la prueba en el iPhone. El flujo de GitHub también compila para simulador y captura la interfaz; las capturas del simulador no demuestran una conexión real con el PC.

## Siguiente hito

Compilar, instalar, transferir un vídeo H.264 real y verificar reproducción, permisos de red y renovación de firma en el iPhone del usuario. La conversión a Live Photo y el motor de escenas interactivas requieren trabajo adicional.
