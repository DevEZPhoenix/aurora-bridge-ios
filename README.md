# Aurora Bridge 0.5

Cliente iPhone independiente para vincularse con Wallpaper Engine de Windows usando su PIN, recibir fondos prerenderizados y aplicarlos como fondo animado (Live Photo) o foto fija. No es un producto oficial ni incorpora el motor de escenas de Wallpaper Engine.

## Qué corrige la versión 0.5

- Soporte de paquetes PKGM0014 y PKGM0020 (la versión 0.4 rechazaba PKGM0020).
- Reconexión automática con backoff exponencial si la conexión TCP se corta inesperadamente (hasta 5 intentos).
- Los archivos parciales de transferencias interrumpidas se limpian al abrir la app.
- Si llegan varios fondos seguidos, se encolan en vez de descartarse.
- La Live Photo se genera a resolución nativa del iPhone 14 (1170×2532) con códec HEVC y 10 Mbps, con timestamps normalizados a cero para máxima compatibilidad con el selector de fondos de iOS.
- Botón «Abrir Ajustes de fondo» después de guardar la Live Photo, para ir directo al selector de wallpaper de iOS.
- Se puede exportar como fondo desde cualquier vídeo de la playlist, no solo cuando hay un vídeo individual.

## Versiones anteriores

### 0.4
- Las escenas enviadas con Equilibrada o Calidad alta aparecen en Fondos con su título y una explicación. Los paquetes conservados por la versión 0.3 se recuperan y se muestran.
- El emparejamiento se guarda en el llavero de iOS. Al abrir la app vuelve a conectar al PC guardado.
- Un vídeo se puede preparar como foto fija o como Live Photo vertical de hasta tres segundos.

## Actualizar y vincular

Instala el IPA sobre Aurora Bridge sin desinstalar la app para conservar los archivos. El IPA publicado no lleva firma: Sideloadly lo firma para el iPhone con tu cuenta. Con perfil gratuito debe renovarse antes de siete días. No compartas tus credenciales de Apple ni las incluyas en este repositorio.

Si vienes de 0.3, vincula una última vez: esa versión no guardaba los datos necesarios para reconectar. En Windows abre Dispositivo → Conectar otro dispositivo. En Aurora escribe la IPv4 privada del PC y el PIN mostrado. Mantén los dos equipos en la misma Wi-Fi.

Después, Aurora reconecta al abrirse o volver al primer plano. También puedes pulsar Reconectar con el equipo guardado. Desconectar conserva el equipo pero detiene la reconexión automática hasta que reconectes manualmente; Olvidar este PC elimina el emparejamiento local. Si cambias de IP, reinstalas Wallpaper Engine o eliminas el dispositivo en Windows, puede ser necesario volver a vincular. Las entradas antiguas que dejó 0.3 pueden retirarse manualmente de Wallpaper Engine.

## Enviar un fondo que se pueda reproducir

1. En Windows: clic derecho en el fondo → Enviar a dispositivo móvil → Aurora iPhone.
2. Para una escena, elige **Alto rendimiento**, no Equilibrada ni Calidad alta. Wallpaper Engine la convierte en vídeo; puede tardar varios minutos.
3. Mantén Aurora abierta durante el envío. El vídeo aparece en Fondos cuando finaliza la recepción e importación.

Equilibrada y Calidad alta envían escenas interactivas. Aurora conserva esos paquetes y los muestra como pendientes de vídeo, pero no puede ejecutar su motor ni convertirlos por sí sola. Reenvía el fondo con Alto rendimiento. La app admite extracción de vídeo de paquetes PKGM0014 y PKGM0020, hasta 1 GB. Otros formatos o códecs no compatibles permanecen disponibles para compartir o eliminar. La conversión en vídeo pierde relojes, respuesta al audio y otros elementos interactivos.

## Usarlo como fondo del iPhone

Abre un vídeo en Fondos → **Preparar fondo para el iPhone** (también accesible desde la vista de playlist). Elige un fragmento y pulsa Guardar Live Photo o Guardar foto fija. iOS pedirá permiso para añadir a Fotos.

Después pulsa **Abrir Ajustes de fondo** o ve manualmente a **Ajustes → Fondo de pantalla → Añadir nuevo fondo → Live Photo** y elige la recién creada. La Live Photo se anima al despertar la pantalla de bloqueo o al mantener presionado. iOS decide qué Live Photos admiten movimiento; una conversión válida no garantiza esa elegibilidad. Si el sistema rechaza el movimiento, utiliza la foto fija.

**Sobre la animación**: iOS no permite fondos de pantalla continuamente animados como Android. La Live Photo reproduce un fragmento de hasta 3 segundos al despertar la pantalla de bloqueo. No hay bucle permanente ni en la pantalla de inicio. Esta es una restricción de iOS, no de Aurora Bridge.

Guía oficial: https://support.apple.com/es-mx/120734

## Validación

- El usuario confirmó el emparejamiento real de la versión 0.3 en su iPhone con iOS 27.2.1. El problema de fondos invisibles correspondía a escenas enviadas con Equilibrada o Calidad alta.
- Un cliente independiente se emparejó y reconectó correctamente contra Wallpaper Engine 2.8.42 usando la misma identidad, la clave confiada y el PIN original. No se buscan ni adivinan PIN.
- Las pruebas nativas verifican RSA/AES, fragmentación TCP, reconexión con cambio de clave de saludo, transferencias consecutivas, extracción exacta del vídeo y rechazo de paquetes incompletos.
- La prueba de exportación genera un vídeo sintético, convierte un segmento desde un punto distinto de cero y verifica reproducción, duración de tres segundos, identificadores JPEG/MOV coincidentes, metadatos temporales de la foto y exportación de foto fija.
- La aceptación de la Live Photo como fondo animado y la reconexión de la versión 0.4 requieren comprobación final en el iPhone. Las pruebas de macOS no sustituyen esas comprobaciones.

## Compilar desde Windows

El flujo `.github/workflows/build-ipa.yml` usa un ejecutor macOS de GitHub, ejecuta las pruebas, genera el proyecto con XcodeGen y compila para iPhone y simulador. Desde GitHub Actions ejecuta Build iPhone IPA y descarga AuroraBridge-unsigned-ipa. El mínimo de iOS es 17.

## Puente de vídeos alternativo

La opción Usar el puente de vídeos de Aurora mantiene la transferencia HTTP de vídeos de una carpeta local. Ejecuta `bridge/Iniciar.cmd` en Windows con Python 3.11 o posterior. La detección Bonjour opcional se instala con `bridge/Instalar-deteccion.cmd`. Este puente usa su propio PIN, distinto del de Wallpaper Engine; no hace falta para la conexión directa.

Sus pruebas se ejecutan con `py -3.13 -m unittest discover -s bridge -v`. Comparte únicamente una carpeta que quieras transferir y usa una red privada. El puente transmite por HTTP sin cifrado; la conexión directa a Wallpaper Engine usa TCP 7889 y el cifrado del protocolo móvil.

El repositorio no incluye binarios de Wallpaper Engine, fondos de Workshop, PIN personales ni cuentas de Apple. Los archivos y las Live Photos creados permanecen en el iPhone. Los datos de emparejamiento se guardan localmente en el llavero y no se envían a servicios externos.
