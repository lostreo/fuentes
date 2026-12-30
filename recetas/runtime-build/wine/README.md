# Construcción de Wine para Lostreo

Compila Wine y produce un `.tar.gz` listo para sustituir `rootfs/opt/wine` en el runtime del
dispositivo. Desde `T12` de la #72, **sin la ruta de ninguna app dentro**: el mismo Wine vale para la
variante de debug, la de release y cualquier nombre de paquete. Wine calcula sus rutas a partir de dónde
está `ntdll.so`, y el directorio de sesión del `wineserver` sale de `$TMPDIR` (parche `0011-pgs`).

---

## Por qué existe esto

El rootfs que veníamos usando es el de Winlator, y sus binarios llevan **compilada**
la ruta `/data/data/com.winlator/files/rootfs/...`. A ellos les funciona porque su paquete
se llama así; al nuestro no.

Hasta ahora eso se resolvía **parcheando la cadena dentro del binario**, que solo vale si
la ruta nueva cabe en el hueco de la vieja. Y ahí hay una pared:

```
/data/data/com.winlator/files/rootfs            36 caracteres
/data/data/com.google.android.gamespace.debug   45   <- nuestra base MÍNIMA
```

Nuestra base mínima, sin añadir un solo directorio, ya es nueve caracteres más larga que
la ruta completa del rootfs de Winlator. Los dos parcheos que funcionaron —`libxcb` y el
directorio de sesión— cabían de milagro. El resto no cabe, y no hay forma de que quepa.

El análisis completo está en
[docs/bloqueo-createwindow.md](../../docs/bloqueo-createwindow.md), sección 4f.

Compilar con la ruta correcta desde el principio corta ese problema de raíz, y además es
el primer paso real para **dejar de depender de los binarios de Winlator**.

---

## Cómo se usa

Requiere Docker.

```bash
docker build -t pgs-wine-build runtime-build/wine
```

```bash
docker run --name pgs-wine -e JOBS=8 -e SOURCE_DATE_EPOCH="$(sh runtime-build/wine/fecha.sh)" pgs-wine-build
docker cp pgs-wine:/out/wine-11.0-playgamespace.tar.gz .
docker rm pgs-wine
```

> ⚠️ **No montes `/out` desde Windows.** Con un *bind mount* a NTFS, `make install`
> revienta a mitad con `Cannot open ... .dll : Invalid argument`: `winebuild --builtin`
> abre los PE recién instalados de una forma que ese montaje no admite. Hay que dejar
> `/out` dentro del contenedor y sacar el tar con `docker cp`.

Deja en `/out`, dentro del contenedor:

- `wine-<version>-playgamespace.tar.gz` — el árbol `wine/` listo para descomprimir en
  `rootfs/opt/`.
- `stage/` — el árbol sin empaquetar, por si hace falta inspeccionarlo.

Variables que admite:

| Variable | Por defecto | Para qué |
| :--- | :--- | :--- |
| `WINE_VERSION` | `11.0` | Versión de Wine a compilar. Las estables (`11.0`, `11.0-rc1`…) se bajan de `source/11.0/`; las de desarrollo, de `source/11.x/` |
| `PREFIX` | `/opt/wine` | Solo el ancla de las rutas relativas: Wine es reubicable (`init_paths` de `dlls/ntdll/unix/loader.c`) y la app lo extrae en `files/runtime/rootfs/opt/wine` de su paquete. Hasta `T12` de la #72 era la ruta del paquete de debug |
| `JOBS` | `nproc` | Paralelismo de `make` |
| `SOURCE_DATE_EPOCH` | la hora de ahora, con un aviso | La fecha de cada PE y de los ficheros del paquete, y con ella la del `wine.inf` (la #589, abajo, «Byte a byte»). La da [fecha.sh](fecha.sh), fuera del contenedor |

Para meter el resultado en el APK, [../bundle/](../bundle/) sustituye el Wine del
`runtime_bundle.tar.gz`. La app detecta sola que el bundle ha cambiado y lo reextrae.

## Byte a byte (la #589)

**Desde la [#589](../../docs/tareas/589-las-recetas-de-wine-dxvk-vkd3d-proton-y-dosbox-reproducibles.md) (2026-12-04), dos
compilaciones del mismo commit dan el mismo paquete byte a byte.** Hasta entonces, cada una cambiaba la cabecera de los 1.571 PE (el
`ld` y el `strip` de mingw ponen en su `TimeDateStamp`, y con ella en la suma `CheckSum`, la hora de enlazar) y la fecha de cada
fichero del paquete (la de `make install`). Ahora:

- **`SOURCE_DATE_EPOCH`**, exportada antes de `configure`: el `ld` de mingw la toma para la fecha del PE, y **el `strip` también**
  (sin ella en el `strip`, una DLL enlazada con ella sale con la hora del `strip`: medido en la cuadragésima tercera ronda,
  `docs/evidencia/r43-pc.md`, 2.2).
- **El paquete**, con `tar --sort=name --format=gnu --mtime=@$SOURCE_DATE_EPOCH --clamp-mtime --owner=0 --group=0 --numeric-owner` y
  `gzip -n`: todo con esa fecha, salvo los tres textos de licencia, que conservan la del tarball (`cp -p`).
- **La fecha la da [fecha.sh](fecha.sh), fuera del contenedor, con git**: la del commit más antiguo de la historia de `HEAD` en que lo
  que entra en la compilación (`Dockerfile`, `build.sh`, `fuentes.sha256` y los `patches/*.patch`) es igual que en `HEAD`, es decir, la
  del último cambio de la receta o de un parche. **No es una constante a propósito**: es también la del `wine.inf`, y la app actualiza
  el prefijo de cada móvil cuando cambia (`isWinePrefixStale`, `NativeRuntimeProvisioner.kt`; Wine hace la misma cuenta con
  `.update-timestamp`). Así, otro Wine es otra fecha (también al juntar dos ramas que tocaron la receta: la de la unión; y al volver a
  una receta anterior: la de cuando se escribió), y un cambio en un README no la mueve. **Con cambios sin commit en esos ficheros, la
  hora de ahora**, con un aviso: una compilación de prueba sale con una fecha nueva y actualiza el prefijo, como antes. Sin la
  variable, `build.sh` usa la hora de ahora y lo dice.
- **Sin git** (con el paquete de fuentes de una versión, que lleva la receta y no su historia), la fecha se lee del propio Wine: la del
  `wine.inf` en el bundle, o el `TimeDateStamp` de cualquiera de sus 1.571 DLL y programas (no los dos `light.msstyles` ni los `.winmd`,
que vienen así del fuente). Con ella, la receta da el mismo paquete.

Medido el 2026-12-04, con la imagen de la receta de la cuadragésima segunda ronda (`r42-wine-build`, el mismo compilador que el Wine del
bundle `38a64ed3…`) y la receta del commit `2312cfb2` (`fecha.sh`: 1796390337, 2026-12-04 13:18:57 UTC): **dos compilaciones seguidas, el
mismo `wine-11.0-playgamespace.tar.gz`** (`b7f9f83b…`, 159.420.444 B); y frente al `opt/wine` del bundle `38a64ed3…`, fichero a fichero,
los mismos 3.961, 2.390 iguales byte a byte y los 1.571 PE solo con otra fecha y otra suma en su cabecera
([evidencia](../../docs/evidencia/r44-pc.md), sección 1). **Para el próximo bundle**: el de los assets sigue con el Wine de la #581, con su
`wine.inf` del 2026-12-02 21:20:56 UTC; uno con este actualizará el prefijo una vez.

---

## Parches

`build.sh` aplica, en orden y antes de compilar, los `.patch` de [patches/](patches/). Si uno no
aplica, la compilación se para. Los de upstream llevan el commit en el nombre; **los nuestros,
`pgs`**, y cada uno está explicado en [patches/README.md](patches/README.md).

**Con la 11.0 hay diecinueve, nuestros**; los once primeros, aquí, y todos, con su porqué, en
[patches/README.md](patches/README.md):

- `0001-pgs-mfreadwrite-shareable-copy.patch`, que hace que el lector de Media Foundation cree
  compartibles las texturas en las que copia cada frame. Sin él, los vídeos de Unity salen en negro
  (tarea #73).
- `0002-pgs-coremessaging-dispatcherqueue-statics.patch`, que añade la clase
  `Windows.System.DispatcherQueue`. Unity la pide sin parar, y en un prefijo que viene de la 10.10
  cada fallo cargaba y descargaba `coremessaging.dll`: ~10 puntos de CPU de un núcleo (tarea #70).
- `0003-pgs-win32u-vulkan-present-scaling-caps.patch`, que solo pide a Vulkan escalar la
  presentación si la superficie lo admite. Sin él, un juego a pantalla completa en una resolución
  emulada (`EmulateModeset`) se estrella al crear su *swapchain* (tarea #76). Desde la #107 la app no emula —el
  servidor X tiene RandR—; sigue haciendo falta si se le pone la emulación a un juego.
- `0004-pgs-winex11-keysyms-without-xkb.patch`, que lee los keysyms del mapa básico de X cuando el
  servidor no tiene XKB, como el nuestro. Sin él, Wine no reconoce la distribución del teclado y da
  scan codes inventados: DOSBox no recibe ninguna tecla (tarea #90).
- `0005-pgs-nsiproxy-ipv4-routes-unreadable.patch`, que da la tabla de rutas IPv4 sin `/proc/net/route` —solo las de
  *loopback*— cuando no se puede leer, como ya hacía Wine con la de IPv6. Android no deja a una app leerlo, y sin el parche
  `GetAdaptersAddresses` fallaba con los prefijos: la JVM de Snake Core no podía sembrar `SecureRandom` (tarea #131).
- `0006-pgs-nsiproxy-interfaces-without-netlink.patch`, que saca las interfaces y las direcciones IPv4 por `ioctl` cuando
  netlink no se deja. Android 16 no deja a una app hacer `bind` de un socket netlink: `if_nameindex()` daba NULL, `nsiproxy`
  se caía con su cerrojo cogido y toda consulta de red esperaba para siempre —Worms Revolution y la JVM de Meganoid en el
  Pixel 9— (tarea #155).
- `0007-pgs-ddraw-execute-buffer-min-size.patch`, que reserva al menos 64 KB para el búfer de un *execute buffer* de
  Direct3D y limpia lo que sobra en cada `Lock`. MDK dimensiona el suyo con `dwMaxVertexCount` como si fueran bytes —2 KB con
  lo que anuncia Wine— y escribe hasta 33 KB: pisaba el montón y se cerraba al cargar el primer nivel (tarea #114).
- `0008-pgs-winebus-virtual-gamepad.patch`, un bus propio en `winebus` que lee el fichero del mando de la app
  (`PGS_GAMEPAD_STATE`) y se lo da a Wine como un mando HID de Xbox 360: lo ven DirectInput y `winmm`, no solo nuestro
  XInput (tarea #53).
- `0009-pgs-dinput-gamepad-read-count.patch`, que cuenta en ese fichero las lecturas del mando por DirectInput, para que la
  app deje de traducirlo a teclas (tarea #53).
- `0010-pgs-ntdll-no-exec-file-pages.patch`, que lee las imágenes PE a memoria anónima y, si volver ejecutable otra página
  de fichero falla, la pasa a memoria anónima: con `targetSdk` 29 o más SELinux no deja volver ejecutable una página de
  fichero modificada, y DOOM I y los juegos de 32 bits morían al arrancar (tarea #72, `T09`).
- `0011-pgs-server-dir-from-tmpdir.patch`, que pone el directorio de sesión del `wineserver` bajo `$TMPDIR`, en el cliente
  y en el servidor. Hasta entonces la receta cambiaba `/tmp` con un `sed` por la carpeta `files/tmp` del paquete de debug, y
  con otro paquete Wine no arrancaba (tarea #72, `T12`).

El que hubo con la 10.10, de upstream, y que se borró al subir (#74):

| Parche | Qué arreglaba | Upstream |
| :--- | :--- | :--- |
| `0001-b64c94d9-wow64win-RegisterWindowMessage.patch` | `wow64_NtUserRegisterWindowMessage` pasaba a código de 64 bits el `UNICODE_STRING` de 32 sin convertir. En la 10.10 **ningún programa de 32 bits puede crear una ventana**: muere en `is_integral_atom` al registrar `"MSIMEService"` (tarea #61). | Roto por `73f4aeb2` (wine-10.10), arreglado por `b64c94d9` (wine-10.11) |

Al subir de versión, los parches que ya estén dentro se borran de aquí. Si se vuelve a una
anterior a la 10.11, este hay que reponerlo desde el historial de git.

## Versiones

| Versión | Desde | Por qué | Verificado |
| :--- | :--- | :--- | :--- |
| 10.10 | #41 | Primera con nuestro prefijo: con el de Winlator, `CreateWindowEx` devolvía `NULL` (#40) | DOOM I y II, Civilization IV (con el parche de arriba), Oxenfree |
| **11.0** | **#74** | La memoria Vulkan compartida sobre D3DKMT, que piden los vídeos de Media Foundation (#73) | DOOM I (título a los 40,8 s, 40–46 FPS), Civilization IV sin parche (menú a 52,7 FPS), Oxenfree (17,9 FPS), audio en AudioFlinger; `wineboot -u` = 0 en 58 s al actualizar el prefijo |
| **11.0 + `0001-pgs`** | **#73** | Los vídeos de Media Foundation, con el DXVK de [../dxvk/](../dxvk/README.md) | La intro de DOOM I se ve, primera imagen a los 12,9–13,2 s; DOOM en la demo a 39–47 FPS, Civilization IV a 54,4, Oxenfree a 16,9; `wineboot -u` = 0 en 60 s |
| **11.0 + `0001-pgs` + `0002-pgs`** | **#70** | `Windows.System.DispatcherQueue`: sin ella, Unity cargaba y descargaba `coremessaging.dll` decenas de veces por segundo | DOOM I con la CPU del proceso en 117,7 y 114,1 % (122,7–124,7 antes), mismos FPS y la intro a los 13,1 s; Civilization IV a 49,9–59,1 FPS; Oxenfree igual con y sin el parche; audio activo; `wineboot -u` = 0 en 54 s |
| **11.0 + `0001-pgs` + `0002-pgs` + `0003-pgs`** | **#76** | Resoluciones de pantalla completa emuladas: Wine pedía a Vulkan un escalado que el WSI X11 no ofrece | Tomb Raider: Anniversary a 640×480, en 4:3 y a 26,4–26,9 FPS; DOOM I, Civilization IV y Oxenfree igual; `wineboot -u` = 0 en 59 s |
| **11.0 + `0001` a `0006-pgs`** | **#155** | En Android 16, sin netlink, `nsiproxy` se caía con su cerrojo cogido y toda consulta de red esperaba para siempre | En el Pixel 9, Worms Revolution llega a su tutorial (129,56 FPS) y Meganoid a su título; en el POCO, que sí tiene netlink, no entra: Snake Core a 59,05 FPS y DOOM I a 40,85; `wineboot -u` = 0 en 14 s (Pixel) y 58 s (POCO). Compilado con 16 hilos. El `0005` (#131) no tiene fila: su medida está en [patches/README.md](patches/README.md) |
| **11.0 + `0001` a `0011-pgs`** | **#72** (`T12`) | El directorio de sesión del `wineserver` llevaba escrito el paquete de debug: la release no arrancaba Wine | Receta entera con `--prefix=/opt/wine`, sin rutas de `/data/data/`. Con la app de debug, en los dos móviles: DOOM I a 129,01 FPS (Pixel) y 42,38 (POCO), Civilization IV a 55,46, Snake Core a 57,54, Meganoid a 57,67; Fallout 2 comparado con el Wine de `T09` en el POCO, 20,25 y 20,69 frente a 20,29 y 20,2. La release de `com.lostreo.app`, DOOM I a 97,81 en el Pixel (Android 17) |
| **11.0 + `0001` a `0010-pgs`** | **#72** (`T09`) | Con `targetSdk` 29 o más, SELinux no deja volver ejecutable una página de fichero modificada (`execmod`): DOOM I y los juegos de 32 bits morían al arrancar | Con `targetSdk` 36: DOOM I a 101,73 FPS (Pixel 9) y 40,45 (POCO X3), Fallout 2 a 28,54 y 21,06, Civilization IV a 56,34, Snake Core a 58,29, Meganoid a 56,42; con 28, igual que antes (DOOM I a 117,72 y 40,8). Compilado sobre el árbol de la #53, solo `ntdll.so` distinto; en el bundle, solo ese fichero cambia |
| **11.0 + `0001` a `0009-pgs`** | **#53** | Wine no veía ningún mando: un juego que lee el mando por DirectInput o `winmm` no tenía nada | En el Pixel 9, MDK con su joystick activado lo lee (256, 512, 1.024… lecturas) y el stick mueve a Kurt; tal como viene, 0 lecturas y el mando sigue yendo por teclas; DOOM I lo sigue leyendo por XInput (0 por DirectInput, 102,13 FPS); `wineboot -u` = 0 en 13 s. El POCO no estaba conectado |
| **11.0 + `0001` a `0007-pgs`** | **#114** | MDK dimensiona su *execute buffer* con `dwMaxVertexCount` como si fueran bytes y escribía 31 KB más allá de los 2 KB que le reservaba Wine | MDK pasa al primer nivel y se mueve en él, 30,06 FPS de media, ningún `SetRenderState` rechazado (86.700 en 130 s con solo la mitad del parche); DOOM I a 39 FPS y Fallout 2 en sus vídeos a 20,38, como antes; `wineboot -u` = 0 en 56 s (POCO). Compilado con 16 hilos, en 6–7 min |
| **11.0 + `0001` a `0004-pgs`** | **#90** | Sin XKB en el servidor X, Wine no veía ningún keysym y daba scan codes inventados | `DetectLayout matches=47, mismatches=0`; el «1» llega con `scan 02` y DOSBox lo recibe —The Ultimate Doom arranca DOOM, Bio Menace llega a sus títulos—; DOOM I responde a Esc e Intro, 37,66 FPS de media; `wineboot -u` = 0 en 55 s. Compilado en unos 13 min con 16 hilos |

Verificado en el dispositivo cambiando **solo** `wow64win.dll`: el Buscaminas de 32 bits de
Wine pasa de morir a los 15 s a dibujar su ventana, y con el runtime completo Civilization IV
se juega.

---

## Dos decisiones que conviene no cambiar sin motivo

**Base Ubuntu 24.04.** Su glibc es la **2.39**, exactamente la del rootfs aarch64 del
dispositivo (verificado: `GNU C Library ... version 2.39`, símbolo máximo `GLIBC_2.39`).
Box64 **envuelve** la libc nativa en lugar de emularla —el rootfs solo trae un
`libgcc_s.so.1` de x86_64, nada más—, así que los símbolos que Wine exija tienen que
existir en esa glibc aarch64. Construir sobre una base más nueva daría fallos de versión
de símbolo en tiempo de ejecución.

**`--enable-archs=i386,x86_64`.** Es el WoW64 nuevo: un solo árbol, sin necesidad de un
toolchain de 32 bits completo. Es la misma forma que tiene el Wine que hoy funciona en el
dispositivo, de modo que **el prefijo queda como única variable que cambia**. El build
*clásico* —el que trae `wine-preloader`— se probó con Wine 9.2 y **no arranca** lanzado
directamente bajo Box64.

---

## Qué comprueba el script al terminar

- Que existe `lib/wine/x86_64-unix/ntdll.so`.
- Qué versión de Wine declara ese binario.
- Que **no queda ninguna ruta de `/data/data/`** en el árbol instalado, y que `ntdll.so` y `wineserver` sacan el
  directorio de sesión de `$TMPDIR` y no de `/tmp` (desde `T12` de la #72; antes comprobaba que llevara el prefijo del
  paquete de debug).
- Que **no queda ningún rastro de `com.winlator`** en el árbol instalado.

Si alguna falla, lo dice y sale con error.

**Y desde la #322 (2026-10-29), dos cosas más**, probadas en una compilación desde cero en la #315 (su evidencia, sección 9) y
otra vez en la cuadragésima segunda ronda (la #581, `docs/evidencia/r42-bundle.md`):

- **El sha256 del tarball**, en [fuentes.sha256](fuentes.sha256): `c07a6857…` para `wine-11.0.tar.xz`, leído del fichero con que se
  compiló el Wine de los assets, en la imagen `pgs-wine-241-img` (`/tmp/wine-11.0.tar.xz`). El `Dockerfile` lo copia a
  `/fuentes.sha256` y `build.sh` lo comprueba tras bajar el tarball; con otra versión de Wine, cambiar la línea.
- **Los textos de licencia de Wine viajan con él**: `build.sh` copia `LICENSE`, `COPYING.LIB` y `AUTHORS` del fuente a
  `opt/wine/share/doc/wine/`, porque la LGPL-2.1 pide una copia de la licencia con la biblioteca y el bundle `8a6b1b28…` no
  llevaba ninguno ([#321](../../docs/inventario-copyleft.md)). Con `cp -p` desde la #315: la fecha del tarball.

**Cómo entraron en el bundle (la [#315](../../docs/tareas/315-el-proximo-bundle-del-rootfs-el-copyright-de-la-glibc-en-lf.md),
2026-11-17), sin volver a compilar Wine**: [textos.py](textos.py) hace lo mismo que `build.sh` desde ese paso sobre el Wine de un
bundle ya hecho: toma su `rootfs/opt/wine` tal cual y le añade los tres textos del tarball, que comprueba antes con
`fuentes.sha256`, con su fecha. Sale el `wine.tar.gz` para la receta del bundle:

```bash
python -I runtime-build/wine/textos.py <assets>/runtime/runtime_bundle.tar.gz <ruta>/wine-11.0.tar.xz <salida>/wine-11.0-textos.tar.gz
```

Por qué así y no recompilando: el `opt/wine` del bundle `8a6b1b28…` es, fichero a fichero, el `stage` que dejó la #241 en la imagen
`pgs-wine-241-img` (los 3.942 ficheros con el mismo sha256, y los 16 enlaces, como copias); recompilar entero cambiaría la fecha y
la suma de los 1.571 PE (medido en la #315: lo demás sale igual, menos los 16 enlaces, que el bundle lleva como copias), y con el apt del día del `Dockerfile` quizá el compilador, para nada que se quiera. Así los binarios son
los mismos de siempre y lo nuevo, solo los textos, los mismos que pone `build.sh` (el mismo fuente y la misma fecha). Con
`8a6b1b28…` y el tarball de Wine, `dc5e5286…` (157.576.851 B), igual en dos pasadas; en el bundle, `opt/wine/share/doc/wine/`.

**Desde la [#581](../../docs/tareas/581-el-proximo-bundle-el-parche-0019-de-wine-para-el-video-de.md) (2026-12-02), el Wine del bundle
sale de la receta entera** (los parches `0001`–`0019`, `docker build` y `docker run` como arriba, con la capa del apt de la imagen
de hace dos meses en caché: el mismo compilador), sin `textos.py`. Frente al de antes, fichero a fichero: los mismos 3.961, y solo
las dos `winegstreamer.dll` del `0019` cambian de verdad; 1.569 PE cambian solo en la fecha y la suma de su cabecera, y lo demás,
igual. Sus 16 enlaces los pasa a copias la receta del bundle, como hace su tar. El árbol compilado, en la imagen
`pgs-wine-r42-img` (`/tmp/build`, con el `0019`), y con el `0020` y el `0021`, en `pgs-wine-r61b-img`: para un parche nuevo, sobre esa.

**Con el `0020` y el `0021`** (la #639, 2026-12-23), **el Wine de la versión 8**, en el bundle `a081f823…`: también de la receta entera, con la fecha que da
[fecha.sh](fecha.sh), `1798025317` (el commit del `0021`). Frente al Wine de `ae893698…`, que es el de la versión 7, los mismos 3.961 ficheros, y solo cambian de verdad
`bin/wineserver` y las dos `combase.dll`; otros 1.569, en la fecha. **Compilado dos veces, la segunda desde un `git archive` del commit `992e09604` en una carpeta vacía,
sale el mismo tar byte a byte**: `0fae4b9f…`, 159.407.756 B ([evidencia](../../docs/evidencia/r61-wine-adoptar.md), sección 2).

---

## Lo que esto **no** resuelve

Solo se compila **Wine**. El resto del rootfs —glibc aarch64, libX11, libxcb,
PulseAudio…— sigue siendo el de Winlator, con sus rutas incrustadas. De las 37 rutas de
`libc.so.6`, las importantes ya están neutralizadas por `GCONV_PATH`, `LOCPATH` y
`TMPDIR`; las que no tienen variable que las salve son `tmp/shm/` —memoria compartida
POSIX, que es lo que impide usar `WINEESYNC`— y `bin/sh`.

Construir también ese userland es un paso aparte y mucho mayor.
